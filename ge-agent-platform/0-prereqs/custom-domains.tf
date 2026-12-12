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
  _cert_manager_sa_email = (
    var.custom_domains_config.enable
    ? google_project_service_identity.custom_domains_cert_manager[0].email
    : null
  )
  _custom_domain_apis = var.custom_domains_config.enable ? toset([
    "certificatemanager.googleapis.com",
    "dns.googleapis.com",
    "privateca.googleapis.com",
  ]) : toset([])
  _custom_domain_service_iam_roles = var.custom_domains_config.enable ? toset([
    "roles/certificatemanager.owner",
    "roles/compute.loadBalancerAdmin",
    "roles/compute.securityAdmin",
    "roles/dns.admin",
    "roles/privateca.admin",
  ]) : toset([])
}

resource "google_project_service" "custom_domains" {
  for_each                   = local._custom_domain_apis
  project                    = module.projects.project_ids["service-01"]
  service                    = each.value
  disable_dependent_services = false
  disable_on_destroy         = false
}

resource "google_project_service_identity" "custom_domains_cert_manager" {
  provider   = google-beta
  count      = var.custom_domains_config.enable ? 1 : 0
  project    = module.projects.project_ids["service-01"]
  service    = "certificatemanager.googleapis.com"
  depends_on = [google_project_service.custom_domains]
}

resource "google_project_iam_member" "custom_domains_iac_rw" {
  for_each = local._custom_domain_service_iam_roles
  project  = module.projects.project_ids["service-01"]
  role     = each.value
  member   = module.projects.service_accounts["service-01/iac-rw"].iam_email
}

resource "google_project_iam_member" "custom_domains_cert_manager_agent" {
  for_each = var.custom_domains_config.enable ? toset([
    "roles/certificatemanager.serviceAgent",
    "roles/privateca.certificateRequester",
  ]) : toset([])
  project = module.projects.project_ids["service-01"]
  role    = each.value
  member  = "serviceAccount:${local._cert_manager_sa_email}"
}

# Allow service-01/iac-rw to bind service-project private DNS zones to the
# Shared VPC created by this stage.
resource "google_project_iam_member" "custom_domains_host_dns_admin" {
  count = (
    var.custom_domains_config.enable &&
    var.networking_config.create
    ? 1 : 0
  )
  project = module.projects.project_ids["host"]
  role    = "roles/dns.admin"
  member  = module.projects.service_accounts["service-01/iac-rw"].iam_email
}

# Optional Cloud NAT for regional managed proxy load balancers (required when
# using the internal custom domain ALB with a regional Internet NEG).
module "nat_managed_proxy" {
  count = (
    var.custom_domains_config.enable &&
    var.custom_domains_config.enable_managed_proxy_nat &&
    var.networking_config.create
    ? 1 : 0
  )
  source         = "github.com/GoogleCloudPlatform/cloud-foundation-fabric//modules/net-cloudnat?ref=v60.0.0"
  project_id     = module.projects.project_ids["host"]
  region         = var.region
  name           = "${var.networking_config.vpc_name}-proxy-nat"
  endpoint_types = ["ENDPOINT_TYPE_MANAGED_PROXY_LB"]
  router_name    = "${var.networking_config.vpc_name}-proxy-nat"
  router_network = module.vpc[0].id
}
