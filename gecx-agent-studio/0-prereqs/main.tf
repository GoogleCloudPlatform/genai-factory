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
  effective_user_identity = coalesce(
    try(data.google_client_openid_userinfo.me[0].email, null),
    "tests@automation.com"
  )
}

module "projects" {
  source = "github.com/GoogleCloudPlatform/cloud-foundation-fabric//modules/project-factory?ref=v61.0.0"
  data_defaults = {
    billing_account = var.project_config.billing_account_id
    parent          = var.project_config.parent
    prefix          = var.prefix
    bucket = {
      force_destroy = !var.enable_deletion_protection
    }
    locations = {
      storage = var.region
    }
  }
  factories_config = {
    basepath = "./data"
    exclusions = {
      projects = var.networking_config.create ? [] : ["host"]
    }
    paths = {
      projects = "projects"
    }
  }
  context = {
    condition_vars = {
      networking_config = {
        host_project_id = var.networking_config.host_project_id
        region          = var.region
        subnet_name     = var.networking_config.subnet.name
      }
    }
  }
}

data "google_client_openid_userinfo" "me" {
  count = var.enable_iac_sa_impersonation ? 1 : 0
}

resource "google_service_account_iam_member" "me_sa_token_creator" {
  count              = var.enable_iac_sa_impersonation ? 1 : 0
  service_account_id = module.projects.service_accounts["service-01/iac-rw"].id
  role               = "roles/iam.serviceAccountTokenCreator"
  member             = "user:${local.effective_user_identity}"
}

# Prevents tampering with the data governance controls of the service project:
# only the iac-rw service account (and the listed break-glass principals) can
# change or delete the PII redaction templates and the tools endpoint control
# policy, even if other principals are project owners. Redaction fails open:
# CX Agent Studio stores conversations unredacted if a template is deleted.
resource "google_iam_deny_policy" "governance" {
  count = var.governance_deny_policy.enabled ? 1 : 0
  parent = urlencode(join("/", [
    "cloudresourcemanager.googleapis.com/projects",
    module.projects.projects["service-01"].project_id
  ]))
  name         = "gecx-governance-controls"
  display_name = "CX Agent Studio governance controls"
  rules {
    description = "Only automation can change the PII redaction templates and the tools endpoint control policy."
    deny_rule {
      denied_principals = ["principalSet://goog/public:all"]
      exception_principals = concat(
        [
          "principal://iam.googleapis.com/projects/-/serviceAccounts/${module.projects.service_accounts["service-01/iac-rw"].email}"
        ],
        var.governance_deny_policy.exception_principals
      )
      denied_permissions = [
        "ces.googleapis.com/securitySettings.update",
        "dlp.googleapis.com/deidentifyTemplates.delete",
        "dlp.googleapis.com/deidentifyTemplates.update",
        "dlp.googleapis.com/inspectTemplates.delete",
        "dlp.googleapis.com/inspectTemplates.update",
      ]
    }
  }
}
