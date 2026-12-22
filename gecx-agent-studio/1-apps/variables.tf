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

# Conversational settings (languages, voice, time zone, tool execution mode)
# are only used when the app is created: after that, the app export in
# data/apps/<app id> controls them. Security and compliance settings
# (logging, redaction, retention, exports, lock) are owned by Terraform.
variable "agents_configs" {
  description = "The CX Agent Studio apps configurations, keyed by app id."
  type = map(object({
    # Data store tool name in the app export => key of var.datastores_configs
    # or id of an existing data store. Defaults to { kb_data_store = <app id> }
    # if a data store with the same key as the app exists.
    data_store_tools            = optional(map(string))
    enable_cloud_logging        = optional(bool, true)
    enable_conversation_logging = optional(bool, true)
    # Lock the app against changes (e.g. from the console). The cxas CLI
    # can't deploy to locked apps: unlock them for the deployment.
    locked              = optional(bool, false)
    speaking_rate       = optional(number)
    supported_languages = optional(list(string), ["en-US"])
    timezone            = optional(string, "Europe/Rome")
    tool_execution_mode = optional(string, "PARALLEL")
  }))
  nullable = false
  default = {
    cx-as-0 = {}
  }
  validation {
    condition = alltrue([
      for k, v in var.agents_configs : length(v.supported_languages) > 0
    ])
    error_message = "Each app must support at least one language."
  }
  validation {
    condition = alltrue([
      for k, v in var.agents_configs : (
        v.speaking_rate == null ||
        try(v.speaking_rate >= 0.25 && v.speaking_rate <= 2, false)
      )
    ])
    error_message = "speaking_rate must be null or in the range [0.25, 2.0]."
  }
}

variable "bucket_name" {
  description = "The name for all GCS buckets added after the prefix. If not specified, var.name is used instead."
  type        = string
  default     = null
}

variable "ca_pool_name_suffix" {
  description = "The name suffix of the CA pool issuing the internal load balancer certificate."
  type        = string
  nullable    = false
  default     = "ca-pool-0"
}

variable "ces_security_settings" {
  description = "The CX Agent Studio endpoint control policy: the only origins tools can call directly (tools using Service Directory are not affected). Set to null to leave it unmanaged. This resource cannot be deleted: on destroy it is only removed from the Terraform state."
  type = object({
    allowed_origins   = optional(list(string), [])
    enforcement_scope = optional(string, "ALWAYS")
  })
  default = {}
  validation {
    condition = (
      var.ces_security_settings == null ||
      contains(
        ["ALWAYS", "VPCSC_ONLY"],
        try(var.ces_security_settings.enforcement_scope, "")
      )
    )
    error_message = "enforcement_scope must be either ALWAYS or VPCSC_ONLY."
  }
  validation {
    condition = alltrue([
      for o in try(var.ces_security_settings.allowed_origins, []) :
      can(regex("^https?://[^/]+$", o))
    ])
    error_message = "Allowed origins must be in the form https://host[:port], without paths."
  }
}

variable "cloud_run_config" {
  description = "The sample private Cloud Run tool backend configuration."
  type = object({
    # The domain used for the internal certificate and the toolset URL
    # (run.<cert_common_name>).
    cert_common_name = optional(string, "example.com")
    containers = optional(map(any), {
      ai = {
        image = "us-docker.pkg.dev/cloudrun/container/hello"
        resources = {
          limits = {
            cpu    = "1000m"
            memory = "512Mi"
          }
        }
      }
    })
    enable                        = optional(bool, true)
    gpu_zonal_redundancy_disabled = optional(bool, null)
    ingress                       = optional(string, "INGRESS_TRAFFIC_INTERNAL_LOAD_BALANCER")
    max_instance_count            = optional(number, 3)
    min_instance_count            = optional(number, 1)
    node_selector                 = optional(map(string), null)
    # The key of var.service_directory_configs where to register the service.
    service_directory_namespace = optional(string, "example-com")
    service_invokers            = optional(list(string), [])
    vpc_access_egress           = optional(string, "ALL_TRAFFIC")
    vpc_access_tags             = optional(list(string), [])
  })
  nullable = false
  default  = {}
}

