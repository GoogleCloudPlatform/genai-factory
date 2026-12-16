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
"""Repository-level contract tests for .agents/skills and extension manifest."""

from __future__ import annotations

import json
import pathlib

import yaml

REPO_ROOT = pathlib.Path(__file__).resolve().parents[2]
SKILLS_ROOT = REPO_ROOT / '.agents' / 'skills'
NON_FACTORY_DIRS = {'.agents', '.github', 'adrs', 'tests', 'tools'}
ALLOWED_PREFIXES = ('genai-factory', 'maintain-')


def _parse_frontmatter(skill_md: pathlib.Path) -> dict:
  raw = skill_md.read_text(encoding='utf-8')
  assert raw.startswith('---\n'), f'{skill_md} must start with YAML frontmatter'
  parts = raw.split('---', 2)
  assert len(parts) == 3, f'{skill_md} has malformed YAML frontmatter'
  data = yaml.safe_load(parts[1])
  assert isinstance(data, dict), f'{skill_md} frontmatter must be a mapping'
  return data


def test_agents_cli_extension_exports_consumer_skills_only() -> None:
  manifest_path = REPO_ROOT / 'agents-cli-extension.yaml'
  doc = yaml.safe_load(manifest_path.read_text(encoding='utf-8'))
  assert doc['schema'] == 'agents-cli-extension/v1alpha1'
  assert doc['name'] == 'genai-factory'
  skills = doc['skills']
  assert skills, 'agents-cli-extension.yaml must declare at least one skill'
  for skill_name, entry in skills.items():
    assert skill_name.startswith('genai-factory') and (
        skill_name != 'genai-factory-contributing'), (
            f'Non-consumer skill {skill_name!r} must not be exported in '
            'agents-cli-extension.yaml')
    rel_path = pathlib.Path(entry['path'])
    assert rel_path.parts[:2] == ('.agents', 'skills') and len(
        rel_path.parts) == 3, (
            f'Manifest path for {skill_name} must live directly under '
            f'.agents/skills/: {rel_path}')
    assert rel_path.name == skill_name
    skill_md = REPO_ROOT / rel_path / 'SKILL.md'
    assert skill_md.is_file(), f'Missing SKILL.md for {skill_name}'
    assert _parse_frontmatter(skill_md).get('name') == skill_name


def test_shared_and_maintenance_skills_layout_and_readme() -> None:
  readme_text = (SKILLS_ROOT / 'README.md').read_text(encoding='utf-8')
  skill_dirs = sorted(p for p in SKILLS_ROOT.iterdir()
                      if p.is_dir() and not p.name.startswith('.'))
  assert skill_dirs, '.agents/skills/ must contain skill directories'
  for sdir in skill_dirs:
    name = sdir.name
    assert any(
        name == p.rstrip('-') or name.startswith(p) for p in ALLOWED_PREFIXES
    ), f'Skill {name!r} must start with one of {ALLOWED_PREFIXES}'
    skill_md = sdir / 'SKILL.md'
    assert skill_md.is_file(), f'Missing {skill_md}'
    fm = _parse_frontmatter(skill_md)
    assert fm.get('name') == name, (
        f'{skill_md} frontmatter name {fm.get("name")!r} != {name!r}')
    desc = fm.get('description')
    assert isinstance(desc, str) and desc.strip(), (
        f'{skill_md} must declare a non-empty description')
    assert f'(./{name}/SKILL.md)' in readme_text, (
        f'.agents/skills/README.md is missing link for {name}')
    # Consumer skills exported via agents-cli must stay self-contained.
    if name.startswith('genai-factory') and (name
                                             != 'genai-factory-contributing'):
      body = skill_md.read_text(encoding='utf-8')
      assert 'maintain-' not in body and (
          'genai-factory-contributing' not in body), (
              f'Consumer skill {name} must not link into repo-local skills')


def test_skills_json_and_factory_directories() -> None:
  cfg = json.loads(
      (REPO_ROOT / '.agents' / 'skills.json').read_text(encoding='utf-8'))
  paths = {e.get('path') for e in cfg.get('entries', [])}
  assert '.agents/skills' in paths
  for child in sorted(REPO_ROOT.iterdir()):
    if not child.is_dir() or child.name.startswith('.') or (
        child.name in NON_FACTORY_DIRS):
      continue
    assert (child / '0-prereqs').is_dir(), f'{child.name} missing 0-prereqs/'
    assert (child / '1-apps').is_dir(), f'{child.name} missing 1-apps/'
    assert (child / 'AGENTS.md').is_file(), f'{child.name} missing AGENTS.md'
    assert (child / 'SKILL.md').is_file(), f'{child.name} missing SKILL.md'
