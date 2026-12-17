# GenAI Factory — Agent Instructions

`GoogleCloudPlatform/genai-factory` is a collection of **end-to-end, two-stage (`0-prereqs` and `1-apps`) Terraform blueprints** for deploying secure generative AI infrastructure on Google Cloud, built on [Cloud Foundation Fabric](https://github.com/GoogleCloudPlatform/cloud-foundation-fabric) and compatible with Fabric FAST `project-factory` and application templates. Each factory pairs least-privilege infrastructure with sample Python/ADK applications and operational scripts for end-to-end verification.

## Repository Map

Every top-level folder is a factory except `.agents`, `.github`, `adrs`, `tests`, and `tools`.

- `<factory>/` — Two-stage blueprint: `0-prereqs` (infra team: projects, state buckets, SAs, APIs, Shared VPC, IAM; emits `1-apps/providers.tf` and `terraform.auto.tfvars`) and `1-apps` (app team: workload resources impersonating `service-01/iac-rw`, plus optional `apps/` and `terraform output` deploy commands).
- `.agents/skills/` — Shared consumer skills (`genai-factory*`, exported via [`agents-cli-extension.yaml`](./agents-cli-extension.yaml)), the repo-local contributor skill (`genai-factory-contributing`), and maintainer skills (`maintain-*`, repo-local). See [`.agents/skills/README.md`](./.agents/skills/README.md).
- `adrs/` — Architecture Decision Records tracking cross-cutting repository decisions.
- `tests/` — Plan-based `pytest` + `tftest` inventories (`tests/<factory_underscored>/{0_prereqs,1_apps}/tftest.yaml`), regression unit tests (`test_*.py`), tool tests, and skill contract tests (`tests/skills/`).
- `tools/` — `tfdoc.py`, `plan_summary.py`, `check_boilerplate.py`, `check_documentation.py`, `check_links.py`, `fetch_latest_tag.py`, `update_fabric_ref.py`, `update_copyright.py`, and `lockfile/`.
- [`CONTRIBUTING.md`](./CONTRIBUTING.md) — Human contributor handbook (CLA, diagrams, setup, linting, testing, adding a factory).

### Factory Index

Each factory has its own `AGENTS.md` (architecture, key files, inventories, learnings) and `SKILL.md` (deployment guide). Always read `<factory>/AGENTS.md` before modifying a factory:

| Factory | Agent Instructions | Summary |
| :--- | :--- | :--- |
| `agent-runtime` | [`agent-runtime/AGENTS.md`](./agent-runtime/AGENTS.md) | Vertex AI Agent Engine runtime (ADK & A2A agents), PSC-I networking, Firestore session/task store, Model Armor, and IAM v3 UAP integration. |
| `ai-apps-search` | [`ai-apps-search/AGENTS.md`](./ai-apps-search/AGENTS.md) | Vertex AI Search (Discovery Engine) unstructured document search app backed by GCS. |
| `cloud-run-nl2sql-bq` | [`cloud-run-nl2sql-bq/AGENTS.md`](./cloud-run-nl2sql-bq/AGENTS.md) | Cloud Run NL2SQL ADK agent querying BigQuery behind an external or internal Application Load Balancer. |
| `cloud-run-rag-alloydb` | [`cloud-run-rag-alloydb/AGENTS.md`](./cloud-run-rag-alloydb/AGENTS.md) | Cloud Run RAG frontend and ingestion job using AlloyDB (`pgvector` + `scann` index) and BigQuery. |
| `cloud-run-rag-cloudsql` | [`cloud-run-rag-cloudsql/AGENTS.md`](./cloud-run-rag-cloudsql/AGENTS.md) | Cloud Run RAG frontend and ingestion job using Cloud SQL for PostgreSQL (`pgvector`) and BigQuery. |
| `cloud-run-rag-search` | [`cloud-run-rag-search/AGENTS.md`](./cloud-run-rag-search/AGENTS.md) | Cloud Run RAG frontend and ingestion job using Vertex AI Vector Search 2.0 (Collections, auto-embeddings, Hybrid Search / RRF) and GCS. |
| `cloud-run-single` | [`cloud-run-single/AGENTS.md`](./cloud-run-single/AGENTS.md) | Single Cloud Run GenAI application (`chat`, `adk`, `adk-a2a`, `gemma`, `mcp-server`) with Load Balancer, Cloud Armor, and Model Armor. |
| `ge-agent-platform` | [`ge-agent-platform/AGENTS.md`](./ge-agent-platform/AGENTS.md) | Gemini Enterprise & Agent Platform (Discovery Engine Search/Assistant, native & 3rd-party SaaS data connectors, location-level IdP/ACL config, Agent Registry, custom MCP servers, Model Armor, and IAM v3 UAPs). |
| `gecx-agent-studio` | [`gecx-agent-studio/AGENTS.md`](./gecx-agent-studio/AGENTS.md) | Gemini Enterprise for Customer Experience (CX Agent Studio) with GCS data store and private Cloud Run OpenAPI toolset via Service Directory & Internal TCP Proxy LB. |
| `gecx-dialogflow` | [`gecx-dialogflow/AGENTS.md`](./gecx-dialogflow/AGENTS.md) | Dialogflow CX Conversational Agent with FAQ/unstructured data stores and private Cloud Run Function webhook via Service Directory & Internal TCP Proxy LB. |
| `serve-private-models` | [`serve-private-models/AGENTS.md`](./serve-private-models/AGENTS.md) | Vertex AI Model Garden open models (e.g., Gemma 3) privately exposed via Private Service Connect (PSC) to a Cloud Run application with Load Balancer, Cloud Armor, and Model Armor. |

## Skills and Canonical Guides

Repository skills live under `.agents/skills/` and are indexed by [`.agents/skills.json`](./.agents/skills.json). Read the relevant entry skill before starting non-trivial work (even if your harness does not auto-load skills):

| Task | Entry skill | Guides |
| :--- | :--- | :--- |
| Implement a change, fix a bug, add a factory, upgrade Fabric, or open a PR | [`genai-factory-contributing`](./.agents/skills/genai-factory-contributing/SKILL.md) | [`design/architecture.md`](./.agents/skills/genai-factory-contributing/design/architecture.md), [`design/apps-and-security.md`](./.agents/skills/genai-factory-contributing/design/apps-and-security.md), [`workflow/verification.md`](./.agents/skills/genai-factory-contributing/workflow/verification.md), [`workflow/pr-and-upgrades.md`](./.agents/skills/genai-factory-contributing/workflow/pr-and-upgrades.md) |
| Review a PR or local branch diff (maintainers) | [`maintain-pr-review`](./.agents/skills/maintain-pr-review/SKILL.md) | Delegates canonical rules to `genai-factory-contributing` |
| Cut or publish a release | [`maintain-release-process`](./.agents/skills/maintain-release-process/SKILL.md) | Tagging, release notes, Fabric pin check |
| Deploy, configure, or troubleshoot a factory | [`genai-factory`](./.agents/skills/genai-factory/SKILL.md) | Plus `genai-factory-*` sub-skills and `<factory>/SKILL.md` |

## Core Guardrails (Always-On)

- **Fabric-first and uniform pins:** Do not copy or fork Fabric modules locally; contribute upstream and bump all factories uniformly to one tagged release via `uv run tools/update_fabric_ref.py` (never merge mixed tags or raw commit SHAs).
- **Stage and network boundaries:** `1-apps` runs as Stage 0's `service-01/iac-rw`, so APIs and IAM go in `0-prereqs/data/projects/*.yaml`. Keep Shared VPC DNS and `*.rep.googleapis.com` regional PSC endpoints in the **host** project (`0-prereqs/networking.tf`); leave global `*.googleapis.com` on `199.36.153.8/30`.
- **Least privilege and safe templates:** No default SAs, primitive roles, or broad project-level admin roles; scope `roles/iam.serviceAccountUser` via `iam_sa_roles` to the exact target SA. Never put `enable_deletion_protection = false` in `*.tpl` templates.
- **Security and public hygiene:** Fail closed on Model Armor/IAP/auth, keep default prompt logging off, run Dockerfiles as non-root `USER`, sync `uv.lock` on every `pyproject.toml` edit, and use `--impersonate-service-account` + `CLOUDSDK_BILLING_QUOTA_PROJECT` in GCP commands. Keep customer data, scratch scripts, and internal Google bug descriptions out of the repo (bare `b/<id>` pointers only).
- **One concern / one factory per PR:** Split cross-factory fixes into one PR per factory on dedicated branches rebased on latest `master`. Use Conventional Commits titles, and propose a brief plan before editing non-trivial changes.
- **Mechanical gotchas:** Keep `variables.tf` in strict alphabetical order (`[SV]`), 79-char HCL lines, never use random resource suffixes, and never hand-edit `tfdoc` tables. Always run repo commands through `uv run` (never bare `pytest`), and always run `uv run yamlfix` after `uv run tools/plan_summary.py`.
- **Offline tests are not live E2E:** `uv run pytest` runs offline `tftest` plan inventories. Live E2E means deploying `0-prereqs` and `1-apps` following the READMEs, exercising the actual app, **asking before tearing down**, and deleting generated `1-apps/providers.tf` and `terraform.auto.tfvars` afterward (`tests/fixtures.py` already excludes them for `pytest` and `plan_summary.py`, so cleanup is for repo hygiene and direct `terraform` runs).

### Common Commands

```shell
uv sync --all-groups
uv run tools/tfdoc.py <factory>/1-apps
uv run tools/plan_summary.py <factory>/0-prereqs tests/<factory_underscored>/0_prereqs/simple.tfvars > /tmp/simple.yaml && mv /tmp/simple.yaml tests/<factory_underscored>/0_prereqs/simple.yaml
uv run yamlfix tests/<factory_underscored>/0_prereqs/simple.yaml
uv run pytest tests/<factory_underscored>
uv run pre-commit run --all-files
```
