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

name = "agw-geap"

project_id = "test-gf-geap-0"
number     = "1234567890"

region = "europe-west1"

enable_deletion_protection = false

networking_config = {
  subnet = "sub-0"
  vpc    = "net-0"
}

subnet_self_links = {
  sub-0 = "projects/test-gf-geap-hp-0/regions/europe-west1/subnetworks/sub-0"
}

vpc_self_links = {
  net-0 = "projects/test-gf-geap-hp-0/global/networks/net-0"
}

lbs_configs = {
  external = {
    allowed_ip_ranges = [
      "198.51.100.0/28",
      "198.51.100.16/28",
      "198.51.100.32/28",
      "198.51.100.48/28",
      "198.51.100.64/28",
      "198.51.100.80/28",
      "198.51.100.96/28",
      "198.51.100.112/28",
      "198.51.100.128/28",
      "198.51.100.144/28",
      "203.0.113.0/24",
    ]
    domain     = "gemini.example.com"
    enable     = true
    ip_address = "198.51.100.10"
    routes = {
      wif-app = {
        action        = "redirect"
        path_prefix   = "/wif"
        redirect_host = "auth.cloud.google"
        target_path   = "/signin/locations/global/workforcePools/pool-0/providers/idp-0"
      }
    }
  }
  internal = {
    allowed_ip_ranges = []
    create_dns_zone   = false
    domain            = "gemini.internal"
    enable            = true
    ip_address        = "10.0.0.50"
  }
}