variable "data_governance_config" {
  description = "Security and compliance settings owned by Terraform and enforced on all apps (PII redaction, BigQuery export, retention, optional audio recordings and CMEK)."
  type = object({
    audio_recording = optional(object({
      enabled         = optional(bool, false)
      gcs_path_prefix = optional(string)
      retention_days  = optional(number, 30)
    }), {})
    bigquery_export = optional(object({
      enabled = optional(bool, true)
      # The id of an existing dataset in the project, in the EU (or US)
      # multi-region matching var.region_discovery_engine, dedicated to the
      # export. If null, a dataset is created.
      dataset_id = optional(string)
      # Partition expiration of the export tables (one per app). If null,
      # exported conversations never expire.
      retention_days = optional(number, 30)
    }), {})
    # If null, conversations are retained for 365 days.
    conversation_retention_days = optional(number)
    # Customer-managed encryption keys (CMEK). Keys and their IAM grants to
    # the service agents must be provisioned in advance.
    encryption_keys = optional(object({
      bigquery         = optional(string)
      discovery_engine = optional(string)
      storage          = optional(string)
    }), {})
    llm_metrics_opted_out = optional(bool, false)
    redaction = optional(object({
      enabled = optional(bool, true)
      # The ids of existing DLP templates. If null, templates are created.
      deidentify_template = optional(string)
      inspect_template    = optional(string)
      info_types = optional(list(string), [
        "CREDIT_CARD_NUMBER",
        "CREDIT_CARD_TRACK_NUMBER",
        "DATE_OF_BIRTH",
        "EMAIL_ADDRESS",
        "IBAN_CODE",
        "PASSPORT",
        "PERSON_NAME",
        "PHONE_NUMBER",
        "STREET_ADDRESS",
        "SWIFT_CODE",
      ])
      min_likelihood = optional(string, "LIKELY")
    }), {})
  })
  nullable = false
  default  = {}
  validation {
    condition = (
      var.data_governance_config.conversation_retention_days == null ||
      try(var.data_governance_config.conversation_retention_days > 0, false)
    )
    error_message = "conversation_retention_days must be null or a positive number."
  }
  validation {
    condition = (
      var.data_governance_config.bigquery_export.retention_days == null ||
      try(var.data_governance_config.bigquery_export.retention_days > 0, false)
    )
    error_message = "bigquery_export.retention_days must be null or a positive number."
  }
  validation {
    condition = contains(
      ["VERY_UNLIKELY", "UNLIKELY", "POSSIBLE", "LIKELY", "VERY_LIKELY"],
      var.data_governance_config.redaction.min_likelihood
    )
    error_message = "redaction.min_likelihood must be a valid DLP likelihood."
  }
}

variable "datastores_configs" {
  description = "The CX Agent Studio Datastores configurations."
  type = map(object({
    chunk_size                   = optional(number, 500)
    content_config               = optional(string, "CONTENT_REQUIRED")
    industry_vertical            = optional(string, "GENERIC")
    schema_path                  = optional(string)
    skip_default_schema_creation = optional(bool, true)
    solution_types               = optional(list(string), ["SOLUTION_TYPE_CHAT"])
  }))
  nullable = false
  default = {
    cx-as-0 = {
      schema_path = "data/datastores/ds-kb/knowledge_base_data_store_schema.json"
    }
  }
}

variable "enable_deletion_protection" {
  description = "Whether deletion protection should be enabled."
  type        = bool
  nullable    = false
  default     = true
}

variable "name" {
  description = "The name of the resources."
  type        = string
  nullable    = false
  default     = "cx-as-0"
}

variable "networking_config" {
  description = "The networking configuration. For vpc and subnet, pass full resource IDs or FAST keys such as 'main' (or '$networks:main') and 'main/europe-west1/default' (or '$subnets:main/europe-west1/default') from var.vpc_self_links and var.subnet_self_links."
  type = object({
    host_project_number = number
    subnet              = string
    vpc                 = string
  })
  nullable = false
}

