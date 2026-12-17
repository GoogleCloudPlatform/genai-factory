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
  _subnet_self_links = {
    for v in flatten([
      for vpc, subnets in var.subnet_self_links : [
        for k, link in coalesce(subnets, {}) : {
          key  = "${vpc}/${k}"
          link = link
        }
      ]
    ]) : v.key => v.link
  }
  iam_principals = merge(
    {
      for k, v in var.service_accounts
      : k => v.email
    },
    {
      for k, v in var.service_account_emails
      : k => v
    }
  )
  subnetwork = lookup(
    local._subnet_self_links,
    trimprefix(var.networking_config.subnet, "$subnets:"),
    var.networking_config.subnet
  )
  vpc = lookup(
    var.vpc_self_links,
    trimprefix(var.networking_config.vpc, "$networks:"),
    var.networking_config.vpc
  )
}
