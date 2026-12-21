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
  # Base64 of the DER-encoded CA certificates in the chain, trusted by the
  # toolset.
  run_ca_certs_der_b64 = (
    var.cloud_run_config.enable
    ? [
      for m in regexall(
        "-----BEGIN CERTIFICATE-----([^-]+)-----END CERTIFICATE-----",
        module.cas[0].ca_chains[var.name]
      ) : replace(m[0], "/\\s/", "")
    ]
    : []
  )
}

# Private CA issuing the internal load balancer certificate: private keys
# are generated and rotated by Certificate Manager, and are never stored
# in the code repository or in the Terraform state.
module "cas" {
  count      = var.cloud_run_config.enable ? 1 : 0
  source     = "github.com/GoogleCloudPlatform/cloud-foundation-fabric//modules/certificate-authority-service?ref=v61.0.0"
  project_id = var.project_id
  location   = var.region
  ca_pool_config = {
    create_pool = {
      name = "${var.name}-${var.ca_pool_name_suffix}"
    }
  }
  ca_configs = {
    (var.name) = {
      deletion_protection                    = var.enable_deletion_protection
      skip_grace_period                      = true
      ignore_active_certificates_on_deletion = !var.enable_deletion_protection
      subject = {
        common_name  = var.cloud_run_config.cert_common_name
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

module "certificate-manager" {
  count      = var.cloud_run_config.enable ? 1 : 0
  source     = "github.com/GoogleCloudPlatform/cloud-foundation-fabric//modules/certificate-manager?ref=v61.0.0"
  project_id = var.project_id
  certificates = {
    # A different name than the self-managed certificate used by previous
    # versions, so that upgrades create the new certificate and update the
    # load balancer before deleting the old certificate.
    "${var.name}-managed" = {
      location = var.region
      managed = {
        domains         = [local.run_hostname]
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
  # Wait for the root CA to be enabled before creating the issuance config,
  # since ca_pool_id only depends on the CA pool resource.
  depends_on = [module.cas]
}

module "address-ilb" {
  count      = var.cloud_run_config.enable ? 1 : 0
  source     = "github.com/GoogleCloudPlatform/cloud-foundation-fabric//modules/net-address?ref=v61.0.0"
  project_id = var.project_id
  internal_addresses = {
    ilb-01 = {
      purpose    = "SHARED_LOADBALANCER_VIP"
      region     = var.region
      subnetwork = local.subnetwork
    }
  }
  context = {
    subnets = local._subnet_self_links
  }
}

module "lb_internal_redirect" {
  count                = var.cloud_run_config.enable ? 1 : 0
  source               = "github.com/GoogleCloudPlatform/cloud-foundation-fabric//modules/net-lb-app-int?ref=v61.0.0"
  name                 = "${var.name}-internal-redirect"
  project_id           = var.project_id
  region               = var.region
  health_check_configs = {}
  address              = module.address-ilb[0].internal_addresses["ilb-01"].address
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
  context = {
    networks = var.vpc_self_links
    subnets  = local._subnet_self_links
  }
}

module "lb_internal" {
  count                = var.cloud_run_config.enable ? 1 : 0
  source               = "github.com/GoogleCloudPlatform/cloud-foundation-fabric//modules/net-lb-app-int?ref=v61.0.0"
  name                 = "${var.name}-internal"
  project_id           = var.project_id
  region               = var.region
  protocol             = "HTTPS"
  health_check_configs = {}
  address              = module.address-ilb[0].internal_addresses["ilb-01"].address
  backend_service_configs = {
    default = {
      port_name = ""
      backends = [
        { group = "${var.name}-internal" }
      ]
      health_checks = []
    }
  }
  neg_configs = {
    ("${var.name}-internal") = {
      cloudrun = {
        region = var.region
        target_service = {
          name = module.cloud-run[0].service_name
        }
      }
    }
  }
  https_proxy_config = {
    certificate_manager_certificates = [
      for k, v in module.certificate-manager[0].certificates : v.id
    ]
  }
  vpc_config = {
    network    = local.vpc
    subnetwork = local.subnetwork
  }
  context = {
    networks = var.vpc_self_links
    subnets  = local._subnet_self_links
  }
}

# Upgrade path for deployments created before the sample became optional.
moved {
  from = module.address-ilb
  to   = module.address-ilb[0]
}

moved {
  from = module.certificate-manager
  to   = module.certificate-manager[0]
}

moved {
  from = module.lb_internal
  to   = module.lb_internal[0]
}

moved {
  from = module.lb_internal_redirect
  to   = module.lb_internal_redirect[0]
}
