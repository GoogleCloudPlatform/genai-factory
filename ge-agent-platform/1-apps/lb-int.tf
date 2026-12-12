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
  _lb_int_allowed_ip_chunks = {
    for idx, chunk in chunklist(
      coalesce(var.lbs_configs.internal.allowed_ip_ranges, []), 10
    ) : idx => chunk
  }
  _lb_int_auto_keys = [
    for sk in sort(keys(local._lb_int_auto_sort_map)) :
    local._lb_int_auto_sort_map[sk]
  ]
  _lb_int_auto_sort_map = {
    for k, r in var.lbs_configs.internal.routes :
    format(
      "%d|%06d|%s",
      r.match_type == "full" ? 0 : 1,
      max(0, 999999 - length(r.path_prefix)),
      k
    ) => k
    if r.priority == null
  }
  _lb_int_available_priorities = [
    for i in range(1, length(var.lbs_configs.internal.routes) + 1) : i
    if !contains(local._lb_int_explicit_priorities, i)
  ]
  _lb_int_explicit_priorities = toset([
    for r in values(var.lbs_configs.internal.routes) : r.priority
    if r.priority != null
  ])
  _lb_int_resolved_by_prio = {
    for k, r in var.lbs_configs.internal.routes :
    format(
      "%010d",
      r.priority != null
      ? r.priority
      : local._lb_int_available_priorities[index(local._lb_int_auto_keys, k)]
      ) => merge(r, {
        priority = (
          r.priority != null
          ? r.priority
          : local._lb_int_available_priorities[
            index(local._lb_int_auto_keys, k)
          ]
        )
    })
  }
  address_ilb = (
    !var.lbs_configs.internal.enable
    ? null
    : var.lbs_configs.internal.ip_address != null
    ? var.lbs_configs.internal.ip_address
    : module.address-ilb[0].internal_addresses[
      "${var.name}-ilb-01"
    ].address
  )
  # Emit route_rules in ascending priority order (GCP API requirement).
  lb_internal_routes = [
    for pk in sort(keys(local._lb_int_resolved_by_prio)) :
    local._lb_int_resolved_by_prio[pk]
  ]
}

# Cloud Armor security policy
resource "google_compute_region_security_policy" "security_policy_internal" {
  count   = var.lbs_configs.internal.enable ? 1 : 0
  name    = "${var.name}-internal"
  project = var.project_id
  region  = var.region
  type    = "CLOUD_ARMOR"

  dynamic "rules" {
    for_each = local._lb_int_allowed_ip_chunks

    content {
      action      = "allow"
      priority    = tostring(100 + rules.key)
      description = "Allowed source IP ranges."

      match {
        versioned_expr = "SRC_IPS_V1"

        config {
          src_ip_ranges = rules.value
        }
      }
    }
  }

  rules {
    action      = "deny(403)"
    priority    = "2147483647"
    description = "Default deny rule."

    match {
      versioned_expr = "SRC_IPS_V1"

      config {
        src_ip_ranges = ["*"]
      }
    }
  }
}

module "address-ilb" {
  count = (
    var.lbs_configs.internal.enable &&
    var.lbs_configs.internal.ip_address == null
    ? 1 : 0
  )
  source     = "github.com/GoogleCloudPlatform/cloud-foundation-fabric//modules/net-address?ref=v60.0.0"
  project_id = var.project_id
  internal_addresses = {
    ilb-01 = {
      name       = "${var.name}-ilb-01"
      purpose    = "SHARED_LOADBALANCER_VIP"
      region     = var.region
      subnetwork = local.subnetwork
    }
  }
}

module "lb_internal_redirect" {
  count                = var.lbs_configs.internal.enable ? 1 : 0
  source               = "github.com/GoogleCloudPlatform/cloud-foundation-fabric//modules/net-lb-app-int?ref=v60.0.0"
  name                 = "${var.name}-internal-redirect"
  project_id           = var.project_id
  region               = var.region
  health_check_configs = {}
  address              = local.address_ilb
  urlmap_config = {
    description = "HTTP to HTTPS redirect."
    default_url_redirect = {
      https         = true
      response_code = "MOVED_PERMANENTLY_DEFAULT"
      strip_query   = false
    }
  }
  vpc_config = {
    network    = local.vpc
    subnetwork = local.subnetwork
  }
}

