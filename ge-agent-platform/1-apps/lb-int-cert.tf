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

module "cas" {
  count      = var.lbs_configs.internal.enable ? 1 : 0
  source     = "github.com/GoogleCloudPlatform/cloud-foundation-fabric//modules/certificate-authority-service?ref=v60.0.0"
  project_id = var.project_id
  location   = var.region
  ca_pool_config = {
    create_pool = {
      enterprise_tier = false
      name            = "${var.name}-${var.ca_pool_name_suffix}"
    }
  }
  ca_configs = {
    (var.name) = {
      deletion_protection                    = var.enable_deletion_protection
      skip_grace_period                      = true
      ignore_active_certificates_on_deletion = !var.enable_deletion_protection
      key_spec = {
        algorithm = "RSA_PKCS1_4096_SHA256"
      }
      subject = {
        common_name  = var.lbs_configs.internal.domain
        organization = var.name
      }
      key_usage = {
        cert_sign        = true
        crl_sign         = true
        key_encipherment = false
        server_auth      = false
      }
    }
  }
}
