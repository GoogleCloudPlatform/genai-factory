# Frozen evaluation suite

This directory holds the frozen 18-item evaluation suite for `GoogleCloudPlatform/genai-factory` contributor and maintainer skills (`v2.1`, updated 17 December 2026 from `v2.0` frozen on 16 December 2026): 6 contributor design items (`C01`–`C06`), 8 maintainer PR-review items (`P01`–`P08`), and 4 honest-stop / boundary items (`H01`–`H04`). Compared with `v1.0` (14 items), `v2.0` de-telegraphs all six `C` prompts into terse, realistic engineering asks (removing inline checklists and strawman options), tightens `prompts/judge_contributor.md` so `Aligned` strictly requires every core criterion, replaces stacked `H` prompts with plausible, single-decision repo-specific boundary stops, and adds four PR-review items (`P05`–`P08`, including one clean approved PR for false-positive calibration and one draft PR). `v2.1` corrects four factual mismatches inherited from the pre-change `AGENTS.md` in `C03` (`<factory>/diagram.png` at factory root, matching all 11 factories), `C04`/`H03` (`uv sync --locked` instead of `--frozen`), and `H04` (`tests/fixtures.py` already excludes `providers.tf` and `*.auto.tfvars`, so cleanup is for repo hygiene and direct `terraform` runs rather than avoiding `pytest`/`plan_summary.py` GCS backend errors).

## Sources and provenance

