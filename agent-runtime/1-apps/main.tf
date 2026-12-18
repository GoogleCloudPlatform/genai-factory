# Copyright 2026 Google LLC
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     https://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

locals {
  _subnet_self_links = {
    for v in flatten([
      for vpc, subnets in var.subnet_self_links : [
        for k, link in coalesce(subnets, {}) : {
          key  = "${vpc}/${k}"
          link = link
        }
      ]
    ]) : v.key => v.link
  }
  agent_files = [
    for f in fileset(var.source_config.app_path, "**") : f
    if length(regexall("(?:^|/)(?:__pycache__|\\.venv|\\.DS_Store)(?:$|/)|\\.pyc$|\\.pyo$", f)) == 0
  ]
  create_network_attachment = (
    !local.use_agent_gateways && var.network_attachment_id == null
  )
  # An agent reaches the VPC either through its own PSC interface or
  # through the connectivity template of an Agent Gateway: the API
  # rejects the two together, so attaching a gateway turns PSC-I off.
  enable_psc_i = !local.use_agent_gateways
  network_attachment_id = (
    local.create_network_attachment
    ? "$psc_network_attachments:${var.name}"
    : var.network_attachment_id
  )
  subnetwork = (
    var.networking_config.subnet == null
    ? null
    : lookup(
      local._subnet_self_links,
      trimprefix(var.networking_config.subnet, "$subnets:"),
      var.networking_config.subnet
    )
  )
  use_agent_gateways = (
    var.agent_gateway_ids.egress != null
    || var.agent_gateway_ids.ingress != null
  )
  vpc = lookup(
    var.vpc_self_links,
    trimprefix(var.networking_config.vpc, "$networks:"),
    var.networking_config.vpc
  )
  tar_gz_file_name = "${sha1(join("", [
    for f in local.agent_files
    : filesha1("${var.source_config.app_path}/${f}")
  ]))}.tar.gz"
}

data "archive_file" "source" {
  type             = "tar.gz"
  source_dir       = var.source_config.app_path
  output_path      = "./${local.tar_gz_file_name}"
  output_file_mode = "0644"
  excludes         = ["__pycache__", "src/__pycache__", ".venv", ".DS_Store"]
}

# Network attachment for Agent Runtime PSC-I
resource "google_compute_network_attachment" "network_attachment" {
  count                 = local.create_network_attachment ? 1 : 0
  name                  = var.name
  project               = var.project_id
  region                = var.region
  description           = "Network attachment for Agent Runtime PSC-I"
  connection_preference = "ACCEPT_MANUAL"
  subnetworks           = local.subnetwork != null ? [local.subnetwork] : []

  # Agent Runtime SA automatically populates this when PSC-I is active.
  # It adds the tenant project id.
  lifecycle {
    ignore_changes = [producer_accept_lists]
    precondition {
      condition = (
        var.networking_config.subnet != null
        && var.networking_config.subnet != ""
      )
      error_message = "Set var.networking_config.subnet when creating a PSC-I network attachment, or provide var.network_attachment_id or var.agent_gateway_ids."
    }
  }
}

