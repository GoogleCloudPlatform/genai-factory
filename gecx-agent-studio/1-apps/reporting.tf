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

# tfdoc:file:description BigQuery reporting views (KPIs) on the conversation export.

locals {
  create_reporting = (
    local.bigquery_export.enabled &&
    var.observability_config.reporting.enabled &&
    length(var.agents_configs) > 0
  )
  # All the export tables, with the app id from the table id.
  _reporting_source = join("\n  UNION ALL\n  ", [
    for k, v in google_bigquery_table.conversations : join(" ", [
      "SELECT '${k}' AS app_id, conversation_id, turn_index, create_time,",
      "app_version_id, deployment_id, messages, root_spans",
      "FROM `${v.project}.${v.dataset_id}.${v.table_id}`",
    ])
  ])
  _reporting_sql = {
    for k in ["conversations", "daily_kpis", "tool_calls", "turns"] :
    k => file("${path.module}/templates/reporting/${k}.sql")
  }
  # Each view is self-contained (no view depends on another view).
  _reporting_ctes = {
    source        = "source AS (\n  ${local._reporting_source}\n)"
    turns         = "turns AS (\n${local._reporting_sql.turns})"
    conversations = "conversations AS (\n${local._reporting_sql.conversations})"
  }
  reporting_views = {
    conversations = {
      description = "One row per conversation, with its outcome (ESCALATED, COMPLETED or ABANDONED), without conversation content."
      ctes        = ["source", "turns"]
    }
    daily_kpis = {
      description = "Daily KPIs per app and channel: volumes, containment, escalation and abandonment rates, latency, tool errors, guardrail triggers and LLM tokens."
      ctes        = ["source", "turns", "conversations"]
    }
    tool_calls = {
      description = "One row per tool call, with its latency and status, without arguments and responses."
      ctes        = ["source"]
    }
    turns = {
      description = "One row per turn, with latency, LLM tokens, tool calls and guardrail triggers, without conversation content."
      ctes        = ["source"]
    }
  }
}

module "reporting-dataset" {
  count          = local.create_reporting ? 1 : 0
  source         = "github.com/GoogleCloudPlatform/cloud-foundation-fabric//modules/bigquery-dataset?ref=v61.0.0"
  project_id     = var.project_id
  id             = replace("${var.name}_reporting", "-", "_")
  location       = upper(var.region_discovery_engine)
  friendly_name  = "CX Agent Studio reporting"
  description    = "KPIs of the CX Agent Studio apps, computed from the conversation export. The views don't expose conversation content."
  encryption_key = local._dg.encryption_keys.bigquery
  options = {
    delete_contents_on_destroy = !var.enable_deletion_protection
  }
  views = {
    for k, v in local.reporting_views : k => {
      description         = v.description
      deletion_protection = var.enable_deletion_protection
      use_legacy_sql      = false
      query = join("\n", [
        "WITH ${join(",\n", [for c in v.ctes : local._reporting_ctes[c]])}",
        local._reporting_sql[k],
      ])
    }
  }
  iam = (
    length(var.observability_config.reporting.readers) == 0
    ? {}
    : { "roles/bigquery.dataViewer" = var.observability_config.reporting.readers }
  )
}

# Authorizes the reporting views to read the conversation export on behalf of
# their readers, who have no access to the conversation content.
resource "google_bigquery_dataset_access" "reporting" {
  count      = local.create_reporting ? 1 : 0
  project    = var.project_id
  dataset_id = local.bigquery_export.dataset
  dataset {
    dataset {
      project_id = var.project_id
      dataset_id = module.reporting-dataset[0].dataset_id
    }
    target_types = ["VIEWS"]
  }
}
