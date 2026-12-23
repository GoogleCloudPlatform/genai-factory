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
"""Lints the packaged sample agent, as done by the deployment commands.

Runs the actual templates/outputs.sh with the kit rendered by
deployment-kit.tf. Commands calling Google Cloud are replaced with stubs:
only `cxas lint`, which needs no credentials, is executed. uvx downloads
cxas-scrapi from PyPI, unless it is already in the uv cache.
"""

import json
import os
from pathlib import Path
import shutil
import subprocess

import pytest

STAGE = Path(__file__).resolve().parents[2] / "gecx-agent-studio/1-apps"
TERRAFORM_BIN = os.environ.get("TERRAFORM", "terraform")

# Values normally coming from the resources of the stage.
STUB_TF = """
variable "agents_configs" {
  default = {
    cx-as-0 = { enable_cloud_logging = true, enable_conversation_logging = true }
  }
}

locals {
  _dg             = { llm_metrics_opted_out = true }
  audio_recording = { gcs_bucket = "gs://audio", gcs_path_prefix = "calls/" }
  bigquery_export = { enabled = true, project = "p", dataset = "d" }
  redaction = {
    enabled             = true
    deidentify_template = "projects/p/locations/europe/deidentifyTemplates/d"
    inspect_template    = "projects/p/locations/europe/inspectTemplates/i"
  }
  retention_window = "7776000s"
  app_data_store_tools = {
    cx-as-0 = {
      kb_data_store = "projects/p/locations/eu/collections/default_collection/dataStores/ds"
    }
  }
  toolsets = {
    for k, v in { onprem = "onprem", run = "cloud-run" } : "${k}_example_com" => {
      allowed_ca_certs  = [base64encode("ca")]
      openapi_spec      = "data/${v}/openapi-spec.yaml"
      service_directory = "projects/p/locations/europe-west1/namespaces/example-com/services/${k}"
      uri               = "${k}.example.com"
    }
  }
  rendered = jsonencode({
    kit = local.kit_files["cx-as-0"]
    script = templatefile("templates/outputs.sh", {
      agents = {
        cx-as-0 = {
          app_name = "projects/p/locations/eu/apps/cx-as-0"
          kit_url  = "gs://build/kits/cx-as-0"
        }
      }
      bucket_url_kb           = "gs://kb"
      datastores              = {}
      iac_sa_email            = "iac-rw@p.iam.gserviceaccount.com"
      project_id              = "p"
      region_discovery_engine = "eu"
    })
  })
}
"""

# `gcloud storage cp` downloads the kit to ./build.
GCLOUD_STUB = """#!/bin/bash
if [ "$1" = storage ]; then cp -r ./kits/cx-as-0 ./build/; else echo token; fi
"""

# Called as: uvx --from cxas-scrapi==<version> cxas --no-input <command> ...
UVX_STUB = """#!/bin/bash
echo "$5" >> ./cxas-commands
if [ "$5" = lint ]; then exec "$REAL_UVX" "$@"; fi
"""


def test_packaged_agent_passes_cxas_lint(tmp_path: Path):
  if shutil.which(TERRAFORM_BIN) is None:
    pytest.skip(f"{TERRAFORM_BIN} binary not available")

  for folder in ("data", "templates"):
    shutil.copytree(STAGE / folder, tmp_path / folder)
  kit_tf = (STAGE / "deployment-kit.tf").read_text(encoding="utf-8")
  kit_locals, found, _ = kit_tf.partition(
      'resource "google_storage_bucket_object"')
  assert found, "deployment-kit.tf changed: update how this test splits it"
  (tmp_path / "kit.tf").write_text(kit_locals, encoding="utf-8")
  (tmp_path / "stub.tf").write_text(STUB_TF, encoding="utf-8")
  console = subprocess.run([TERRAFORM_BIN, f"-chdir={tmp_path}", "console"],
                           input="local.rendered\n", text=True,
                           capture_output=True)
  assert console.returncode == 0, console.stderr
  rendered = json.loads(json.loads(console.stdout.strip()))

  for name, content in rendered["kit"].items():
    path = tmp_path / "kits/cx-as-0" / name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding="utf-8")
  bin_dir = tmp_path / "bin"
  bin_dir.mkdir()
  for name, content in (("gcloud", GCLOUD_STUB), ("uvx", UVX_STUB)):
    (bin_dir / name).write_text(content, encoding="utf-8")
    (bin_dir / name).chmod(0o755)

  real_uvx = shutil.which("uvx")
  assert real_uvx, "uvx is needed to run cxas lint: install uv"
  result = subprocess.run(
      ["bash", "-c", rendered["script"]], cwd=tmp_path, env={
          **os.environ,
          "PATH": f"{bin_dir}:{os.environ['PATH']}",
          "REAL_UVX": real_uvx,
      }, text=True, capture_output=True)
  assert result.returncode == 0, result.stdout + result.stderr
  # Make sure that the lint was not skipped.
  commands = (tmp_path / "cxas-commands").read_text(encoding="utf-8").split()
  assert commands == ["lint", "apps", "push"], result.stdout + result.stderr
