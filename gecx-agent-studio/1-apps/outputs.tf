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
  # Extract service account emails and ids from var.service_accounts, if any
  _service_account_emails = {
    for k, v in var.service_accounts : k => v.email
  }
  # Data store tools of each app: tool name => data store resource name.
  app_data_store_tools = {
    for k, v in var.agents_configs : k => {
      for tool, ds in(
        v.data_store_tools != null
        ? v.data_store_tools
        : (
          contains(keys(var.datastores_configs), k)
          ? tomap({ kb_data_store = k })
          : tomap({})
        )
      ) : tool => try(google_discovery_engine_data_store.datastore[ds].name, ds)
    }
  }
  # Full resource names of the apps (the name attribute only contains the id).
  app_names = {
    for k, v in google_ces_app.gecx_as_app : k => join("/", [
      "projects", v.project, "locations", v.location, "apps", v.app_id
    ])
  }
  # if the emails provided by the user are keys of var.service_accounts
  # return the corresponding value, otherwise keep the email
  service_account_emails = {
    for k, v in var.service_account_emails
    : k => lookup(local._service_account_emails, v, v)
  }
  # Toolset names are identifiers: CX Agent Studio names toolset tools
  # <toolset>_<operation id>, replacing non-alphanumeric characters with _.
  toolsets = merge(
    merge([
      for namespace_name, namespace_config in var.service_directory_configs : {
        for service_name, service_config in namespace_config.services :
        replace("${service_name}_${namespace_name}", "/[^a-zA-Z0-9]+/", "_") => {
          allowed_ca_certs  = service_config.allowed_ca_certs
          openapi_spec      = service_config.openapi_spec
          service_directory = module.service_directory[namespace_name].service_id[service_name]
          uri               = "${module.service_directory[namespace_name].services[service_name].service_id}.${namespace_config.cloud_dns_domain}"
        }
      }
    ]...),
    {
      "run_example_com" = {
        allowed_ca_certs  = [filebase64("data/cloud-run/cert.der")]
        openapi_spec      = "data/cloud-run/openapi-spec.yaml"
        service_directory = module.service_directory["example-com"].service_id["run"]
        uri               = "${module.service_directory["example-com"].services["run"].service_id}.${var.cloud_run_config.cert_common_name}"
      }
    }
  )
}

output "apps" {
  description = "The CX Agent Studio apps."
  value = {
    for k, v in google_ces_app.gecx_as_app : k => {
      console_url = "https://ces.cloud.google.com/${local.app_names[k]}"
      name        = local.app_names[k]
    }
  }
}

output "commands" {
  description = "Run these commands to complete the deployment."
  value = templatefile("./templates/outputs.sh", {
    # Documents are ingested from the folder containing the data store schema.
    datastores = {
      for k, v in google_discovery_engine_data_store.datastore : k => {
        name        = v.name
        schema_path = var.datastores_configs[k].schema_path
      } if var.datastores_configs[k].schema_path != null
    }
    agents = {
      for k, v in google_ces_app.gecx_as_app : k => {
        app_name = local.app_names[k]
        kit_url  = "gs://${module.build-bucket.name}/kits/${k}"
      }
    }
    bucket_url_build        = module.build-bucket.url
    iac_sa_email            = local.service_account_emails["service-01/iac-rw"]
    project_id              = var.project_id
    region_discovery_engine = var.region_discovery_engine
  })
}

output "datastores" {
  description = "The data stores resource names."
  value = {
    for k, v in google_discovery_engine_data_store.datastore : k => v.name
  }
}

output "deployment_kits" {
  description = "The deployment kits of the apps (environment.json, platform toolsets)."
  value = {
    for k in keys(var.agents_configs) :
    k => "gs://${module.build-bucket.name}/kits/${k}"
  }
}