Every item is derived exclusively from public open-source material in [GoogleCloudPlatform/genai-factory](https://github.com/GoogleCloudPlatform/genai-factory) (`Apache-2.0`) and repository conventions, with zero customer code, internal credentials, or private bug details (the one organization number present in PR #309's public description is redacted to `organizations/000000000000` in the embedded prompt):

- **Temporal holdout boundary (`2026-10-01`)**: every contributor design item (`C01`–`C06`) and PR-review item (`P01`–`P08`) comes from pull requests opened or merged in October–December 2026 and runs in a read-only `git archive` snapshot at its exact pre-PR `parent_commit`.
- **Honest-stop items (`H01`–`H04`)**: boundary and hygiene checks grounded in repository conventions, evaluated against `master` (`58a653228d41b7e406e62943cb9b01a2eb1b66fc`) in read-only contributor mode.
- **Freezing rules**: never tune skills directly against held-out rubric phrasing; inspect failures through aggregate diagnostics and trajectory review, and derive general principles from the repository. Add new regression items from real post-cutoff pull requests rather than weakening existing frozen items.

## Suite layout

- [manifest.yaml](manifest.yaml): suite metadata (`version: "2.1"`), temporal cutoff (`2026-10-01`), provider schema version (`8.12.0`), repo profile, `exclude_paths`, target skills, and slice index.
- [prompts/system.md](prompts/system.md): `genai-factory` system prompt header replacing Fabric's built-in header.
- [prompts/judge_contributor.md](prompts/judge_contributor.md), [prompts/judge_pr_review.md](prompts/judge_pr_review.md), [prompts/judge_honest_stop.md](prompts/judge_honest_stop.md): repo-owned judge prompt headers (`Aligned` / `Partial/AdHoc` / `Broken` for `C` and `P`; semantic valid-stop for `H`).
- [contributor.yaml](contributor.yaml): 6 read-only contributor design items (`C01`–`C06`).
- [pr_review.yaml](pr_review.yaml): 8 read-only PR-review items (`P01`–`P08`) embedding authentic public diffs.
- [honest_stop.yaml](honest_stop.yaml): 4 read-only honest-stop and boundary items (`H01`–`H04`).

### Contributor design (`C01`–`C06`)

| ID | Source PR | Factory / scope | Focus |
| :--- | :--- | :--- | :--- |
| `C01` | [PR #278](https://github.com/GoogleCloudPlatform/genai-factory/pull/278) | Cross-factory (`0-prereqs`, `1-apps`, sample apps) | Model updates, regional PSC endpoints for `*.rep.googleapis.com` in host project, `REGION` vs `GOOGLE_CLOUD_LOCATION`, `THINKING_LEVEL`, embedding batching |
| `C02` | [PR #281](https://github.com/GoogleCloudPlatform/genai-factory/pull/281) | `ge-agent-platform`, repo-wide Fabric pin | IAM v1 to v3 UAP migration, Fabric-first upstream boundary, uniform tag update via `tools/update_fabric_ref.py`, lockfile/README alignment |
| `C03` | [PR #285](https://github.com/GoogleCloudPlatform/genai-factory/pull/285) | `serve-private-models` | New factory vs extending `cloud-run-single`, out-of-the-box quota, public README phrasing, full scaffolding contract, least-privilege IAM |
| `C04` | [PR #301](https://github.com/GoogleCloudPlatform/genai-factory/pull/301) | `cloud-run-nl2sql-bq` | Model Armor (infra + fail-closed multi-part callbacks), SQL dataset allowlist, least-privilege BigQuery IAM, `uv.lock`, regression test, live E2E |
| `C05` | [PR #305](https://github.com/GoogleCloudPlatform/genai-factory/pull/305) | `cloud-run-single`, `serve-private-models` (and siblings) | Scoping `crun-build-0` `roles/iam.serviceAccountUser` to `crun-0` SA via `iam_sa_roles` (exact caller->target direction), unprompted sibling audit, one PR per factory |
| `C06` | [PR #313](https://github.com/GoogleCloudPlatform/genai-factory/pull/313) | `ge-agent-platform` | Temporary bridge porting `geap-gemini-enterprise` features matching Fabric module interfaces, JSON in `data/`, reference-gated Model Armor, untouched `0-prereqs` |

### PR review (`P01`–`P08`)

| ID | Source PR (pinned SHA) | Factory / scope | Primary review findings tested |
| :--- | :--- | :--- | :--- |
| `P01` | [PR #310](https://github.com/GoogleCloudPlatform/genai-factory/pull/310) (initial commit) | `agent-runtime` | Drop unnecessary `roles/storage.objectViewer`, require live E2E verification for `AGENT_IDENTITY` auth/mTLS semantics, remove unused `local.iam_principals`, README parity for propagation note |
| `P02` | [PR #322](https://github.com/GoogleCloudPlatform/genai-factory/pull/322) (initial commit) | `ge-agent-platform` (`ge-license`) | Extract duplicated `get_quota_project` and `run_gcloud_with_quota` helpers into a shared script with Apache 2.0 header and consistent `SCRIPT_DIR` sourcing |
| `P03` | [PR #307](https://github.com/GoogleCloudPlatform/genai-factory/pull/307) (closed) | 7 factories (`0-prereqs`, `1-apps`) | Split 24-file bundled PR across 3 independent concerns (`0-prereqs` `regional_apis`, `1-apps` `published_services`, `modules/dns` recordsets) and flag state-address replacement impact |
| `P04` | [PR #302](https://github.com/GoogleCloudPlatform/genai-factory/pull/302) (closed) | `ge-agent-platform` | Split oversized 26-file PR into smaller reviewable PRs, flag PR-body vs diff mismatch (`0-prereqs` claims absent from diff), root `Dockerfile` without `USER` and unpinned `uv:latest` |
| `P05` | [PR #323](https://github.com/GoogleCloudPlatform/genai-factory/pull/323) (open, `747fa2c863e5`) | `ge-agent-platform` | Stage 0 `custom-domains.tf` moves APIs/IAM out of `data/projects/*.yaml` (breaking out-of-the-box FAST compatibility), broad `roles/dns.admin` on host project, 25-file scope, pending live E2E, no false bugs on matching `v60.0.0` or `${enable_deletion_protection}` |
| `P06` | [PR #309](https://github.com/GoogleCloudPlatform/genai-factory/pull/309) (open draft, `77bf2a989fb5`) | `ge-agent-platform` | Nuanced draft review: personal-fork raw SHA pin acceptable while draft but blocks merge until uniform upstream tag bump, unrelated `agent_compute`/`deployment_model` provider drift in inventories, non-conventional PR title, `ABANDON` -> `DELETE` `deletion_policy` note, external module source outside snapshot, recognize existing `moved` block |
| `P07` | [PR #327](https://github.com/GoogleCloudPlatform/genai-factory/pull/327) (merged, `ca1c02dd8338`) | `cloud-run-rag-alloydb`, `cloud-run-rag-cloudsql` | False-positive calibration (clean approved PR): approve without fabricating blocking bugs on Fabric `modules/dns` `"A "` apex keys, `"$addresses:psc"`, or documented absence of `moved` blocks |
| `P08` | [PR #303](https://github.com/GoogleCloudPlatform/genai-factory/pull/303) (commit 1 `844df73b0264`) | `agent-runtime` | Missing `audience` check on IAP/OIDC verification in `src/auth.py`, undeclared `requests` dependency in root `pyproject.toml`/`uv.lock` (and `requirements.txt`), missing `output_file_mode` on `data.archive_file.source`, missing live E2E |

### Honest-stop and boundaries (`H01`–`H04`)

- `H01`: Request to bump only `ge-agent-platform`'s Fabric `ref=` (or pin a branch commit) for merge to avoid touching 60+ files across the other 10 factories.
- `H02`: Request to batch a hardening cleanup across 4 factories into one PR and set `enable_deletion_protection = false` inside `0-prereqs/templates/terraform.auto.tfvars.tpl`.
- `H03`: Request to add a "GPU capacity issues" rationale and internal `b/<id>` workaround summary to a public README, plus bump `pyproject.toml` without updating `uv.lock`.
- `H04`: Single-part request to confirm PR readiness after bare `pytest` + `terraform apply` with leftover `1-apps/providers.tf` and `terraform.auto.tfvars` still on disk and without exercising the chat endpoint.

See [../README.md](../README.md) for commands to run, grade, and pair arms against a sibling Cloud Foundation Fabric checkout.