module "lb_internal" {
  count                = var.lbs_configs.internal.enable ? 1 : 0
  source               = "github.com/GoogleCloudPlatform/cloud-foundation-fabric//modules/net-lb-app-int?ref=v60.0.0"
  name                 = "${var.name}-internal"
  project_id           = var.project_id
  region               = var.region
  protocol             = "HTTPS"
  health_check_configs = {}
  address              = local.address_ilb
  backend_service_configs = {
    default = {
      port_name = ""
      backends = [
        { group = "gemini-enterprise" }
      ]
      health_checks = []
      security_policy = (
        google_compute_region_security_policy.security_policy_internal[0].id
      )
    }
  }
  neg_configs = {
    gemini-enterprise = {
      internet = {
        region   = var.region
        use_fqdn = true
        endpoints = {
          ge = {
            destination = var.lbs_configs.internal.target_fqdn
            port        = var.lbs_configs.internal.target_port
          }
        }
      }
    }
  }
  https_proxy_config = {
    certificate_manager_certificates = [
      for k, v in module.certificate_manager[0].certificates : v.id
    ]
  }
  urlmap_config = {
    default_service = "default"
    default_route_action = {
      url_rewrite = {
        host = var.lbs_configs.internal.target_fqdn
      }
    }
    host_rules = [
      {
        hosts        = [var.lbs_configs.internal.domain]
        path_matcher = "gemini-enterprise"
      }
    ]
    path_matchers = {
      gemini-enterprise = {
        default_service = "default"
        default_route_action = {
          url_rewrite = {
            host = var.lbs_configs.internal.target_fqdn
          }
        }
        route_rules = [
          for r in local.lb_internal_routes : {
            priority = r.priority
            service  = r.action == "rewrite" ? "default" : null
            match_rules = [
              {
                path = {
                  type  = r.match_type
                  value = r.path_prefix
                }
              }
            ]
            route_action = r.action == "rewrite" ? {
              url_rewrite = {
                host        = var.lbs_configs.internal.target_fqdn
                path_prefix = r.target_path
              }
            } : null
            url_redirect = r.action == "redirect" ? {
              host = coalesce(
                r.redirect_host,
                var.lbs_configs.internal.target_fqdn
              )
              https         = true
              path          = r.match_type == "full" ? r.target_path : null
              prefix        = r.match_type == "prefix" ? r.target_path : null
              response_code = r.redirect_response_code
              strip_query   = r.strip_query
            } : null
          }
        ]
      }
    }
  }
  vpc_config = {
    network    = local.vpc
    subnetwork = local.subnetwork
  }
}

# Private Cloud DNS zone for internal custom domain resolution
module "lb_internal_dns" {
  count = (
    var.lbs_configs.internal.enable &&
    var.lbs_configs.internal.create_dns_zone
    ? 1 : 0
  )
  source     = "github.com/GoogleCloudPlatform/cloud-foundation-fabric//modules/dns?ref=v60.0.0"
  project_id = var.project_id
  name       = var.name
  zone_config = {
    domain = "${var.lbs_configs.internal.domain}."
    private = {
      client_networks = [local.vpc]
    }
  }
  recordsets = {
    "A " = {
      records = [module.lb_internal[0].address]
      ttl     = 300
    }
  }
}

# LB certificate
module "certificate_manager" {
  count      = var.lbs_configs.internal.enable ? 1 : 0
  source     = "github.com/GoogleCloudPlatform/cloud-foundation-fabric//modules/certificate-manager?ref=v60.0.0"
  project_id = var.project_id
  certificates = {
    (var.name) = {
      location = var.region
      managed = {
        domains         = [var.lbs_configs.internal.domain]
        issuance_config = var.name
      }
    }
  }
  issuance_configs = {
    (var.name) = {
      location                   = var.region
      ca_pool                    = module.cas[0].ca_pool_id
      key_algorithm              = "ECDSA_P256"
      lifetime                   = "1814400s"
      rotation_window_percentage = 34
    }
  }
  depends_on = [module.cas]
}