variable "observability_config" {
  description = "Monitoring of the agents and of the data governance controls: alerts, log-based metrics, a Cloud Monitoring dashboard and BigQuery reporting views."
  type = object({
    alerts = optional(object({
      enabled = optional(bool, true)
      # Ids of existing notification channels, and emails for which
      # notification channels are created.
      notification_channels = optional(list(string), [])
      notification_emails   = optional(list(string), [])
      # Alert on any change to the apps not made by the automation service
      # account, e.g. from the console. Recommended in production.
      out_of_band_changes = optional(bool, false)
      # Set a threshold to null to disable the corresponding alert.
      thresholds = optional(object({
        api_errors_per_5m             = optional(number, 5)
        backend_5xx_per_5m            = optional(number, 5)
        guardrail_triggers_per_15m    = optional(number, 10)
        llm_fallbacks_per_10m         = optional(number, 5)
        quota_utilization_percent     = optional(number, 60)
        reasoning_loop_limits_per_10m = optional(number, 5)
        session_errors_per_5m         = optional(number, 5)
        tool_errors_per_5m            = optional(number, 5)
        turn_latency_p95_ms           = optional(number, 10000)
      }), {})
    }), {})
    dashboard = optional(bool, true)
    reporting = optional(object({
      enabled = optional(bool, true)
      # Principals allowed to query the reporting views, which exclude
      # conversation content. They don't get access to the export dataset.
      readers = optional(list(string), [])
    }), {})
  })
  nullable = false
  default  = {}
  validation {
    condition = alltrue([
      for m in var.observability_config.reporting.readers : can(regex(
        "^(user|group|serviceAccount|domain|principal|principalSet):", m
      ))
    ])
    error_message = "Reporting readers must be prefixed with user:, group:, serviceAccount:, domain:, principal: or principalSet:."
  }
  validation {
    condition = (
      var.observability_config.alerts.thresholds.quota_utilization_percent == null ||
      try(
        var.observability_config.alerts.thresholds.quota_utilization_percent > 0 &&
        var.observability_config.alerts.thresholds.quota_utilization_percent <= 100,
        false
      )
    )
    error_message = "quota_utilization_percent must be null or in the range (0, 100]."
  }
}

variable "prefix" {
  description = "The unique name prefix to be used for all global unique resources."
  type        = string
  nullable    = false
}

variable "project_id" {
  description = "The id of the project where to create the resources."
  type        = string
  nullable    = false
}

variable "region" {
  description = "The GCP region where to deploy the resources."
  type        = string
  nullable    = false
  default     = "europe-west1"
}

variable "region_discovery_engine" {
  description = "The multi-region where to deploy the data stores and the CX Agent Studio apps."
  type        = string
  nullable    = false
  default     = "eu"
  validation {
    condition = (
      var.region_discovery_engine == "eu" || var.region_discovery_engine == "us"
    )
    error_message = "region_discovery_engine should be set either to eu or us."
  }
}

# Expected keys: service-01/gecx-as-0 and service-01/iac-rw.
variable "service_account_emails" {
  description = "The service account emails. Each element is the email of the service account or the key of the map var.service_accounts."
  type        = map(string)
  nullable    = false
}

variable "service_directory_configs" {
  description = "The service to create in Service Directory (key is the namespace name)."
  type = map(object({
    cloud_dns_domain = optional(string)
    endpoints = optional(map(object({
      address   = string
      port      = number
      create_lb = optional(bool, true)
      metadata  = optional(map(string), {})
    })), {})
    services = optional(map(object({
      endpoints        = list(string)
      openapi_spec     = string
      allowed_ca_certs = optional(list(string))
      metadata         = optional(map(string), {})
    })), {})
  }))
  nullable = false
  default = {
    example-com = {
      cloud_dns_domain = "example.com"
      endpoints = {
        # A sample endpoint reached through a hybrid NEG. In a new VPC this is
        # the address of the sample internal load balancer, which emulates an
        # on-premises service. Replace it with the address of your
        # on-premises service.
        "onprem/onprem-01" = {
          address = "10.0.0.2"
          port    = 443
        }
      }
      services = {
        onprem = {
          endpoints    = ["onprem-01"]
          openapi_spec = "data/onprem/openapi-spec.yaml"
        }
      }
    }
  }
}

variable "zones" {
  description = "The three zones in the region in use (suffixes, e.g. b for europe-west1-b). They must exist in var.region."
  type        = list(string)
  nullable    = false
  default     = ["b", "c", "d"]
}
