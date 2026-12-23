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

# Deployment kits: environment-specific inputs needed to deploy each app
# with the CXAS SCRAPI cxas CLI. They are published to the build bucket so
# CI/CD pipelines can deploy apps without reading Terraform state.
# - environment.json: environment-specific values applied at import time
#   (data stores, toolsets, and Terraform-owned loggingSettings merged into
#   app.json before cxas lint and cxas push).
# - overlay/: platform-owned toolsets (private connectivity and TLS trust),
#   copied over the agent export before deploying.

locals {
  _kit_env_logging_common = merge(
    {
      # Keep each object flat via merge() rather than wrapping in a ternary
      # whose branches have different attribute shapes (which HCL unifies to
      # map(string), coercing booleans to "true"/"false").
      redactionConfig = merge(
        {
          enableRedaction = local.redaction.enabled
        },
        !local.redaction.enabled || local.redaction.deidentify_template == null ? {} : {
          deidentifyTemplate = local.redaction.deidentify_template
        },
        !local.redaction.enabled || local.redaction.inspect_template == null ? {} : {
          inspectTemplate = local.redaction.inspect_template
        }
      )
      bigqueryExportSettings = merge(
        {
          enabled = local.bigquery_export.enabled
        },
        !local.bigquery_export.enabled ? {} : {
          project = local.bigquery_export.project
        },
        !local.bigquery_export.enabled || local.bigquery_export.dataset == null ? {} : {
          dataset = local.bigquery_export.dataset
        }
      )
    },
    local._dg.llm_metrics_opted_out ? {
      metricAnalysisSettings = {
        llmMetricsOptedOut = true
      }
    } : {},
    local.audio_recording.gcs_bucket == null ? {} : {
      audioRecordingConfig = merge(
        {
          gcsBucket = local.audio_recording.gcs_bucket
        },
        local.audio_recording.gcs_path_prefix == null ? {} : {
          gcsPathPrefix = local.audio_recording.gcs_path_prefix
        }
      )
    }
  )
  # Platform-owned toolset files, in the agent export format.
  _kit_toolset_files = merge(
    {
      for k, v in local.toolsets :
      "overlay/toolsets/${k}/open_api_toolset/open_api_schema.yaml" => yamlencode(
        merge(yamldecode(file(v.openapi_spec)), {
          servers = [{ url = "$env_var", description = "Environment URL" }]
        })
      )
    },
    {
      for k, v in local.toolsets :
      "overlay/toolsets/${k}/${k}.json" => jsonencode({
        name          = uuidv5("url", "gecx-agent-studio/toolsets/${k}")
        displayName   = k
        description   = "OpenAPI toolset for ${k}, managed by Terraform."
        executionType = "SYNCHRONOUS"
        openApiToolset = merge(
          {
            apiAuthentication      = { serviceAgentIdTokenAuthConfig = {} }
            openApiSchema          = "toolsets/${k}/open_api_toolset/open_api_schema.yaml"
            serviceDirectoryConfig = { service = "$env_var" }
          },
          length(coalesce(v.allowed_ca_certs, [])) == 0 ? {} : {
            tlsConfig = {
              caCerts = [
                for i, cert in v.allowed_ca_certs : {
                  displayName = "ca-${i}"
                  # A path to a DER file, or the base64-encoded certificate.
                  cert = try(filebase64(cert), cert)
                }
              ]
            }
          }
        )
      })
    }
  )
  kit_files = {
    for app, config in var.agents_configs : app => merge(
      {
        "environment.json" = jsonencode({
          app = {
            loggingSettings = merge(local._kit_env_logging_common, {
              cloudLoggingSettings = {
                enableCloudLogging = config.enable_cloud_logging
              }
              conversationLoggingSettings = merge(
                {
                  disableConversationLogging = !config.enable_conversation_logging
                },
                local.retention_window == null ? {} : {
                  retentionWindow = local.retention_window
                }
              )
            })
          }
          tools = {
            for tool, data_store in local.app_data_store_tools[app] : tool => {
              dataStoreTool = {
                engineSource = {
                  dataStoreSources = [{ dataStore = { name = data_store } }]
                }
              }
            }
          }
          toolsets = {
            for k, v in local.toolsets : k => {
              openApiToolset = {
                serviceDirectoryConfig = { service = v.service_directory }
                url                    = "https://${v.uri}"
              }
            }
          }
        })
      },
      local._kit_toolset_files
    )
  }
}

resource "google_storage_bucket_object" "deployment_kit" {
  for_each = merge([
    for app, files in local.kit_files : {
      for path, content in files : "${app}/${path}" => content
    }
  ]...)
  bucket  = module.build-bucket.name
  name    = "kits/${each.key}"
  content = each.value
  content_type = (
    endswith(each.key, ".json")
    ? "application/json"
    : "application/yaml"
  )
}
