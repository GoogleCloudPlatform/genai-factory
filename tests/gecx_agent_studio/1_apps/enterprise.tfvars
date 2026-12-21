# Copyright 2026 Google LLC
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#      http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

# variables from 0-prereqs

networking_config = {
  host_project_number = 123456789012
  subnet              = "projects/prefix-gf-gecx-as-hp-0/regions/europe-west1/subnetworks/sub-0"
  vpc                 = "projects/prefix-gf-gecx-as-hp-0/global/networks/net-0"
}

prefix = "prefix"

project_id = "your-project"

region = "europe-west1"

service_account_emails = {
  "service-01/gecx-as-0" = "gecx-as-0@prefix-gf-gecx-as-0.iam.gserviceaccount.com"
  "service-01/iac-rw"    = "iac-rw@prefix-gf-gecx-as-0.iam.gserviceaccount.com"
}

# enterprise configuration

agents_configs = {
  cx-as-0 = {
    locked = true
  }
  cx-as-1 = {
    data_store_tools = {
      kb_data_store = "cx-as-0"
    }
    supported_languages = ["en-US", "it-IT"]
    speaking_rate       = 1
  }
}

ces_security_settings = {
  allowed_origins   = ["https://api.example.com"]
  enforcement_scope = "VPCSC_ONLY"
}

cloud_run_config = {
  enable = false
}

data_governance_config = {
  audio_recording = {
    enabled         = true
    gcs_path_prefix = "$project/$location/$app/$date/$session/"
    retention_days  = 90
  }
  bigquery_export = {
    dataset_id     = "cx_analytics"
    retention_days = 400
  }
  conversation_retention_days = 90
  encryption_keys = {
    bigquery         = "projects/kms-prj/locations/europe/keyRings/cx/cryptoKeys/bq"
    discovery_engine = "projects/kms-prj/locations/europe/keyRings/cx/cryptoKeys/de"
    storage          = "projects/kms-prj/locations/europe-west1/keyRings/cx/cryptoKeys/gcs"
  }
  redaction = {
    deidentify_template = "projects/your-project/locations/europe/deidentifyTemplates/corp-deidentify"
    inspect_template    = "projects/your-project/locations/europe/inspectTemplates/corp-inspect"
  }
}

enable_deletion_protection = false

observability_config = {
  alerts = {
    notification_emails = ["cx-oncall@example.com"]
    out_of_band_changes = true
    thresholds = {
      guardrail_triggers_per_15m = 5
      quota_utilization_percent  = 75
      tool_errors_per_5m         = null
      turn_latency_p95_ms        = 8000
    }
  }
  reporting = {
    readers = ["group:cx-analysts@example.com"]
  }
}

service_directory_configs = {}
