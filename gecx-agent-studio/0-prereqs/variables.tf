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

variable "enable_deletion_protection" {
  description = "Whether deletion protection should be enabled."
  type        = bool
  nullable    = false
  default     = true
}

variable "enable_iac_sa_impersonation" {
  description = "Whether the user running this module should be granted serviceAccountTokenCreator on the automation service account."
  type        = bool
  default     = true
}

variable "governance_deny_policy" {
  description = "IAM deny policy that prevents principals other than the iac-rw service account and the listed exceptions from changing or deleting the PII redaction templates and the tools endpoint control policy. Creating it requires roles/iam.denyAdmin on the organization."
  type = object({
    enabled = optional(bool, false)
    # Break-glass principals, in the IAM v2 format (e.g.
    # principalSet://goog/group/security-admins@example.com).
    exception_principals = optional(list(string), [])
  })
  nullable = false
  default  = {}
  validation {
    condition = alltrue([
      for p in var.governance_deny_policy.exception_principals :
      can(regex("^principal(Set)?://", p))
    ])
    error_message = "Exception principals must use the IAM v2 format, e.g. principalSet://goog/group/admins@example.com."
  }
}

variable "networking_config" {
  description = "The networking configuration."
  type = object({
    create              = optional(bool, true)
    host_project_id     = optional(string, "prj-host-0")
    host_project_number = optional(number)
    subnet = optional(object({
      ip_cidr_range = optional(string, "10.0.0.0/24")
      name          = optional(string, "sub-0")
    }), {})
    subnet_proxy_only = optional(object({
      ip_cidr_range = optional(string, "10.20.0.0/24")
      name          = optional(string, "proxy-only-sub-0")
    }), {})
    vpc_name = optional(string, "net-0")
  })
  nullable = false
  default  = {}
  validation {
    condition = (
      var.networking_config.create ||
      var.networking_config.host_project_number != null
    )
    error_message = "networking_config.host_project_number must be set when networking_config.create is false."
  }
}


variable "prefix" {
  description = "The name prefix to use for resources with a globally unique name."
  type        = string
  nullable    = false
}

variable "project_config" {
  description = "The project configuration."
  type = object({
    billing_account_id = optional(string)
    parent             = optional(string)
  })
  nullable = false
  validation {
    condition = (
      var.project_config.parent == null ||
      can(regex("(organizations|folders)/[0-9]+", var.project_config.parent))
    )
    error_message = "Parent must be of the form folders/folder_id or organizations/organization_id."
  }
}

variable "region" {
  description = "The region where to create the buckets."
  type        = string
  default     = "europe-west1"
}
