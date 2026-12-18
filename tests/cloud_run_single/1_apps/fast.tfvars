# Copyright 2026 Google LLC
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#      http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

# variables from 0-prereqs

networking_config = {
  subnet = "$subnets:main/europe-west1/main-default"
  vpc    = "$networks:main"
}

subnet_self_links = {
  main = {
    "europe-west1/main-default" = "projects/test-net-0/regions/europe-west1/subnetworks/main-default"
  }
}

vpc_self_links = {
  main = "projects/test-net-0/global/networks/main-0"
}

prefix = "test"

project_id = "test-project"
number     = "123456789012"

region = "europe-west1"

service_account_emails = {
  "service-01/crun-0"       = "crun-0@test-gf-srun-0.iam.gserviceaccount.com"
  "service-01/crun-build-0" = "crun-build-0@test-gf-srun-0.iam.gserviceaccount.com"
  "service-01/iac-rw"       = "iac-rw@test-gf-srun-0.iam.gserviceaccount.com"
}

service_account_ids = {
  "service-01/crun-0"       = "projects/test-gf-srun-0/serviceAccounts/crun-0@test-gf-srun-0.iam.gserviceaccount.com"
  "service-01/crun-build-0" = "projects/test-gf-srun-0/serviceAccounts/crun-build-0@test-gf-srun-0.iam.gserviceaccount.com"
  "service-01/iac-rw"       = "projects/test-gf-srun-0/serviceAccounts/iac-rw@test-gf-srun-0.iam.gserviceaccount.com"
}

# variables from 1-apps

lbs_configs = {
  external = {
    domain = "example.com"
  }
  internal = {
    enable = true
  }
}