module "agent" {
  source                     = "github.com/GoogleCloudPlatform/cloud-foundation-fabric//modules/geap-agent-runtime?ref=v61.0.0"
  name                       = var.name
  project_id                 = var.project_id
  region                     = var.region
  managed                    = false
  enable_deletion_protection = var.enable_deletion_protection
  agent_runtime_config = {
    agent_framework = var.agent_runtime_config.agent_framework
    class_methods = try(
      templatefile(var.agent_runtime_config.class_methods, {
        agent_name = var.name
        project_id = var.project_id
        region     = var.region
      }),
      var.agent_runtime_config.class_methods
    )
    environment_variables = merge(
      {
        ENABLE_PSC_I       = local.enable_psc_i && var.agent_runtime_config.enable_psc_i
        FIRESTORE_DATABASE = var.name
        MODEL_LOCATION     = var.agent_runtime_config.model_location
        PROJECT_ID         = var.project_id
        PROXY_ADDRESS      = var.proxy_config.ip_address
        PROXY_PORT         = var.proxy_config.port
        REGION             = var.region
        # Agent identities get runtime-bound tokens by default, which need
        # mTLS. The multi-regional Vertex AI endpoints (eu, us) do not support
        # mTLS yet (b/516639695, b/543491384), so the stage turns them off by
        # default. Set it to true with model_location = "global".
        GOOGLE_API_ENABLE_RUNTIME_BOUND_TOKEN = tostring(var.agent_runtime_config.enable_runtime_bound_token)
        # Enable ADK logging and tracing
        # For other frameworks see https://docs.cloud.google.com/agent-builder/agent-engine/manage/tracing#adk
        GOOGLE_CLOUD_AGENT_ENGINE_ENABLE_TELEMETRY         = tostring(var.agent_runtime_config.enable_adk_telemetry),
        OTEL_INSTRUMENTATION_GENAI_CAPTURE_MESSAGE_CONTENT = tostring(var.agent_runtime_config.enable_adk_msg_capture),
      },
      length(var.agent_runtime_config.auth_config.allowed_oauth_client_ids) > 0 ? {
        ALLOWED_OAUTH_CLIENT_IDS = join(",", var.agent_runtime_config.auth_config.allowed_oauth_client_ids)
      } : {},
      var.agent_runtime_config.auth_config.expected_iap_audience != null ? {
        EXPECTED_IAP_AUDIENCE = var.agent_runtime_config.auth_config.expected_iap_audience
      } : {},
      var.agent_runtime_config.auth_config.expected_oidc_audience != null ? {
        EXPECTED_OIDC_AUDIENCE = var.agent_runtime_config.auth_config.expected_oidc_audience
      } : {},
    )
    identity_type = "AGENT_IDENTITY"
    max_instances = var.agent_runtime_config.max_instances
    min_instances = var.agent_runtime_config.min_instances
  }
  bucket_config = {
    deletion_protection = var.enable_deletion_protection
    name                = "${var.prefix}-${var.name}"
  }
  deployment_config = {
    source_files_config = {
      source_path = data.archive_file.source.output_path
      python_spec = {
        entrypoint_module = var.source_config.entrypoint_module
        entrypoint_object = var.source_config.entrypoint_object
      }
    }
  }
  networking_config = {
    # Gateways governing the traffic to and from the runtime.
    agent_gateways = {
      egress  = var.agent_gateway_ids.egress
      ingress = var.agent_gateway_ids.ingress
    }
    network_attachment_id = local.enable_psc_i ? local.network_attachment_id : null
    dns_peering_configs = local.enable_psc_i ? {
      for k, v in var.dns_peering_configs : k => {
        target_network_name = coalesce(
          v.target_network_name,
          basename(local.vpc)
        )
        target_project_id = coalesce(
          v.target_project_id,
          try(
            split(
              "/",
              trimprefix(local.vpc, "https://www.googleapis.com/compute/v1/")
            )[1],
            null
          )
        )
      }
    } : {}
  }
  # The agent runs under its own agent identity. The module grants it
  # these roles; the platform grants the defaults (logging, tracing,
  # inference) through roles/aiplatform.agentDefaultAccess.
  service_account_config = {
    create = false
    roles  = ["roles/datastore.user"]
  }
  context = {
    networks = var.vpc_self_links
    psc_network_attachments = (
      local.create_network_attachment
      ? { (var.name) = google_compute_network_attachment.network_attachment[0].id }
      : {}
    )
  }
}

module "firestore" {
  source     = "github.com/GoogleCloudPlatform/cloud-foundation-fabric//modules/firestore?ref=v61.0.0"
  project_id = var.project_id
  database = {
    name        = var.name
    type        = "FIRESTORE_NATIVE"
    location_id = var.region
  }
}
