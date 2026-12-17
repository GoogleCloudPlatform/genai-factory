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

variable "agent_gateway_ids" {
  description = "The ids of the Agent Gateways governing the traffic to (ingress) and from (egress) the agent. Deploy them with the ge-agent-platform factory. Setting either turns PSC-I off, as the API rejects the two together: the agent then reaches the VPC through the connectivity template of the gateway."
  type = object({
    egress  = optional(string)
    ingress = optional(string)
  })
  nullable = false
  default  = {}
}

variable "agent_runtime_config" {
  description = "The agent configuration."
  type = object({
    agent_framework = optional(string, "google-adk")
    auth_config = optional(object({
      allowed_oauth_client_ids = optional(list(string), [])
      expected_iap_audience    = optional(string)
      expected_oidc_audience   = optional(string)
    }), {})
    class_methods              = optional(string)
    enable_adk_msg_capture     = optional(bool, false)
    enable_adk_telemetry       = optional(bool, true)
    enable_psc_i               = optional(bool, true)
    enable_runtime_bound_token = optional(bool, false)
    max_instances              = optional(number, 5)
    min_instances              = optional(number, 1)
    model_location             = optional(string, "eu")
    python_version             = optional(string, "3.13")
  })
  nullable = false
  default  = {}
}

variable "dns_peering_configs" {
  description = "DNS peering configurations for the Agent Runtime network."
  type = map(object({
    target_network_name = optional(string)
    target_project_id   = optional(string)
  }))
  default = {
    "." = {}
  }
}

variable "enable_deletion_protection" {
  description = "Whether deletion protection should be enabled."
  type        = bool
  nullable    = false
  default     = true
}

variable "name" {
  description = "The name of the agent."
  type        = string
  nullable    = false
  default     = "agent-0"
}

variable "network_attachment_id" {
  description = "Optional existing PSC-I network attachment ID. When null and var.agent_gateway_ids is unset, this stage creates a network attachment in var.project_id targeting var.networking_config.subnet."
  type        = string
  default     = null
}

variable "networking_config" {
  description = "The networking configuration. For vpc and subnet, pass full resource IDs or FAST keys such as 'main' (or '$networks:main') and 'main/europe-west1/default' (or '$subnets:main/europe-west1/default') from var.vpc_self_links and var.subnet_self_links."
  type = object({
    subnet = optional(string)
    vpc    = string
  })
  nullable = false
}

variable "number" {
  description = "The project number where to create the resources."
  type        = string
  nullable    = false
}

variable "prefix" {
  description = "The unique name prefix to be used for all global unique resources."
  type        = string
  nullable    = false
}

variable "project_id" {
  description = "The project ID where to create the resources."
  type        = string
  nullable    = false
}

variable "proxy_config" {
  description = "The proxy configuration."
  type = object({
    ip_address = string
    port       = number
  })
  nullable = false
}

variable "region" {
  type        = string
  description = "The GCP region where to deploy the resources."
  nullable    = false
}

# Expected keys: service-01/iac-rw
variable "service_account_emails" {
  description = "The service account emails."
  type        = map(string)
  nullable    = false
}

variable "source_config" {
  description = "The source file configurations."
  type = object({
    app_path          = optional(string, "./apps/adk")
    entrypoint_module = optional(string, "agent")
    entrypoint_object = optional(string, "agent")
    # path of the requirements.txt file inside the tar.gz archive
    requirements_path = optional(string, "requirements.txt")
  })
  nullable = false
  default  = {}
}
