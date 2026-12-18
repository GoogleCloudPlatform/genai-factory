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

location             = "eu"
region               = "europe-west4"
agent_gateway_region = "europe-west1"

networking_config = {
  subnet = "projects/test-gf-geap-hp-0/regions/europe-west1/subnetworks/sub-0"
  vpc    = "projects/test-gf-geap-hp-0/global/networks/net-0"
}

agent_gateway_config = {
  egress = {
    model_armor_config = {
      enable = true
    }
  }
}

gemini_enterprise_apps = {
  ge-app-eu = {
    assistant = {
      model_armor = {
        enable = true
      }
    }
    engine = {
      display_name = "Gemini Enterprise EU"
    }
  }
}

agent_registry_services = {
  eu-endpoint = {
    display_name = "EU Endpoint"
    location     = "eu"
    url          = "https://eu.example.com"
  }
  regional-endpoint = {
    display_name = "Regional Endpoint"
    url          = "https://regional.example.com"
  }
}

access_policies = {
  agw-geap = {
    display_name = "GEAP Egress Access Policy"
    rules = {
      eu-service = {
        description = "Allow calling stage-registered EU endpoint"
        principals  = ["principal://goog/subject/user@example.com"]
        endpoint_id = "eu-endpoint"
      }
      regional-service = {
        description = "Allow calling stage-registered regional endpoint"
        principals  = ["principal://goog/subject/user@example.com"]
        endpoint_id = "regional-endpoint"
      }
      external-endpoint = {
        description = "Allow calling external regional endpoint"
        principals  = ["principal://goog/subject/user@example.com"]
        endpoint_id = "external-endpoint"
      }
      registry-wide = {
        description = "Allow registry-wide egress"
        principals  = ["principal://goog/subject/registry@example.com"]
        registry    = true
      }
    }
  }
}
