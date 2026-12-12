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

networking_config = {
  subnet = "projects/test-gf-geap-hp-0/regions/europe-west1/subnetworks/sub-0"
  vpc    = "projects/test-gf-geap-hp-0/global/networks/net-0"
}

lbs_configs = {
  external = {
    allowed_ip_ranges = ["203.0.113.0/24"]
    domain            = "gemini.example.com"
    enable            = true
    routes = {
      default = {
        path_prefix = "/"
        priority    = 100
        target_path = "/u/0/cid/00000000-0000-0000-0000-000000000000"
      }
      finance = {
        path_prefix = "/finance"
        priority    = 10
        target_path = "/u/0/cid/11111111-1111-1111-1111-111111111111"
      }
    }
  }
  internal = {
    allowed_ip_ranges = ["10.0.0.0/8"]
    domain            = "gemini.internal"
    enable            = true
    routes = {
      finance = {
        match_type  = "prefix"
        path_prefix = "/finance"
        target_path = "/u/0/cid/11111111-1111-1111-1111-111111111111"
      }
      finance-reports = {
        match_type  = "prefix"
        path_prefix = "/finance/reports"
        target_path = "/u/0/cid/22222222-2222-2222-2222-222222222222"
      }
    }
  }
}
