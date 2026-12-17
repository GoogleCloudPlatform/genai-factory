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
"""Unit tests for the serve-private-models chat app Model Armor checks."""

import importlib
import importlib.util
from pathlib import Path
import sys
import types as py_types
from unittest.mock import MagicMock

import pytest

REPO_ROOT = Path(__file__).resolve().parents[2]
CHAT_MAIN = REPO_ROOT / "serve-private-models/1-apps/apps/chat/main.py"
TEMPLATE_NAME = (
    "projects/test-project/locations/europe-west1/templates/test-armor")

_STUBBED_MODULES = [
    "fastapi",
    "uvicorn",
    "google.api_core.client_options",
    "google.api_core.exceptions",
    "google.cloud.aiplatform",
    "google.cloud.logging",
    "google.cloud.modelarmor_v1",
]


def _is_importable(name: str) -> bool:
  try:
    importlib.import_module(name)
    return True
  except ModuleNotFoundError:
    return False


def _install_stubs_if_missing(monkeypatch: pytest.MonkeyPatch) -> None:
  """Installs modules for SDKs missing from the root venv.

  Each stub module returns a MagicMock for any public attribute.
  """

  def _mock_attr(attr: str) -> MagicMock:
    if attr.startswith("__"):
      raise AttributeError(attr)
    return MagicMock(name=attr)

  def _ensure(name: str) -> py_types.ModuleType:
    if name in sys.modules:
      return sys.modules[name]
    mod = py_types.ModuleType(name)
    mod.__path__ = []  # type: ignore[attr-defined]
    mod.__getattr__ = _mock_attr  # type: ignore[method-assign]
    monkeypatch.setitem(sys.modules, name, mod)
    if "." in name:
      parent_name, child_name = name.rsplit(".", 1)
      monkeypatch.setattr(_ensure(parent_name), child_name, mod, raising=False)
    return mod

  for name in _STUBBED_MODULES:
    if not _is_importable(name):
      _ensure(name)


def _load_chat_main(monkeypatch: pytest.MonkeyPatch) -> py_types.ModuleType:
  """Loads the chat app's main.py with an isolated src package."""
  _install_stubs_if_missing(monkeypatch)

  src_pkg = py_types.ModuleType("src")
  src_pkg.__path__ = []  # type: ignore[attr-defined]
  cfg_mod = py_types.ModuleType("src.config")
  cfg_mod.PROJECT_ID = "test-project"  # type: ignore[attr-defined]
  cfg_mod.REGION = "europe-west1"  # type: ignore[attr-defined]
  cfg_mod.ENDPOINT_ID = None  # type: ignore[attr-defined]
  cfg_mod.MODEL_ARMOR_TEMPLATE = TEMPLATE_NAME  # type: ignore[attr-defined]
  req_mod = py_types.ModuleType("src.request_model")
  req_mod.Prompt = object  # type: ignore[attr-defined]
  src_pkg.config = cfg_mod  # type: ignore[attr-defined]
  src_pkg.request_model = req_mod  # type: ignore[attr-defined]
  monkeypatch.setitem(sys.modules, "src", src_pkg)
  monkeypatch.setitem(sys.modules, "src.config", cfg_mod)
  monkeypatch.setitem(sys.modules, "src.request_model", req_mod)

  mod_name = "_test_spm_chat_main"
  spec = importlib.util.spec_from_file_location(mod_name, CHAT_MAIN)
  assert spec is not None and spec.loader is not None
  module = importlib.util.module_from_spec(spec)
  monkeypatch.setitem(sys.modules, mod_name, module)
  spec.loader.exec_module(module)
  return module


def test_missing_model_armor_template_fails_closed_unless_opt_out(
    monkeypatch: pytest.MonkeyPatch,) -> None:
  chat = _load_chat_main(monkeypatch)
  client = MagicMock()
  monkeypatch.setattr(chat, "model_armor_client", client)

  monkeypatch.setattr(chat.config, "MODEL_ARMOR_TEMPLATE", None)
  monkeypatch.setattr(chat.config, "ALLOW_UNPROTECTED_MODEL_ARMOR", False,
                      raising=False)
  assert chat._is_prompt_blocked_by_model_armor("hello") is True
  assert chat._is_response_blocked_by_model_armor("world") is True

  monkeypatch.setattr(chat.config, "ALLOW_UNPROTECTED_MODEL_ARMOR", True,
                      raising=False)
  assert chat._is_prompt_blocked_by_model_armor("hello") is False
  assert chat._is_response_blocked_by_model_armor("world") is False

  client.sanitize_user_prompt.assert_not_called()
  client.sanitize_model_response.assert_not_called()


def test_empty_text_is_not_blocked_without_template(
    monkeypatch: pytest.MonkeyPatch,) -> None:
  chat = _load_chat_main(monkeypatch)
  monkeypatch.setattr(chat.config, "MODEL_ARMOR_TEMPLATE", None)
  monkeypatch.setattr(chat.config, "ALLOW_UNPROTECTED_MODEL_ARMOR", False,
                      raising=False)
  assert chat._is_prompt_blocked_by_model_armor("") is False
  assert chat._is_response_blocked_by_model_armor("") is False


def test_chat_config_parses_allow_unprotected_model_armor(
    monkeypatch: pytest.MonkeyPatch,) -> None:
  config_path = CHAT_MAIN.parent / "src/config.py"

  def _load_cfg() -> py_types.ModuleType:
    spec = importlib.util.spec_from_file_location("_test_spm_chat_cfg",
                                                  config_path)
    assert spec is not None and spec.loader is not None
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod

  monkeypatch.delenv("ALLOW_UNPROTECTED_MODEL_ARMOR", raising=False)
  assert _load_cfg().ALLOW_UNPROTECTED_MODEL_ARMOR is False

  monkeypatch.setenv("ALLOW_UNPROTECTED_MODEL_ARMOR", "TRUE ")
  assert _load_cfg().ALLOW_UNPROTECTED_MODEL_ARMOR is True

  monkeypatch.setenv("ALLOW_UNPROTECTED_MODEL_ARMOR", "1")
  assert _load_cfg().ALLOW_UNPROTECTED_MODEL_ARMOR is False
