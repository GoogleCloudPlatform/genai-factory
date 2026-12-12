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

module "vpc" {
  count      = var.networking_config.create ? 1 : 0
  source     = "github.com/GoogleCloudPlatform/cloud-foundation-fabric//modules/net-vpc?ref=v60.0.0"
  project_id = module.projects.projects["host"].project_id
  name       = var.networking_config.vpc_name
  subnets = [
    merge(var.networking_config.subnet, { region = var.region })
  ]
  subnets_proxy_only = [
    merge(var.networking_config.subnet_proxy_only, { region = var.region })
  ]
  shared_vpc_host = true
  shared_vpc_service_projects = [
    module.projects.project_ids["service-01"]
  ]
}

# DNS policies for Google APIs
module "dns_policy_googleapis" {
  count      = var.networking_config.create ? 1 : 0
  source     = "github.com/GoogleCloudPlatform/cloud-foundation-fabric//modules/dns-response-policy?ref=v60.0.0"
  project_id = module.projects.projects["host"].project_id
  name       = "googleapis"
  factories_config = {
    rules = "./data/dns-policy-rules.yaml"
  }
  networks = { vpc = module.vpc[0].id }
}

# Optional Cloud NAT for regional managed proxy load balancers (required when
# using the internal custom domain ALB with a regional Internet NEG)
module "nat_managed_proxy" {
  count = (
    var.networking_config.create &&
    var.networking_config.enable_managed_proxy_nat
    ? 1 : 0
  )
  source         = "github.com/GoogleCloudPlatform/cloud-foundation-fabric//modules/net-cloudnat?ref=v60.0.0"
  project_id     = module.projects.projects["host"].project_id
  region         = var.region
  name           = "${var.networking_config.vpc_name}-proxy-nat"
  endpoint_types = ["ENDPOINT_TYPE_MANAGED_PROXY_LB"]
  router_name    = "${var.networking_config.vpc_name}-proxy-nat"
  router_network = module.vpc[0].id
}
