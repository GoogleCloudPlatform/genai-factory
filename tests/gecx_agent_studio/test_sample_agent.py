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
"""Unit tests for sample CX Agent Studio tool and callback Python code."""

import importlib.util
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import MagicMock

import pytest

REPO_ROOT = Path(__file__).resolve().parents[2]
APP_ROOT = REPO_ROOT / "gecx-agent-studio/1-apps/data/apps/cx-as-0"


def _load_module(name: str, path: Path, extra_globals=None):
  spec = importlib.util.spec_from_file_location(name, path)
  assert spec is not None and spec.loader is not None
  module = importlib.util.module_from_spec(spec)
  if extra_globals:
    module.__dict__.update(extra_globals)
  spec.loader.exec_module(module)
  return module


def test_kb_data_store_search_allows_valid_brand_code():
  mod = _load_module(
      "kb_data_store_search",
      APP_ROOT / "tools/kb_data_store_search/python_function/python_code.py",
  )
  mock_response = MagicMock()
  mock_response.json.return_value = {"results": ["plan-a"]}
  mock_ds = MagicMock(return_value=mock_response)
  mod.context = SimpleNamespace(state={"ui__brand_code": "cymbal_eu-1"})
  mod.tools = SimpleNamespace(kb_data_store=mock_ds)

  result = mod.kb_data_store_search("What are the plans?")

  assert result == {"results": ["plan-a"]}
  mock_ds.assert_called_once_with({
      "query": "What are the plans?",
      "filter": 'brand_code: ANY("cymbal_eu-1")',
  })


@pytest.mark.parametrize("bad_code", [
    'cymbal") OR brand_code: ANY("other',
    "CYMBAL",
    "brand with spaces",
    "a" * 65,
])
def test_kb_data_store_search_rejects_filter_injection(bad_code):
  mod = _load_module(
      "kb_data_store_search",
      APP_ROOT / "tools/kb_data_store_search/python_function/python_code.py",
  )
  mock_ds = MagicMock()
  mod.context = SimpleNamespace(state={"ui__brand_code": bad_code})
  mod.tools = SimpleNamespace(kb_data_store=mock_ds)

  result = mod.kb_data_store_search("What are the plans?")

  assert result == {"error": "Invalid brand code."}
  mock_ds.assert_not_called()


def test_before_agent_callback_sets_and_resets_event():
  mod = _load_module(
      "before_agent_callbacks_01",
      APP_ROOT /
      "agents/root_agent/before_agent_callbacks/before_agent_callbacks_01/python_code.py",
      extra_globals={
          "CallbackContext": object,
          "Content": object
      },
  )
  state = {}

  welcome_ctx = SimpleNamespace(
      state=state,
      user_content=SimpleNamespace(parts=[
          SimpleNamespace(text="<event>PROACTIVE_WELCOME_EVENT</event>")
      ]),
  )
  mod.before_agent_callback(welcome_ctx)
  assert state["internal__event_type"] == "PROACTIVE_WELCOME_EVENT"

  followup_ctx = SimpleNamespace(
      state=state,
      user_content=SimpleNamespace(parts=[SimpleNamespace(text="Hello")]),
  )
  mod.before_agent_callback(followup_ctx)
  assert state["internal__event_type"] is None
