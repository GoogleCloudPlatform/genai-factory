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

# Same-project DLP templates, BigQuery datasets and buckets need no extra
# IAM grants: the CX Agent Studio service agent role already covers them.

locals {
  _create_bq_dataset = (
    local._dg.bigquery_export.enabled &&
    local._dg.bigquery_export.dataset_id == null
  )
  _create_dlp_templates = {
    deidentify = (
      local._dg.redaction.enabled &&
      local._dg.redaction.deidentify_template == null
    )
    inspect = (
      local._dg.redaction.enabled &&
      local._dg.redaction.inspect_template == null
    )
  }
  audio_recording = {
    gcs_bucket = (
      local._dg.audio_recording.enabled
      ? "gs://${module.audio-bucket[0].name}"
      : null
    )
    gcs_path_prefix = local._dg.audio_recording.gcs_path_prefix
  }
  bigquery_export = {
    enabled = local._dg.bigquery_export.enabled
    project = local._dg.bigquery_export.enabled ? var.project_id : null
    dataset = (
      local._dg.bigquery_export.enabled
      ? coalesce(
        local._dg.bigquery_export.dataset_id,
        try(module.bigquery-dataset[0].dataset_id, null)
      )
      : null
    )
  }
  # DLP templates must be in "europe" for "eu" apps, and in the same
  # location as the app otherwise.
  dlp_location = (
    var.region_discovery_engine == "eu"
    ? "europe"
    : var.region_discovery_engine
  )
  redaction = {
    enabled = local._dg.redaction.enabled
    deidentify_template = (
      local._dg.redaction.enabled
      ? (
        local._create_dlp_templates.deidentify
        ? join("/", [
          google_data_loss_prevention_deidentify_template.default[0].parent,
          "deidentifyTemplates",
          google_data_loss_prevention_deidentify_template.default[0].template_id
        ])
        : local._dg.redaction.deidentify_template
      )
      : null
    )
    inspect_template = (
      local._dg.redaction.enabled
      ? (
        local._create_dlp_templates.inspect
        ? join("/", [
          google_data_loss_prevention_inspect_template.default[0].parent,
          "inspectTemplates",
          google_data_loss_prevention_inspect_template.default[0].template_id
        ])
        : local._dg.redaction.inspect_template
      )
      : null
    )
  }
}

# PII redaction of conversation history, Cloud Logging, BigQuery exports
# and audio recordings. Warning: if a template referenced by an app is
# deleted or not accessible, CX Agent Studio logs data unredacted.
resource "google_data_loss_prevention_inspect_template" "default" {
  count        = local._create_dlp_templates.inspect ? 1 : 0
  parent       = "projects/${var.project_id}/locations/${local.dlp_location}"
  template_id  = "${var.name}-inspect"
  display_name = "${var.name} conversations inspection"
  description  = "Sensitive data detected in CX Agent Studio conversations."
  inspect_config {
    min_likelihood = local._dg.redaction.min_likelihood
    dynamic "info_types" {
      for_each = toset(local._dg.redaction.info_types)
      content {
        name = info_types.value
      }
    }
  }
}

resource "google_data_loss_prevention_deidentify_template" "default" {
  count        = local._create_dlp_templates.deidentify ? 1 : 0
  parent       = "projects/${var.project_id}/locations/${local.dlp_location}"
  template_id  = "${var.name}-deidentify"
  display_name = "${var.name} conversations de-identification"
  description  = "Replaces sensitive data in CX Agent Studio conversations with its info type."
  deidentify_config {
    info_type_transformations {
      transformations {
        primitive_transformation {
          replace_with_info_type_config = true
        }
      }
    }
  }
}

# Conversation history export for analytics. The dataset must be in the
# multi-region matching the app location (EU or US), otherwise
# CX Agent Studio silently exports to a different dataset.
module "bigquery-dataset" {
  count          = local._create_bq_dataset ? 1 : 0
  source         = "github.com/GoogleCloudPlatform/cloud-foundation-fabric//modules/bigquery-dataset?ref=v61.0.0"
  project_id     = var.project_id
  id             = replace("${var.name}_conversations", "-", "_")
  location       = upper(var.region_discovery_engine)
  encryption_key = local._dg.encryption_keys.bigquery
  options = {
    delete_contents_on_destroy = !var.enable_deletion_protection
  }
}

# Conversation export tables, one per app (the table id is the app id).
# CX Agent Studio creates missing tables with a fixed 30-day partition
# expiration, and doesn't change the retention of existing ones: creating them
# here makes it configurable, and ensures the table exists even if the export
# is enabled after the app was created. CX Agent Studio silently drops rows if
# the column types and modes don't match exactly what it expects.
resource "google_bigquery_table" "conversations" {
  for_each            = local.bigquery_export.enabled ? var.agents_configs : {}
  project             = var.project_id
  dataset_id          = local.bigquery_export.dataset
  table_id            = each.key
  description         = "Conversation history of the ${each.key} CX Agent Studio app, one row per turn. Written by CX Agent Studio."
  deletion_protection = var.enable_deletion_protection
  schema              = file("${path.module}/data/bigquery/conversations-schema.json")
  time_partitioning {
    type  = "DAY"
    field = "create_time"
    expiration_ms = (
      local._dg.bigquery_export.retention_days == null
      ? null
      : local._dg.bigquery_export.retention_days * 86400000
    )
  }
  dynamic "encryption_configuration" {
    for_each = local._dg.encryption_keys.bigquery == null ? [] : [""]
    content {
      kms_key_name = local._dg.encryption_keys.bigquery
    }
  }
  # CX Agent Studio needs this exact key to replace a turn exported twice
  # instead of duplicating it.
  table_constraints {
    primary_key {
      columns = ["project_id", "conversation_id", "turn_index"]
    }
  }
  lifecycle {
    # CX Agent Studio adds new columns itself.
    ignore_changes = [schema]
  }
}

# Audio recordings of voice sessions (redacted if redaction is enabled).
module "audio-bucket" {
  count                    = local._dg.audio_recording.enabled ? 1 : 0
  source                   = "github.com/GoogleCloudPlatform/cloud-foundation-fabric//modules/gcs?ref=v61.0.0"
  project_id               = var.project_id
  prefix                   = var.prefix
  name                     = "${local.bucket_name}-audio"
  location                 = var.region
  versioning               = false
  force_destroy            = !var.enable_deletion_protection
  encryption_key           = local._dg.encryption_keys.storage
  public_access_prevention = "enforced"
  lifecycle_rules = {
    delete-recordings = {
      action    = { type = "Delete" }
      condition = { age = local._dg.audio_recording.retention_days }
    }
  }
}
