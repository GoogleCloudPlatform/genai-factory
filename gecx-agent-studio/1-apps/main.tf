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
  _dg = var.data_governance_config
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
  bucket_name = coalesce(var.bucket_name, var.name)
  deletion_policy = (
    var.enable_deletion_protection
    ? "PREVENT"
    : "DELETE"
  )
  iam_principals = {
    for k, v in var.service_accounts
    : k => v.email
  }
  retention_window = (
    local._dg.conversation_retention_days == null
    ? null
    : "${local._dg.conversation_retention_days * 86400}s"
  )
  subnetwork = lookup(
    local._subnet_self_links,
    trimprefix(var.networking_config.subnet, "$subnets:"),
    var.networking_config.subnet
  )
  vpc = lookup(
    var.vpc_self_links,
    trimprefix(var.networking_config.vpc, "$networks:"),
    var.networking_config.vpc
  )
}

# Deployment kits published for the CXAS SCRAPI cxas CLI.
module "build-bucket" {
  source                   = "github.com/GoogleCloudPlatform/cloud-foundation-fabric//modules/gcs?ref=v61.0.0"
  project_id               = var.project_id
  prefix                   = var.prefix
  name                     = "${local.bucket_name}-build"
  location                 = var.region
  versioning               = true
  force_destroy            = !var.enable_deletion_protection
  encryption_key           = local._dg.encryption_keys.storage
  public_access_prevention = "enforced"
  lifecycle_rules = {
    expire_noncurrent = {
      action    = { type = "Delete" }
      condition = { days_since_noncurrent_time = 30 }
    }
  }
}

# Knowledge base documents ingested into the data stores.
module "kb-bucket" {
  source                   = "github.com/GoogleCloudPlatform/cloud-foundation-fabric//modules/gcs?ref=v61.0.0"
  project_id               = var.project_id
  prefix                   = var.prefix
  name                     = "${local.bucket_name}-kb"
  location                 = var.region
  versioning               = true
  force_destroy            = !var.enable_deletion_protection
  encryption_key           = local._dg.encryption_keys.storage
  public_access_prevention = "enforced"
}

resource "google_discovery_engine_data_store" "datastore" {
  for_each                     = var.datastores_configs
  data_store_id                = "${each.key}-ds"
  display_name                 = "${each.key} datastore"
  project                      = var.project_id
  location                     = var.region_discovery_engine
  industry_vertical            = each.value.industry_vertical
  content_config               = each.value.content_config
  solution_types               = each.value.solution_types
  skip_default_schema_creation = each.value.skip_default_schema_creation
  kms_key_name                 = local._dg.encryption_keys.discovery_engine
  deletion_policy              = local.deletion_policy

  document_processing_config {
    default_parsing_config {
      layout_parsing_config {
        enable_image_annotation = true
        enable_table_annotation = true
      }
    }
    chunking_config {
      layout_based_chunking_config {
        chunk_size                = each.value.chunk_size
        include_ancestor_headings = true
      }
    }
  }
}

resource "google_discovery_engine_schema" "datastore" {
  for_each = {
    for k, v in var.datastores_configs : k => v if v.schema_path != null
  }
  schema_id       = "${each.key}-kb-schema"
  project         = var.project_id
  location        = var.region_discovery_engine
  data_store_id   = google_discovery_engine_data_store.datastore[each.key].data_store_id
  json_schema     = file(each.value.schema_path)
  deletion_policy = local.deletion_policy
}

resource "google_ces_app" "gecx_as_app" {
  for_each            = var.agents_configs
  app_id              = each.key
  display_name        = each.key
  project             = var.project_id
  location            = var.region_discovery_engine
  description         = "A sample Gemini Enterprise for CX application."
  tool_execution_mode = each.value.tool_execution_mode
  locked              = each.value.locked
  deletion_policy     = local.deletion_policy

  language_settings {
    default_language_code = each.value.supported_languages[0]
    supported_language_codes = (
      slice(
        each.value.supported_languages,
        1,
        length(each.value.supported_languages)
    ))
    enable_multilingual_support = false
  }

  audio_processing_config {
    dynamic "synthesize_speech_configs" {
      for_each = toset(each.value.supported_languages)

      content {
        language_code = synthesize_speech_configs.value
        speaking_rate = each.value.speaking_rate
      }
    }
  }

  # Owned by Terraform: environment-specific values are resolved from the
  # deployment kit environment.json, and Terraform reconciles any drift on
  # subsequent plans/applies.
  logging_settings {
    cloud_logging_settings {
      enable_cloud_logging = each.value.enable_cloud_logging
    }
    conversation_logging_settings {
      disable_conversation_logging = !each.value.enable_conversation_logging
      retention_window             = local.retention_window
    }
    # Only set when opted out: CX Agent Studio drops the default (false)
    # value, which would cause a permanent diff.
    dynamic "metric_analysis_settings" {
      for_each = local._dg.llm_metrics_opted_out ? [""] : []
      content {
        llm_metrics_opted_out = true
      }
    }
    redaction_config {
      enable_redaction    = local.redaction.enabled
      inspect_template    = local.redaction.inspect_template
      deidentify_template = local.redaction.deidentify_template
    }
    bigquery_export_settings {
      enabled = local.bigquery_export.enabled
      project = local.bigquery_export.project
      dataset = local.bigquery_export.dataset
    }
    dynamic "audio_recording_config" {
      for_each = local.audio_recording.gcs_bucket == null ? [] : [""]
      content {
        gcs_bucket      = local.audio_recording.gcs_bucket
        gcs_path_prefix = local.audio_recording.gcs_path_prefix
      }
    }
  }

  time_zone_settings {
    time_zone = each.value.timezone
  }

  lifecycle {
    # After the first apply, conversational settings are controlled by the
    # app export (data/apps/<app id>) deployed with the cxas CLI.
    ignore_changes = [
      audio_processing_config,
      client_certificate_settings,
      data_store_settings,
      default_channel_profile,
      description,
      error_handling_settings,
      evaluation_metrics_thresholds,
      global_instruction,
      guardrails,
      language_settings,
      model_settings,
      pinned,
      root_agent,
      time_zone_settings,
      tool_execution_mode,
      variable_declarations,
      vpc_sc_settings,
    ]
  }
  # CX Agent Studio creates the export table when the app is created: create
  # it first, so that the Terraform settings (e.g. retention) apply.
  depends_on = [google_bigquery_table.conversations]
}

# Restrict the origins that tools can call directly. Tools using
# Service Directory (private connectivity) are not affected.
resource "google_ces_security_settings" "default" {
  provider = google-beta
  count    = var.ces_security_settings == null ? 0 : 1
  project  = var.project_id
  location = var.region_discovery_engine
  endpoint_control_policy {
    allowed_origins   = var.ces_security_settings.allowed_origins
    enforcement_scope = var.ces_security_settings.enforcement_scope
  }
}

check "region_consistency" {
  assert {
    condition = (
      (var.region_discovery_engine == "eu" && startswith(var.region, "europe-")) ||
      (var.region_discovery_engine == "us" && startswith(var.region, "us-"))
    )
    error_message = "var.region (${var.region}) and var.region_discovery_engine (${var.region_discovery_engine}) are in different geographies: this may break data residency requirements."
  }
}
