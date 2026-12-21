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
"""Unit tests for gecx-agent-studio/1-apps/scripts/kb_ingest.py."""

import importlib.util
from pathlib import Path
import sys
import types
from unittest.mock import MagicMock

import pytest
import yaml

REPO_ROOT = Path(__file__).resolve().parents[2]
SCRIPT_PATH = REPO_ROOT / "gecx-agent-studio/1-apps/scripts/kb_ingest.py"


def _load_kb_ingest(monkeypatch):
  """Loads kb_ingest.py with lightweight stubs for PEP 723 runtime deps."""
  frontmatter_mod = types.ModuleType("frontmatter")

  def _load_frontmatter(path: Path):
    text = Path(path).read_text(encoding="utf-8")
    if text.startswith("---\n"):
      _, header, body = text.split("---", 2)
      meta = yaml.safe_load(header) or {}
      return types.SimpleNamespace(metadata=meta, content=body.strip())
    return types.SimpleNamespace(metadata={}, content=text)

  frontmatter_mod.load = _load_frontmatter

  markdown_mod = types.ModuleType("markdown")
  markdown_mod.markdown = lambda content: f"<p>{content}</p>"

  google_mod = types.ModuleType("google")
  google_auth_mod = types.ModuleType("google.auth")
  google_auth_mod.default = MagicMock(return_value=("adc-creds", "proj"))
  google_mod.auth = google_auth_mod
  google_api_core_mod = types.ModuleType("google.api_core")
  google_api_core_exc = types.ModuleType("google.api_core.exceptions")
  google_api_core_exc.FailedPrecondition = type("FailedPrecondition",
                                                (Exception,), {})
  google_api_core_opts = types.ModuleType("google.api_core.client_options")
  google_api_core_opts.ClientOptions = MagicMock()
  google_cloud_mod = types.ModuleType("google.cloud")
  google_cloud_de = types.ModuleType("google.cloud.discoveryengine_v1")
  google_cloud_de.DocumentServiceClient = MagicMock()
  google_cloud_de.ImportDocumentsRequest = MagicMock()
  google_cloud_de.GcsSource = MagicMock()
  google_cloud_storage = types.ModuleType("google.cloud.storage")
  google_cloud_storage.Client = MagicMock()
  google_oauth2_mod = types.ModuleType("google.oauth2")
  google_oauth2_creds = types.ModuleType("google.oauth2.credentials")
  google_oauth2_creds.Credentials = lambda token: ("oauth-creds", token)

  stubs = {
      "frontmatter": frontmatter_mod,
      "markdown": markdown_mod,
      "google": google_mod,
      "google.auth": google_auth_mod,
      "google.api_core": google_api_core_mod,
      "google.api_core.exceptions": google_api_core_exc,
      "google.api_core.client_options": google_api_core_opts,
      "google.cloud": google_cloud_mod,
      "google.cloud.discoveryengine_v1": google_cloud_de,
      "google.cloud.storage": google_cloud_storage,
      "google.oauth2": google_oauth2_mod,
      "google.oauth2.credentials": google_oauth2_creds,
  }
  for mod_name, mod_obj in stubs.items():
    monkeypatch.setitem(sys.modules, mod_name, mod_obj)

  spec = importlib.util.spec_from_file_location("kb_ingest", SCRIPT_PATH)
  assert spec is not None and spec.loader is not None
  module = importlib.util.module_from_spec(spec)
  spec.loader.exec_module(module)
  return module


def test_build_documents_extracts_frontmatter_and_metadata(
    monkeypatch, tmp_path):
  mod = _load_kb_ingest(monkeypatch)
  doc = tmp_path / "cymbal-rates.md"
  doc.write_text(
      "---\n"
      "title: Cymbal Rates\n"
      "metadata:\n"
      "  brand_code: cymbal\n"
      "---\n"
      "Plan details here.\n",
      encoding="utf-8",
  )

  html_files, manifest = mod.build_documents(tmp_path, "gs://my-bucket/kb")

  assert html_files == {"cymbal-rates.html": "<p>Plan details here.</p>"}
  assert manifest == [{
      "id": "cymbal-rates",
      "structData": {
          "title": "Cymbal Rates",
          "brand_code": "cymbal",
      },
      "content": {
          "mimeType": "text/html",
          "uri": "gs://my-bucket/kb/cymbal-rates.html",
      },
  }]


def test_get_credentials_prefers_cxas_oauth_token(monkeypatch):
  mod = _load_kb_ingest(monkeypatch)
  monkeypatch.setenv("CXAS_OAUTH_TOKEN", "tok-123")
  assert mod.get_credentials() == ("oauth-creds", "tok-123")

  monkeypatch.delenv("CXAS_OAUTH_TOKEN")
  assert mod.get_credentials() == "adc-creds"


def test_main_rejects_invalid_datastore_and_empty_dir(monkeypatch, tmp_path):
  mod = _load_kb_ingest(monkeypatch)

  monkeypatch.setattr(sys, "argv", [
      "kb_ingest.py",
      str(tmp_path),
      "gs://bucket/prefix",
      "not-a-datastore",
  ])
  with pytest.raises(SystemExit, match="Invalid data store name"):
    mod.main()

  monkeypatch.setattr(sys, "argv", [
      "kb_ingest.py",
      str(tmp_path),
      "https://not-gcs",
      "projects/p/locations/eu/collections/default_collection/dataStores/d",
  ])
  with pytest.raises(SystemExit, match="Invalid Cloud Storage folder"):
    mod.main()

  monkeypatch.setattr(sys, "argv", [
      "kb_ingest.py",
      str(tmp_path),
      "gs://bucket/prefix",
      "projects/p/locations/eu/collections/default_collection/dataStores/d",
  ])
  with pytest.raises(SystemExit, match="No Markdown documents found"):
    mod.main()
