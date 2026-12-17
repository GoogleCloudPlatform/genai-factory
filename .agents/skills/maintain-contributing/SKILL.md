---
name: maintain-contributing
description: Use when asked to contribute to GoogleCloudPlatform/genai-factory, fix a bug, add a feature or factory, update docs or Terraform plan inventories, run pre-commit or pytest checks, perform live GCP E2E verification, or open a pull request.
---

# GenAI Factory Contributing & PR Gates

## Overview

Guides contributors and AI coding agents through preparing, verifying, and submitting pull requests to [`GoogleCloudPlatform/genai-factory`](https://github.com/GoogleCloudPlatform/genai-factory) in compliance with [`CONTRIBUTING.md`](../../../CONTRIBUTING.md), repository conventions, automated checks, and live GCP end-to-end (E2E) testing.

## When to Use

- Fixing a bug, adding a feature, or scaffolding a new factory in `GoogleCloudPlatform/genai-factory`.
- Regenerating README TFDOC tables or Terraform plan inventories (`tests/`) before opening a PR.
- Running the required pre-commit, unit test, and live GCP E2E verification gates prior to submitting a pull request.

## Quick Reference — Required PR Gates

| Gate | Requirement | Command / Reference |
| :--- | :--- | :--- |
| **1. Repo conventions & skills** | Follow [`CONTRIBUTING.md`](../../../CONTRIBUTING.md), root [`AGENTS.md`](../../../AGENTS.md), target `<factory>/AGENTS.md`, and load matching factory + shared skills | [`genai-factory`](../genai-factory/SKILL.md), [`.agents/skills/README.md`](../README.md) |
| **2. Formatting, lint & docs** | Regenerate `TFDOC` tables (never edit manually) and pass all pre-commit hooks | `uv run tools/tfdoc.py <factory>/<stage>` and `uv run pre-commit run --all-files` |
| **3. Plan inventories & tests** | Regenerate affected `tests/` inventories, format with `yamlfix`, and pass `pytest` | `uv run tools/plan_summary.py ...`, `uv run yamlfix ...`, `uv run pytest -n4 tests` |
| **4. Live GCP E2E & teardown** | Deploy and verify the updated factory in a fresh GCP test project as an end user (`0-prereqs` → `1-apps` → sample app, plus optional `master` vs. branch comparison for bugfixes), tear down both stages, and clean up generated files *(skip for pure doc/skill/tooling PRs)* | [`genai-factory-operations-and-teardown`](../genai-factory-operations-and-teardown/SKILL.md) |
| **5. Fork, CLA & PR hygiene** | Sign Google CLA, branch `feat/<name>` or `bug/<name>` from `master`, push to fork, open concise PR summarizing changes and verification | [`CONTRIBUTING.md`](../../../CONTRIBUTING.md) |

## Implementation Steps

### 1. Sync `master`, Create Branch & Load Context

Ensure the contributor has signed the [Google CLA](https://cla.developers.google.com/about/google-individual) and has local tooling synced:

```shell
git checkout master && git pull
git checkout -b feat/<short-name>   # or bug/<short-name>
uv sync --all-groups
```

Before editing any factory:

- Read [`CONTRIBUTING.md`](../../../CONTRIBUTING.md), root [`AGENTS.md`](../../../AGENTS.md), and `<factory>/AGENTS.md`.
- **REQUIRED SUB-SKILL:** Load the matching `<factory>/SKILL.md` and its required `genai-factory-*` shared sub-skills via [`genai-factory`](../genai-factory/SKILL.md).

### 2. Implement Changes & Update Generated Docs

- Keep variables in `variables.tf` and outputs in `outputs.tf` in **strict alphabetical order**, with explicit types and descriptions ending in a period (`.`).
- Include the Apache 2.0 `Copyright <YYYY> Google LLC` header in any new `.tf`, `.py`, `.sh`, `.yaml`, `.yml`, or `Dockerfile` file.
- When modifying a sample app's `pyproject.toml`, run `uv lock` inside that app directory and commit the updated `uv.lock` (app Dockerfiles run `uv sync --frozen`).
- Regenerate modified stage READMEs with `tfdoc.py` (never edit `<!-- BEGIN TFDOC -->` tables by hand):

```shell
uv run tools/tfdoc.py <factory>/<stage>
```

- When adding a new factory, also update root [`README.md`](../../../README.md), the Factory Index in [`AGENTS.md`](../../../AGENTS.md), `<factory>/AGENTS.md`, `<factory>/SKILL.md`, [`.agents/skills/README.md`](../README.md), [`genai-factory`](../genai-factory/SKILL.md), and `tests/<factory_underscore>/`.

### 3. Regenerate Inventories & Run Automated Gates

For every modified Terraform stage and affected test fixture in `tests/<factory_underscore>/<stage_underscore>/tftest.yaml`:

```shell
# Regenerate inventory YAML and format it for yamllint
uv run tools/plan_summary.py <factory>/<stage> \
  tests/<factory_underscore>/<stage_underscore>/<test>.tfvars \
  > tests/<factory_underscore>/<stage_underscore>/<test>.yaml
uv run yamlfix tests/<factory_underscore>/<stage_underscore>/<test>.yaml

# Run targeted tests first, then the full suite (CI tests both terraform and tofu)
uv run pytest tests/<factory_underscore>
uv run pytest -n4 tests

# Run all pre-commit hooks (fmt, tflint, yamllint, codespell, yapf, boilerplate, docs, links)
uv run pre-commit run --all-files
```

### 4. Run Live GCP E2E Verification & Clean Teardown

Required for PRs changing Terraform modules, Stage 0 project templates, scripts, or sample applications (skip for pure documentation, skill, or CI-tooling PRs):

1. **Confirm target GCP org/folder/billing details with the user before provisioning any test projects** (never silently create billable infrastructure).
2. Deploy and verify the updated factory end-to-end in a fresh test project as an end user would (`0-prereqs` → `1-apps` → sample app/script execution, plus zero-drift `terraform plan`). For bugfixes or regression-sensitive changes, optionally compare against unmodified `master` to reproduce the issue before and verify the fix after.
3. Export `CLOUDSDK_BILLING_QUOTA_PROJECT="<service-project-id>"` before running `gcloud` commands with `--impersonate-service-account`.
4. Tear down cleanly per [`genai-factory-operations-and-teardown`](../genai-factory-operations-and-teardown/SKILL.md): apply `enable_deletion_protection = false`, destroy `1-apps`, destroy `0-prereqs`, and delete all Stage 0 generated files (`1-apps/providers.tf`, `1-apps/terraform.auto.tfvars`, `terraform.tfvars`, `.terraform*`, `terraform.tfstate*`).
5. Re-check `git status` and re-run `uv run pytest` / `uv run pre-commit run --all-files` after teardown to ensure no leftover generated files break plans or linting.

### 5. Draft Commit & Pull Request (Wait for User Approval)

**STOP and get explicit user approval before committing, pushing, or opening a PR.**

- Keep commits atomic; PRs are squash-merged under the PR title (use `feat(<factory>): ...`, `fix(<factory>): ...`, or `docs(...): ...`).
- Push feature branches to a fork (or permitted branch) and open the PR against `GoogleCloudPlatform/genai-factory:master`.
- Keep the PR body concise — summarize what changed and the verification run. Below a suggested structure:

```markdown
## Summary

<1-sentence overview of the change>

- **<Change group> (`<file1>`, `<file2>`):**
  - <Concrete change details>

## Verification

- `uv run pre-commit run --all-files` (all hooks passed)
- `uv run pytest -n4 tests` (<N>/<N> passed)
- Live GCP E2E: <fresh-project deploy/verification results, optional master-vs-branch comparison, and clean teardown>
```

## Common Mistakes

| Mistake | Prevention |
| :--- | :--- |
| Unsorted variables/outputs (`[SV]`/`[SO]`) or missing ending periods (`[.V]`/`[.O]`) | Keep `variables.tf` and `outputs.tf` strictly alphabetical and end every description with `.` |
| Forgetting `uv run yamlfix` after `tools/plan_summary.py` | Always run `uv run yamlfix` on regenerated inventory YAML before `pre-commit` |
| Leaving Stage 0 generated `1-apps/providers.tf` or `terraform.auto.tfvars` on disk after E2E | Remove generated files per [`genai-factory-operations-and-teardown`](../genai-factory-operations-and-teardown/SKILL.md) so `pytest` does not attempt remote GCS backend init |
| Editing `<!-- BEGIN TFDOC -->` tables in READMEs manually | Run `uv run tools/tfdoc.py <factory>/<stage>` instead |
| Missing Apache 2.0 header on new `.tf`/`.py`/`.sh`/`.yaml`/`.yml`/`Dockerfile` files | Add the standard Google LLC Apache 2.0 header so `check_boilerplate.py` passes |
| Updating a sample app's `pyproject.toml` without refreshing `uv.lock` | Run `uv lock` inside the app folder and commit `uv.lock` |
