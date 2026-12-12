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
  _lb_ext_allowed_ip_chunks = {
    for idx, chunk in chunklist(
      coalesce(var.lbs_configs.external.allowed_ip_ranges, []), 10
    ) : idx => chunk
  }
  _lb_ext_auto_keys = [
    for sk in sort(keys(local._lb_ext_auto_sort_map)) :
    local._lb_ext_auto_sort_map[sk]
  ]
  _lb_ext_auto_sort_map = {
    for k, r in var.lbs_configs.external.routes :
    format(
      "%d|%06d|%s",
      r.match_type == "full" ? 0 : 1,
      max(0, 999999 - length(r.path_prefix)),
      k
    ) => k
    if r.priority == null
  }
  _lb_ext_available_priorities = [
    for i in range(1, length(var.lbs_configs.external.routes) + 1) : i
    if !contains(local._lb_ext_explicit_priorities, i)
  ]
  _lb_ext_explicit_priorities = toset([
    for r in values(var.lbs_configs.external.routes) : r.priority
    if r.priority != null
  ])
  _lb_ext_resolved_by_prio = {
    for k, r in var.lbs_configs.external.routes :
    format(
      "%010d",
      r.priority != null
      ? r.priority
      : local._lb_ext_available_priorities[index(local._lb_ext_auto_keys, k)]
      ) => merge(r, {
        priority = (
          r.priority != null
          ? r.priority
          : local._lb_ext_available_priorities[
            index(local._lb_ext_auto_keys, k)
          ]
        )
    })
  }
  address_ext_glb = (
    !var.lbs_configs.external.enable
    ? null
    : var.lbs_configs.external.ip_address != null
    ? var.lbs_configs.external.ip_address
    : module.address-ext-glb[0].global_addresses[
      "${var.name}-ext-glb-01"
    ].address
  )
  # Emit route_rules in ascending priority order (GCP API requirement).
  lb_external_routes = [
    for pk in sort(keys(local._lb_ext_resolved_by_prio)) :
    local._lb_ext_resolved_by_prio[pk]
  ]
}

# Cloud Armor security policy
resource "google_compute_security_policy" "security_policy_external" {
  count   = var.lbs_configs.external.enable ? 1 : 0
  name    = "${var.name}-external"
  project = var.project_id

  dynamic "rule" {
    for_each = local._lb_ext_allowed_ip_chunks

    content {
      action      = "allow"
      priority    = tostring(100 + rule.key)
      description = "Allowed source IP ranges."

      match {
        versioned_expr = "SRC_IPS_V1"

        config {
          src_ip_ranges = rule.value
        }
      }
    }
  }

  rule {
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

module "address-ext-glb" {
  count = (
    var.lbs_configs.external.enable &&
    var.lbs_configs.external.ip_address == null
    ? 1 : 0
  )
  source     = "github.com/GoogleCloudPlatform/cloud-foundation-fabric//modules/net-address?ref=v60.0.0"
  project_id = var.project_id
  global_addresses = {
    ext-glb-01 = {
      name = "${var.name}-ext-glb-01"
    }
  }
}

module "lb_ext_glb_redirect" {
  count               = var.lbs_configs.external.enable ? 1 : 0
  source              = "github.com/GoogleCloudPlatform/cloud-foundation-fabric//modules/net-lb-app-ext?ref=v60.0.0"
  project_id          = var.project_id
  name                = "${var.name}-external-redirect"
  use_classic_version = false
  forwarding_rules_config = {
    "" = { address = local.address_ext_glb }
  }
  health_check_configs = {}
  urlmap_config = {
    description = "HTTP to HTTPS redirect."
    default_url_redirect = {
      https         = true
      response_code = "MOVED_PERMANENTLY_DEFAULT"
      strip_query   = false
    }
  }
}

module "lb_ext_glb" {
  count               = var.lbs_configs.external.enable ? 1 : 0
  source              = "github.com/GoogleCloudPlatform/cloud-foundation-fabric//modules/net-lb-app-ext?ref=v60.0.0"
  project_id          = var.project_id
  name                = "${var.name}-ext-glb-01"
  use_classic_version = false
  protocol            = "HTTPS"
  forwarding_rules_config = {
    "" = { address = local.address_ext_glb }
  }
  backend_service_configs = {
    default = {
      port_name = ""
      backends = [
        { group = "gemini-enterprise" }
      ]
      health_checks = []
      security_policy = (
        google_compute_security_policy.security_policy_external[0].id
      )
    }
  }
  health_check_configs = {}
  neg_configs = {
    gemini-enterprise = {
      internet = {
        use_fqdn = true
        endpoints = {
          ge = {
            destination = var.lbs_configs.external.target_fqdn
            port        = var.lbs_configs.external.target_port
          }
        }
      }
    }
  }
  ssl_certificates = {
    managed_configs = {
      default = {
        domains = [var.lbs_configs.external.domain]
      }
    }
  }
  urlmap_config = {
    default_service = "default"
    default_route_action = {
      url_rewrite = {
        host = var.lbs_configs.external.target_fqdn
      }
    }
    host_rules = [
      {
        hosts        = [var.lbs_configs.external.domain]
        path_matcher = "gemini-enterprise"
      }
    ]
    path_matchers = {
      gemini-enterprise = {
        default_service = "default"
        default_route_action = {
          url_rewrite = {
            host = var.lbs_configs.external.target_fqdn
          }
        }
        route_rules = [
          for r in local.lb_external_routes : {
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
                host        = var.lbs_configs.external.target_fqdn
                path_prefix = r.target_path
              }
            } : null
            url_redirect = r.action == "redirect" ? {
              host = coalesce(
                r.redirect_host,
                var.lbs_configs.external.target_fqdn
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
}
