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
  multi_region = startswith(var.region, "europe") ? "eu" : "us"
  rep_endpoints = var.networking_config.create ? {
    aiplatform-mrep = "aiplatform.${local.multi_region}.rep.googleapis.com"
  } : {}
}

module "vpc" {
  count      = var.networking_config.create ? 1 : 0
  source     = "github.com/GoogleCloudPlatform/cloud-foundation-fabric//modules/net-vpc?ref=v61.0.0"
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

# Regional PSC endpoints for regional and multi-regional Google APIs
module "psc_endpoints" {
  count      = var.networking_config.create ? 1 : 0
  source     = "github.com/GoogleCloudPlatform/cloud-foundation-fabric//modules/net-psc-endpoint?ref=v61.0.0"
  project_id = module.projects.projects["host"].project_id
  prefix     = var.networking_config.vpc_name
  regional_apis = {
    for k, v in local.rep_endpoints : k => {
      # Allow cross-region access in the VPC for multi-regional *.rep endpoints.
      global_access = true
      network       = module.vpc[0].id
      region        = var.region
      subnetwork    = module.vpc[0].subnet_ids["${var.region}/${var.networking_config.subnet.name}"]
      target        = v
    }
  }
}

# Private managed DNS zones for regional and multi-regional Google APIs.
# Cloud DNS peering from PSC-I tenant projects evaluates private managed
# zones and ignores Cloud DNS response policies.
module "dns_private_zones" {
  for_each      = local.rep_endpoints
  source        = "github.com/GoogleCloudPlatform/cloud-foundation-fabric//modules/dns?ref=v61.0.0"
  project_id    = module.projects.projects["host"].project_id
  name          = "${var.networking_config.vpc_name}-${each.key}"
  force_destroy = !var.enable_deletion_protection
  zone_config = {
    domain = "${each.value}."
    private = {
      client_networks = [module.vpc[0].id]
    }
  }
  recordsets = {
    "A " = {
      ttl     = 300
      records = ["$addresses:psc"]
    }
  }
  context = {
    addresses = {
      psc = module.psc_endpoints[0].addresses.regional_apis[each.key]
    }
  }
}

# DNS policies for Google APIs
module "dns_policy_googleapis" {
  count      = var.networking_config.create ? 1 : 0
  source     = "github.com/GoogleCloudPlatform/cloud-foundation-fabric//modules/dns-response-policy?ref=v61.0.0"
  project_id = module.projects.projects["host"].project_id
  name       = "googleapis"
  factories_config = {
    rules = "./data/dns-policy-rules.yaml"
  }
  networks = { vpc = module.vpc[0].id }
}

# This is a minimal Secure Web Proxy (SWP) setup.
# An explicit proxy is required for Agent Runtimes using PSC-I
# to go to the Internet. You can substitute this with your favorite proxy.
module "secure-web-proxy" {
  count        = var.networking_config.create ? 1 : 0
  source       = "github.com/GoogleCloudPlatform/cloud-foundation-fabric//modules/net-swp?ref=v61.0.0"
  project_id   = module.projects.projects["host"].project_id
  region       = var.region
  name         = "proxy-0"
  network      = module.vpc[0].id
  subnetwork   = module.vpc[0].subnet_ids["${var.region}/${var.networking_config.subnet.name}"]
  policy_rules = var.networking_config.proxy_config.policy_rules
  gateway_config = {
    addresses = [var.networking_config.proxy_config.ip_address]
    ports     = [var.networking_config.proxy_config.port]
  }
}
