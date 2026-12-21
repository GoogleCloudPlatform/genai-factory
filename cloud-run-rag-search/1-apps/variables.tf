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

# Only used when ILBs are created.
# CA pools can't be recreated in the same project with the same name.
# This can be handy during experimentation
variable "ca_pool_name_suffix" {
  description = "The name suffix of the CA pool used for app ILB certificates."
  type        = string
  nullable    = false
  default     = "ca-pool-0"
}

variable "cloud_run_configs" {
  description = "The Cloud Run configurations."
  type = object({
    frontend = object({
      containers = optional(map(any), {
        frontend = {
          image = "us-docker.pkg.dev/cloudrun/container/hello"
          ports = {
            frontend = {
              container_port = 8080
            }
          }
        }
      })
      deletion_protection = optional(bool, true)
      ingress             = optional(string, "INGRESS_TRAFFIC_INTERNAL_LOAD_BALANCER")
      max_instance_count  = optional(number, 3)
      min_instance_count  = optional(number, 1)
      service_invokers    = optional(list(string), [])
      vpc_access_egress   = optional(string, "ALL_TRAFFIC")
      vpc_access_tags     = optional(list(string), [])
    })
    ingestion = object({
      containers = optional(map(any), {
        ingestion = {
          image = "us-docker.pkg.dev/cloudrun/container/hello"
        }
      })
      deletion_protection = optional(bool, true)
      ingress             = optional(string, "INGRESS_TRAFFIC_INTERNAL_ONLY")
      max_instance_count  = optional(number, 3)
      min_instance_count  = optional(number, 1)
      service_invokers    = optional(list(string), [])
      vpc_access_egress   = optional(string, "ALL_TRAFFIC")
      vpc_access_tags     = optional(list(string), [])
    })
  })
  nullable = false
  default = {
    frontend  = {}
    ingestion = {}
  }
}

variable "enable_deletion_protection" {
  description = "Whether deletion protection should be enabled."
  type        = bool
  nullable    = false
  default     = true
}

variable "ingestion_schedule_configs" {
  description = "The configuration of the Cloud Scheduler that calls invokes the Cloud Run ingestion job."
  type = object({
    attempt_deadline = optional(string, "60s")
    retry_count      = optional(number, 1)
    schedule         = optional(string, "*/30 * * * *")
  })
  nullable = false
  default  = {}
}

variable "lbs_configs" {
  description = "The load balancers configurations."
  type = object({
    external = optional(object({
      enable = optional(bool, true)
      # The optional load balancer IP address.
      # If not specified, the module will create one.
      ip_address        = optional(string)
      domain            = optional(string, "example.com")
      allowed_ip_ranges = optional(list(string), ["0.0.0.0/0"])
    }), {})
    internal = optional(object({
      enable = optional(bool, false)
      # The optional load balancer IP address.
      # If not specified, the module will create one.
      ip_address        = optional(string)
      domain            = optional(string, "example.com")
      allowed_ip_ranges = optional(list(string), ["0.0.0.0/0"])
    }), {})
  })
  nullable = false
  default = {
    external = {}
    internal = {}
  }
}

variable "name" {
  description = "The name of the resources. This is also the project suffix if a new project is created."
  type        = string
  nullable    = false
  default     = "gf-rrag-search-0"
}

variable "networking_config" {
  description = "The networking configuration. For vpc and subnet, pass full resource IDs or FAST keys such as 'main' (or '$networks:main') and 'main/europe-west1/default' (or '$subnets:main/europe-west1/default') from var.vpc_self_links and var.subnet_self_links."
  type = object({
    subnet = string
    vpc    = string
  })
  nullable = false
}


variable "prefix" {
  description = "The prefix to use for resources with globally unique names."
  type        = string
  nullable    = false
}

variable "project_id" {
  description = "The id of the project where to create the resources."
  type        = string
  nullable    = false
}

variable "region" {
  type        = string
  description = "The GCP region where to deploy the resources."
  nullable    = false
}

# Expected keys: service-01/gf-rrag-fe-0, service-01/gf-rrag-fe-build-0, service-01/gf-rrag-ing-0, service-01/gf-rrag-ing-build-0, service-01/gf-rrag-ing-sched-0, service-01/iac-rw
variable "service_account_emails" {
  description = "The service account emails. Each element is the email of the service account or the key of the map var.service_accounts."
  type        = map(string)
  nullable    = false
}

# Expected keys: service-01/gf-rrag-fe-0, service-01/gf-rrag-fe-build-0, service-01/gf-rrag-ing-0, service-01/gf-rrag-ing-build-0, service-01/gf-rrag-ing-sched-0, service-01/iac-rw
variable "service_account_ids" {
  description = "The service account ids. Each element is the id of the service account or the key of the map var.service_accounts."
  type        = map(string)
  nullable    = false
}

variable "vector_search_config" {
  description = "The Vector Search 2.0 collection and optional index configuration."
  type = object({
    data_schema = optional(any, {
      type = "object"
      properties = {
        description = { type = "string" }
        genre       = { type = "string" }
        rank        = { type = "integer" }
        rating      = { type = "number" }
        title       = { type = "string" }
        year        = { type = "integer" }
      }
    })
    index_config = optional(object({
      create            = optional(bool, false)
      distance_metric   = optional(string, "DOT_PRODUCT")
      feature_norm_type = optional(string, "UNIT_L2_NORM")
      filter_fields     = optional(list(string), ["genre", "year", "rating", "rank"])
      index_field       = optional(string, "text_embedding")
      max_replica_count = optional(number, 2)
      min_replica_count = optional(number, 2)
      mode              = optional(string, "STORAGE_OPTIMIZED")
      store_fields      = optional(list(string), ["title"])
    }), {})
    location = optional(string)
    vector_schema = optional(map(object({
      dense_vector = optional(object({
        dimensions = optional(number, 3072)
        vertex_embedding_config = optional(object({
          model_id      = optional(string, "gemini-embedding-001")
          task_type     = optional(string, "RETRIEVAL_DOCUMENT")
          text_template = string
        }))
      }))
      sparse_vector = optional(bool, false)
      })), {
      text_embedding = {
        dense_vector = {
          dimensions = 3072
          vertex_embedding_config = {
            model_id      = "gemini-embedding-001"
            task_type     = "RETRIEVAL_DOCUMENT"
            text_template = "title: {title}; description: {description}; genre: {genre}; year: {year}; rating: {rating}; rank: {rank}"
          }
        }
      }
    })
  })
  nullable = false
  default  = {}
}
