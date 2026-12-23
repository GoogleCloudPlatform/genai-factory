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
"""Regression tests for rendered deployment-kit environment.json types."""

import json
import os
from pathlib import Path
import shutil
import subprocess

import pytest

REPO_ROOT = Path(__file__).resolve().parents[2]
DEPLOYMENT_KIT_TF = REPO_ROOT / "gecx-agent-studio/1-apps/deployment-kit.tf"
TERRAFORM_BIN = os.environ.get("TERRAFORM", "terraform")


def _render_environment_json(tmp_path: Path, case: dict) -> dict:
  """Evaluates local.kit_files from deployment-kit.tf via terraform console."""
  raw_tf = DEPLOYMENT_KIT_TF.read_text(encoding="utf-8")
  locals_only = raw_tf.split('resource "google_storage_bucket_object"', 1)[0]
  (tmp_path / "deployment-kit.tf").write_text(locals_only, encoding="utf-8")

  stub_tf = f"""
variable "agents_configs" {{
  default = {{
    cx-as-0 = {{
      enable_cloud_logging        = {json.dumps(case["enable_cloud_logging"])}
      enable_conversation_logging = {json.dumps(case["enable_conversation_logging"])}
    }}
  }}
}}

locals {{
  _dg = {{
    llm_metrics_opted_out = {json.dumps(case["llm_metrics_opted_out"])}
  }}
  redaction = {json.dumps(case["redaction"])}
  bigquery_export = {json.dumps(case["bigquery_export"])}
  audio_recording = {json.dumps(case["audio_recording"])}
  retention_window     = {json.dumps(case["retention_window"])}
  toolsets             = {{}}
  app_data_store_tools = {{ cx-as-0 = {{}} }}
}}
"""
  (tmp_path / "stub.tf").write_text(stub_tf, encoding="utf-8")

  result = subprocess.run(
      [TERRAFORM_BIN, f"-chdir={tmp_path}", "console"],
      input='local.kit_files["cx-as-0"]["environment.json"]\n',
      text=True,
      capture_output=True,
      check=True,
  )
  return json.loads(json.loads(result.stdout.strip()))


@pytest.mark.parametrize(
    "case",
    [
        pytest.param(
            {
                "enable_cloud_logging": True,
                "enable_conversation_logging": True,
                "llm_metrics_opted_out": True,
                "retention_window": "7776000s",
                "redaction": {
                    "enabled":
                        True,
                    "deidentify_template":
                        "projects/p/locations/europe/deidentifyTemplates/d",
                    "inspect_template":
                        "projects/p/locations/europe/inspectTemplates/i",
                },
                "bigquery_export": {
                    "enabled": True,
                    "project": "p",
                    "dataset": "cx_analytics",
                },
                "audio_recording": {
                    "gcs_bucket": "gs://audio-bucket",
                    "gcs_path_prefix": "prefix/",
                },
            },
            id="enabled-with-templates-and-dataset",
        ),
        pytest.param(
            {
                "enable_cloud_logging": True,
                "enable_conversation_logging": True,
                "llm_metrics_opted_out": False,
                "retention_window": None,
                "redaction": {
                    "enabled": True,
                    "deidentify_template": None,
                    "inspect_template": None,
                },
                "bigquery_export": {
                    "enabled": True,
                    "project": "p",
                    "dataset": None,
                },
                "audio_recording": {
                    "gcs_bucket": None,
                    "gcs_path_prefix": None,
                },
            },
            id="enabled-without-optionals",
        ),
        pytest.param(
            {
                "enable_cloud_logging": False,
                "enable_conversation_logging": False,
                "llm_metrics_opted_out": False,
                "retention_window": None,
                "redaction": {
                    "enabled":
                        False,
                    "deidentify_template":
                        "projects/p/locations/europe/deidentifyTemplates/d",
                    "inspect_template":
                        "projects/p/locations/europe/inspectTemplates/i",
                },
                "bigquery_export": {
                    "enabled": False,
                    "project": None,
                    "dataset": None,
                },
                "audio_recording": {
                    "gcs_bucket": None,
                    "gcs_path_prefix": None,
                },
            },
            id="disabled-all",
        ),
        pytest.param(
            {
                "enable_cloud_logging": False,
                "enable_conversation_logging": False,
                "llm_metrics_opted_out": True,
                "retention_window": "86400s",
                "redaction": {
                    "enabled": False,
                    "deidentify_template": None,
                    "inspect_template": None,
                },
                "bigquery_export": {
                    "enabled": False,
                    "project": None,
                    "dataset": None,
                },
                "audio_recording": {
                    "gcs_bucket": "gs://audio-bucket",
                    "gcs_path_prefix": None,
                },
            },
            id="disabled-with-retention-and-opt-out",
        ),
    ],
)
def test_environment_json_preserves_json_booleans(tmp_path: Path, case: dict):
  if shutil.which(TERRAFORM_BIN) is None:
    pytest.skip(f"{TERRAFORM_BIN} binary not available")

  rendered = _render_environment_json(tmp_path, case)
  logging_settings = rendered["app"]["loggingSettings"]

  redaction = logging_settings["redactionConfig"]
  assert redaction["enableRedaction"] is case["redaction"]["enabled"]
  assert type(redaction["enableRedaction"]) is bool
  if case["redaction"]["enabled"]:
    if case["redaction"]["deidentify_template"] is not None:
      assert (redaction["deidentifyTemplate"] == case["redaction"]
              ["deidentify_template"])
    else:
      assert "deidentifyTemplate" not in redaction
    if case["redaction"]["inspect_template"] is not None:
      assert (
          redaction["inspectTemplate"] == case["redaction"]["inspect_template"])
    else:
      assert "inspectTemplate" not in redaction
  else:
    assert redaction == {"enableRedaction": False}

  bq_export = logging_settings["bigqueryExportSettings"]
  assert bq_export["enabled"] is case["bigquery_export"]["enabled"]
  assert type(bq_export["enabled"]) is bool
  if case["bigquery_export"]["enabled"]:
    assert bq_export["project"] == case["bigquery_export"]["project"]
    if case["bigquery_export"]["dataset"] is not None:
      assert bq_export["dataset"] == case["bigquery_export"]["dataset"]
    else:
      assert "dataset" not in bq_export
  else:
    assert bq_export == {"enabled": False}

  cloud_logging = logging_settings["cloudLoggingSettings"]
  assert cloud_logging["enableCloudLogging"] is case["enable_cloud_logging"]
  assert type(cloud_logging["enableCloudLogging"]) is bool

  conv_logging = logging_settings["conversationLoggingSettings"]
  assert (conv_logging["disableConversationLogging"]
          is (not case["enable_conversation_logging"]))
  assert type(conv_logging["disableConversationLogging"]) is bool

  if case["llm_metrics_opted_out"]:
    metrics = logging_settings["metricAnalysisSettings"]
    assert metrics["llmMetricsOptedOut"] is True
    assert type(metrics["llmMetricsOptedOut"]) is bool
  else:
    assert "metricAnalysisSettings" not in logging_settings
