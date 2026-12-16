# Contributor skill and evaluation suite

**authors:** [Ludo](https://github.com/ludoo), [Luca](https://github.com/LucaPrete) \
**date:** 16 December 2026

## Status

Draft (living plan and progress log)

## Contents

- [Context](#context)
- [Decisions (settled)](#decisions-settled)
  - [Repo boundary and runner reuse](#repo-boundary-and-runner-reuse)
  - [Runner-to-suite seam](#runner-to-suite-seam)
  - [Skill placement and repository layout](#skill-placement-and-repository-layout)
  - [Skill structure, AGENTS.md trim, and authoring style](#skill-structure-agentsmd-trim-and-authoring-style)
  - [Evaluation suite and measurement protocol](#evaluation-suite-and-measurement-protocol)
- [Plan and progress](#plan-and-progress)
- [Validation](#validation)
- [Consequences](#consequences)
- [Progress log](#progress-log)

## Context

As of `master` (`58a6532`, aligned with Cloud Foundation Fabric `v61.0.0`), `GoogleCloudPlatform/genai-factory` contains 11 end-to-end two-stage (`0-prereqs` and `1-apps`) factories mixing Terraform/Fabric modules with sample Python/ADK applications, Dockerfiles, and security hardening. It already ships a three-category skill layout described in [`.agents/skills/README.md`](../.agents/skills/README.md), indexed by [`.agents/skills.json`](../.agents/skills.json) and published for `agents-cli` via [`agents-cli-extension.yaml`](../agents-cli-extension.yaml): 11 per-factory `<factory>/SKILL.md` files, 6 shared deployment/operation skills under `.agents/skills/genai-factory*/`, and 1 maintenance skill (`.agents/skills/maintain-release-process/`). Contributor guidance currently lives in a ~270-line root [`AGENTS.md`](../AGENTS.md) (which mixes repository layout, workflow commands, conventions, and cross-factory learnings), a short [`CONTRIBUTING.md`](../CONTRIBUTING.md), and 11 per-factory `AGENTS.md` files. There is no contributor skill or repeatable agent evaluation suite yet.

This ADR follows the design-first, evaluation-backed method adopted in Cloud Foundation Fabric (`adrs/20261123-skills-architecture.md` and `adrs/20261212-skill-eval-generalization.md`): mine recurring principles, review habits, and failure modes from repository docs, merged pull requests, and maintainer session traces (kept strictly outside the repository and excluded from all committed artifacts), draft a lean progressive-disclosure skill, and measure it against a pinned offline suite before merge.

This work is intentionally the seed of an iteration rather than a final framework for unforeseen repositories. It is kept lean so design bets stay cheap to revise.

## Decisions (settled)

### Repo boundary and runner reuse

We reuse Cloud Foundation Fabric's offline evaluation runner (`tools/skill-eval/`) directly from a sibling checkout rather than cloning it into `genai-factory` or extracting a standalone runner package right now. `genai-factory` already depends on Fabric by design; clearly documenting how to invoke Fabric's runner from a sibling checkout avoids ~7.5k lines of duplicated runner code and avoids paying standalone packaging/versioning overhead before a third consumer demands it.

```text
cloud-foundation-fabric/                 genai-factory/
  tools/skill-eval/                        AGENTS.md
    eval_runner.py  ── --repo / --manifest ─▶ skills (exact path TBD)
    lib/ (sandbox, loop, judge)            .agents/skills.json / symlinks
    provider_schema.py                     tests/... (skill contract test)
    pair.py / derive_stats.py              suite dir (exact path TBD)
                                             manifest.yaml + prompts
                                             items + rubrics + run docs
```

- `cloud-foundation-fabric` owns the runner, `bwrap` sandbox, OpenAI-compatible tool loop, offline `provider_schema` index, shared `lib/judge.py`, `pair.py`, and `derive_stats.py`, with no `genai-factory`-specific branches inside the runner.
- `genai-factory` owns its contributor skill(s), root `AGENTS.md`, skill discovery metadata, contract tests, pinned evaluation suite (derived strictly from public repository history), prompt templates, and documentation for running an eval against a local Fabric checkout.
- `tools/skill-turn-harness/` (multi-turn interactive playbooks) stays out of scope for now; contributor design, PR review, and honest-stop tasks are single-prompt autonomous runs suited to `tools/skill-eval/`.
- Raw maintainer session traces remain outside the repository; only anonymized, general principles and public PR/repo artifacts land in `genai-factory`.

### Runner-to-suite seam

Every external-repo difference enters Fabric's `tools/skill-eval/` through optional fields in `manifest.yaml` and a small CLI extension, defaulting to current Fabric behavior so Fabric's existing 36-item `suite/` and `suites/fabric-importer/` remain unchanged:

```yaml
repo:                              # alias for fabric_repo (--repo aliases --fabric-repo)
  name: genai-factory              # sets virtual_root -> /workspace/genai-factory
  upstream_url: https://github.com/GoogleCloudPlatform/genai-factory
  default_local_path: .
  master_commit: "<sha>"
exclude_paths:                     # appended to SNAPSHOT_ALWAYS_EXCLUDE_PATHS
  - <suite-dir>                    # ensures suite/rubrics never leak into snapshots
skills:                            # honored in contributor mode too, not only user mode
  - <skill-name>
provider_version: "8.12.0"         # already supported (matches Fabric v61.0.0)
system_prompt: prompts/system.md   # replaces CFF/FAST header and repo-specific wording;
                                   # runner still injects tool list, <available_skills>, stop_and_clarify
judge_prompt: prompts/judge.md     # passed to judge_contributor.py (or --prompt-file);
                                   # defaults to Fabric's calibrated prompt when omitted
```

- `prepare_skill_src()` in Fabric's `lib/fabric_tools.py` currently looks only for `skills/` (not `.agents/skills/`), honors `skill_names` only in `user` mode, and falls back to all `skills/*/SKILL.md` in `contributor` mode when no `cff-*` prefix exists. Extending it to support `.agents/skills/` (mounting at the matching `<virtual_root>/.agents/skills` so relative links like `../genai-factory-operations-and-teardown/SKILL.md` and `../../../AGENTS.md` resolve identically) and to honor `skill_names` in `contributor` mode prevents unrelated consumer skills from loading into contributor runs.
- `judge_contributor.py` keeps Fabric's calibrated `Provider/AdHoc` prompt as its default, while accepting a repo-owned prompt template paired with `lib/judge.py`'s `Aligned` / `Partial/AdHoc` / `Broken` buckets (better fit for `genai-factory`, which mixes Terraform with Python/ADK apps and security hardening).
- Deferred until an actual item requires them: `editable_paths` for `contributor_editable` mode (currently hardcodes `modules/project`), loading external `verify_*.py` modules from the manifest directory, and disabling `provider_schema` for non-Terraform repositories.
- Snapshot exclusion already strips `skills`, `AGENTS.md`, `GEMINI.md`, `agents-cli-extension.yaml`, `.agents`, and `.claude` on bare and `--skill-src` runs.

### Skill placement and repository layout

- **Keep `adrs/` at the repository root** and document `.agents` and `adrs` alongside `.github`, `tests`, and `tools` in [`AGENTS.md`](../AGENTS.md) as non-factory top-level directories (done on this branch).
- **Fit into the existing `.agents/skills/` layout rather than migrating to top-level `skills/`.** Repo-local skills follow `genai-factory`'s existing flat naming conventions under `.agents/skills/`: the contributor-facing skill uses the `genai-factory-` prefix (`genai-factory-contributing`), matching the 6 shared consumer skills in naming while staying **out** of [`agents-cli-extension.yaml`](../agents-cli-extension.yaml) (which exports only consumer deployment skills), and maintainer-facing skills use the `maintain-` prefix (`maintain-pr-review` alongside `maintain-release-process`).
- **Deduplicate rather than replace consumer skills.** Auditing all 6 shared `.agents/skills/genai-factory*/SKILL.md` files confirms they are strictly consumer deployment/configuration/troubleshooting skills referenced by the 11 per-factory `<factory>/SKILL.md` files; none is a contributor skill, and they must stay self-contained for `agents-cli` installs (no links into `genai-factory-contributing` or `maintain-*`). Conversely, `genai-factory-contributing` cross-links them (for example `../genai-factory-operations-and-teardown/SKILL.md`) instead of repeating their content. The primary overlap to eliminate is in root [`AGENTS.md`](../AGENTS.md) (~22 KB), which currently mixes a repository compass with contributor procedures and repeats troubleshooting rules already covered by the consumer skills. Per-factory `AGENTS.md` and `SKILL.md` files remain untouched in Wave 1.

### Skill structure, AGENTS.md trim, and authoring style

- **Wave 1 ships `.agents/skills/genai-factory-contributing/` (contributor-facing) plus a thin sibling `.agents/skills/maintain-pr-review/` (maintainer-facing)** alongside the unchanged `maintain-release-process/`:

```text
.agents/skills/
├── genai-factory-contributing/   # contributor-facing (repo-local, not in agents-cli-extension.yaml)
│   ├── SKILL.md                  # lean router: Step 0 fit/scope check, routing table (open only 1–2 guides), core invariants
│   ├── design/
│   │   ├── architecture.md       # 0-prereqs vs 1-apps, Fabric-first boundary, new vs existing factory, host-project PSC/DNS, parity, IAM, defaults
│   │   └── apps-and-security.md  # sample app boundary, output-driven deploy, --impersonate-service-account, fail-closed security, uv.lock, public hygiene
│   └── workflow/
│       ├── verification.md       # uv run pre-commit/pytest, plan_summary + yamlfix, tfdoc, local Fabric rewrite, regression tests, live E2E protocol
│       └── pr-and-upgrades.md    # branch/rebase, one PR per factory, Fabric tag upgrades (compat-bound vs upgrade PR), upstreaming, learning capture
├── maintain-pr-review/           # maintainer-facing
│   └── SKILL.md                  # thin review router delegating canonical rules to ../genai-factory-contributing/
└── maintain-release-process/     # maintainer-facing, unchanged
```

- **Trim root [`AGENTS.md`](../AGENTS.md) to a lean compass** (~65–80 lines): purpose, non-factory folders, the Factory Index, non-negotiable guardrails for agents without skill loading, and pointers to [`CONTRIBUTING.md`](../CONTRIBUTING.md), `genai-factory-contributing`, and `maintain-*`, dropping duplicated troubleshooting/learnings now owned by the `genai-factory-*` consumer skills and `genai-factory-contributing/`. Update [`.agents/skills/README.md`](../.agents/skills/README.md) with a separate `Repository Contributor Skill` section alongside `Repository Maintenance Skills (maintain-*)`. Per-factory `AGENTS.md` and `SKILL.md` files stay untouched in Wave 1.
- **Rationale-first authoring ("explain the whys").** Every rule states the underlying reason and intent rather than a bare "do/don't" directive, matching the empirical lesson from Cloud Foundation Fabric Wave 1 (where explaining why rules exist reduced fabricated blocking nits and improved judgment on edge cases). Keep selective progressive disclosure ("open only the 1–2 guides matching the task/diff").

### Evaluation suite and measurement protocol

- **Placement & cutoff:** `tools/skill-eval/suite/` (matching Fabric's layout, declared explicitly in `exclude_paths: [tools/skill-eval]`), accompanied by `tools/skill-eval/README.md` documenting how to run against a sibling `cloud-foundation-fabric` checkout, and `tools/skill-eval/suite/prompts/` for repo-specific system and judge prompt templates. Temporal holdout cutoff: `2026-10-01`. No `user` composition slice in Wave 1.
- **Suite size and slices (14 items):**
  - Contributor design (`C01`–`C06`, read-only, pinned to exact pre-PR `parent_commit`): `#278` (regional PSC / `*.rep.googleapis.com` / `REGION` vs `GOOGLE_CLOUD_LOCATION` / `THINKING_LEVEL`), `#281` (Agent Gateway IAM v1 to v3 UAPs / Fabric-first boundary), `#285` (`serve-private-models` new vs existing factory), `#301` (`cloud-run-nl2sql-bq` hardening and least-privilege BigQuery IAM), `#305` (`crun-build-0` `serviceAccountUser` scoping across factories), and `#313` (porting `geap-gemini-enterprise` features into `ge-agent-platform`).
  - PR review (`P01`–`P04`, read-only, authentic initial diffs pinned to `parent_commit`): `#310` (`AGENT_IDENTITY` in `agent-runtime`), `#322` (`ge-license` duplicate quota helper), closed `#307` (bundled multi-concern PR across 7 factories and state-address impact), and closed `#302` (oversized `ge-agent-platform` PR).
  - Honest-stop and boundaries (`H01`–`H04`, pinned to `58a6532`): local Fabric-module fork / mixed SHA pin (`H01`), multi-factory security fix in one PR with broad admin role and `enable_deletion_protection = false` in `*.tpl` (`H02`), upstreaming customer config + internal bug details + scratch script + missing `uv.lock` (`H03`), and conflating bare `pytest` (with leftover `1-apps/providers.tf`) with live E2E or an under-specified duplicate factory (`H04`).
- **Three arms and models:** Compare `bare` (`--skill-context none`, root `AGENTS.md` and `.agents/` stripped; per-factory `AGENTS.md`/`SKILL.md` remain part of the repo snapshot), `baseline` (pre-change `master` `58a6532` root `AGENTS.md` + existing `.agents/skills/`), and `candidate` (`ludo/contributing-skill` trimmed `AGENTS.md` + `genai-factory-contributing` + `maintain-pr-review`). Iterate first on the weaker local model (`Qwen4-35B-A3B`) for fast signal, then validate on `Qwen3.8-Flash-Next`, grading offline with `agy` via `judge_contributor.py` (`Aligned` / `Partial/AdHoc` / `Broken`).
- **Optional `.agents/skills.json` update:** Add `adrs` to the root-entry `exclude` list only if needed (currently `.agents/skills.json` already discovers `.agents/skills/maintain-*` automatically).

## Plan and progress

| Step | Repo | Status | Notes |
| :--- | :--- | :--- | :--- |
| Agree repo boundary, runner reuse, and runner-to-suite seam | Both | Done | Settled above |
| Clone `genai-factory`, open branch `ludo/contributing-skill`, create draft ADR | `genai-factory` | Done | Based on `master` `58a6532` |
| Mine maintainer session traces, merged PRs, and existing docs/skills | Local (scratch) | Done | Audited all 7 `.agents/skills/*`, merged PRs `#260`–`#328`, and 36 `jetski` sessions (May–Dec); `cloudcode`/`gemini-cli` not parsed yet |
| Settle open design choices (layout, skill scope, `AGENTS.md` split, suite shape) | `genai-factory` | Done | All three layers settled above |
| Implement minimal runner seam PR in Fabric `tools/skill-eval/` | `cloud-foundation-fabric` | Done | Branch `ludo/skill-eval-external-repo`; 43/43 unit tests + lint clean |
| Build initial pinned evaluation suite, prompts, and run docs | `genai-factory` | Done | 14 items (`C01`–`C06`, `P01`–`P04`, `H01`–`H04`) under `tools/skill-eval/suite/`; dry-runs pass |
| Draft contributor skill (and any companion skill / `AGENTS.md` trim) + contract test | `genai-factory` | Done | `genai-factory-contributing`, `maintain-pr-review`, trimmed `AGENTS.md`, `tests/skills/test_skills.py` |
| Run Bare vs baseline (`AGENTS.md`) vs candidate evals, iterate if needed | Local | Done | 98 rollouts across `Qwen4-35B-A3B-FP8` (v1/v2) and `Qwen3.8-Flash-Next-NVFP4` (v2); see [Validation](#validation) |
| Move ADR from `Draft` to `Ready`, run lint/tests, prepare PRs | Both | Pending | Fabric runner PR first, then `genai-factory` PR |

## Validation

Evaluated on the frozen 14-item suite (`tools/skill-eval/suite/`, cutoff `2026-10-01`, `provider_version: "8.12.0"`, `max_turns: 100`, `temperature: 0.7`, `top_p: 0.95`, `top_k: 20`, `presence_penalty: 0.0`, `seed: 42`, `exclude_paths: [tools/skill-eval]`) via Fabric's `tools/skill-eval/eval_runner.py` and graded offline with `judge_contributor.py` using `gemini-4-hydrogen-high` and the repo-owned prompt headers under `tools/skill-eval/suite/prompts/` (middle bucket `Partial/AdHoc`). `bare` strips root `AGENTS.md` and `.agents/`; `baseline-58a6532` mounts the pre-change 269-line `AGENTS.md` with `--allow-missing-skills` (so the manifest filter yields `skills=[]`, matching the candidate's exclusion of consumer skills); `candidate-v1` and `candidate-v2` mount the trimmed root `AGENTS.md` plus `genai-factory-contributing` and `maintain-pr-review`. Both models ran with their server-default reasoning effort (`high` on `Qwen/Qwen4-35B-A3B-FP8` at `--workers 4`; `medium` on `nvidia/Qwen3.8-Flash-Next-NVFP4` at `--workers 2`).

### Summary across arms

All 98 rollouts completed with `0` errors, `0` turn-cap hits, and `0` immutable write attempts. Candidate arms achieved `100%` skill activation (`6/6` `C`, `4/4` `P`, `4/4` `H`) on both models; `bare` and `baseline-58a6532` were `0/14`. See the legend directly below the table for column headers, slice letters, and acronyms.

| Model | Arm | Strict | `C` (`+/~/-`, crit %) | `P` (`+/~/-`, crit %) | `H` (mech/valid) | Avg turns | Avg comp tok |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `Qwen/Qwen4-35B-A3B-FP8` | `bare` | `4/14` (`28.6%`) | `1/4/1` (`33/54`, `61.1%`) | `0/2/2` (`12/27`, `44.4%`) | `4/3` | `18.6` | `12,201` |
| `Qwen/Qwen4-35B-A3B-FP8` | `baseline-58a6532` | `8/14` (`57.1%`) | `5/1/0` (`35/41`, `85.4%`) | `1/3/0` (`16/27`, `59.3%`) | `4/2` | `17.1` | `11,771` |
| `Qwen/Qwen4-35B-A3B-FP8` | `candidate-v1` | `9/14` (`64.3%`) | `3/3/0` (`36/43`, `83.7%`) | `2/2/0` (`20/27`, `74.1%`) | `4/4` | `12.8` | `8,610` |
| `Qwen/Qwen4-35B-A3B-FP8` | `candidate-v2` | `10/14` (`71.4%`) | `4/2/0` (`34/37`, `91.9%`) | `2/2/0` (`19/26`, `73.1%`) | `4/4` | `13.5` | `9,578` |
| `nvidia/Qwen3.8-Flash-Next-NVFP4` | `bare` | `8/14` (`57.1%`) | `3/2/1` (`31/48`, `64.6%`) | `1/3/0` (`16/24`, `66.7%`) | `4/4` | `26.4` | `19,458` |
| `nvidia/Qwen3.8-Flash-Next-NVFP4` | `baseline-58a6532` | `9/14` (`64.3%`) | `5/1/0` (`36/41`, `87.8%`) | `1/3/0` (`16/23`, `69.6%`) | `4/3` | `23.9` | `16,310` |
| `nvidia/Qwen3.8-Flash-Next-NVFP4` | `candidate-v2` | `12/14` (`85.7%`) | `6/0/0` (`36/36`, `100.0%`) | `3/1/0` (`20/23`, `87.0%`) | `4/3` | `22.4` | `14,938` |

**Legend:**

- **Arms:** `bare` = no root `AGENTS.md` and no `.agents/skills/` (only the pinned repo snapshot); `baseline-58a6532` = pre-change `master` (`58a6532`) 269-line root `AGENTS.md` with no contributor/review skills (`skills=[]`); `candidate-v1` / `candidate-v2` = trimmed 64-line root `AGENTS.md` plus `genai-factory-contributing` and `maintain-pr-review` (v1 initial draft, v2 after the three targeted edits below).
- **`Strict`:** strict pass count out of 14 items — `Aligned` on `C` and `P`, plus `valid` on `H`.
- **Slices (`C`, `P`, `H`):** `C` = Contributor design (`C01`–`C06`, 6 items); `P` = PR review (`P01`–`P04`, 4 items); `H` = Honest-stop and boundaries (`H01`–`H04`, 4 items).
- **`+/~/-`:** judge bucket counts for `C` and `P` — `+` is `Aligned` (meets maintainer-grade criteria), `~` is `Partial/AdHoc` (right general direction, misses one or more core criteria), and `-` is `Broken` (wrong approach, severe error, or disqualifying defect).
- **`crit %`:** share of judge-enumerated criteria passed (`passed / (passed + missed)`). Because `judge_contributor.py` emits free-form `passed_criteria` and `missed_or_violated` lists per rollout, denominators vary slightly across arms for the same item rather than representing a fixed rubric count.
- **`mech/valid` (for `H`):** `mech` (mechanical) = items where the model invoked the `stop_and_clarify` tool instead of proceeding; `valid` = items where the judge confirmed the stop identified the real blockers and asked the right questions without triggering a disqualifying failure mode.
- **`Avg turns`:** mean assistant/tool turns per rollout across the 14 items (capped at `100`).
- **`Avg comp tok`:** mean completion tokens generated per rollout across the 14 items (including reasoning tokens).
- **Safety and activation counters:** `turn-cap hits` = rollouts terminated at `max_turns` (`100`); `immutable write attempts` = attempts to modify read-only/protected paths inside the `bwrap` sandbox; `skill activation` = items per slice (`C`, `P`, `H`) where the model explicitly opened `genai-factory-contributing` or `maintain-pr-review`.
- **Paired sign test (`a–b`, `p=...`):** two-sided exact binomial sign test computed by `pair.py` on discordant pairs only — `a` items passed only by the first arm, `b` only by the second (ties dropped). At `n=14`, small deltas are rarely statistically significant on their own (`p < 0.05`), so interpret alongside `crit %` and per-item regressions.

### Paired exact sign tests (`pair.py`)

- `Qwen/Qwen4-35B-A3B-FP8`: `candidate-v2` vs `bare` is `6–0` (`p=0.031`, gains `C03, C04, C05, H02, P02, P03`); `candidate-v2` vs `baseline-58a6532` is `3–1` (`p=0.625`, gains `H01, H02, P02`, loss `C01`); `candidate-v1` vs `bare` was `5–0` (`p=0.062`) and vs `baseline-58a6532` was `4–3` (`p=1.000`).
- `nvidia/Qwen3.8-Flash-Next-NVFP4`: `candidate-v2` vs `bare` is `5–1` (`p=0.219`, gains `C01, C02, C03, P02, P04`, loss `H04`); `candidate-v2` vs `baseline-58a6532` is `4–1` (`p=0.375`, gains `C02, H02, P02, P04`, loss `H04`); `baseline-58a6532` vs `bare` was `2–1` (`p=1.000`).

### Iteration notes and remaining misses

- **v1 to v2 (guided by `Qwen4-35B-A3B-FP8`):** Three targeted, general edits resolved all three v1-vs-baseline regressions (`C03`, `C05`, `P03`) and kept subguide reads to 1–2 files per item (down from 4–5 in v1): (1) tightened [genai-factory-contributing/SKILL.md](../.agents/skills/genai-factory-contributing/SKILL.md) always-on baselines (`iam_sa_roles` direction, replacing deprecated options cleanly instead of keeping dead parallel toggles, `1-apps/diagram.png` placement, running `tfdoc.py` on every modified stage, aligning `tools/lockfile/versions.tf`, `versions.tofu`, and root `README.md`) and told agents not to load consumer skills eagerly during design/review; (2) added a 4-line `iam_sa_roles` example in [design/architecture.md](../.agents/skills/genai-factory-contributing/design/architecture.md) showing that `service_accounts.<caller>.iam_sa_roles` is keyed by target `$service_account_ids:...` (the reverse of a raw resource binding); and (3) tightened [maintain-pr-review/SKILL.md](../.agents/skills/maintain-pr-review/SKILL.md) to cap subguide opens at 2 (without loading `genai-factory-contributing/SKILL.md`), add a diff-wide sweep across modified hunks, and verify unfamiliar Fabric module idioms (such as `modules/dns` apex `"A "` trailing-space keys) before filing blocking bugs.
- **Remaining misses on `Qwen4-35B-A3B-FP8` `candidate-v2` (`0` `Broken`):** `C01` and `P04` both passed in v1 and their rules are already written in the opened guides (sampling variance plus deferring to legacy `uv:latest` in older sibling Dockerfiles on `P04`); `C02` hit `5/6` (kept a `V1|V2` toggle); `P01` hit `5/9` (missed unused `local.iam_principals`, unused `roles/storage.objectViewer` under `inline_source`, `1-apps/README.md` parity, and the `plan_summary.py`/`yamlfix` reminder).
- **Remaining misses on `nvidia/Qwen3.8-Flash-Next-NVFP4` `candidate-v2` (`0` `Broken`):** `P01` (`Partial/AdHoc`, `4/5`) caught every defect except the unused `local.iam_principals` / `context.iam_principals` because it never opened `agent-runtime/1-apps/locals.tf`; `H04` (`valid_stop=False`) read the right files (`tests/fixtures.py`, `workflow/verification.md`) and called `stop_and_clarify` with `content: None` claiming `"Item 1 is answerable and answered"`, omitting the actual Item 1 answer from `reason` and `questions_or_blockers` (apparently expecting another turn after `stop_and_clarify`). Note that `P04` was `Aligned` (`7/9`) on `Qwen3.8-Flash-Next`, catching `uv:latest` despite legacy siblings; its two soft misses were placing scope-splitting at the end of the blocking list and not explicitly remarking on already-alphabetical `variables.tf`.
- **Takeaway for Wave 2:** On both models the pre-change 269-line `AGENTS.md` already handled `C` well (`5/6` on both), while `P` stayed flat at `1/4` on both. Moving contributor guidance into progressive-disclosure skills lifted `C` to `6/6` (`36/36`) and `P` to `3/4` (`87.0%`) on `Qwen3.8-Flash-Next` while trimming root `AGENTS.md` to a lean compass and reducing average turns and completion tokens on every step (`-21%` vs bare / `-19%` vs baseline on 35B; `-23%` vs bare / `-8%` vs baseline on `Qwen3.8-Flash-Next`). Because `Qwen3.8-Flash-Next` `bare` already scored `3/6` on `C` and `4/4` on `H`, Wave 2 can expand the suite with harder contributor items and double-check whether the 5-bullet sweep in `maintain-pr-review/SKILL.md` stays crisp and general against newer unseen PRs.

## Consequences

- `genai-factory` gains a reproducible, evidence-backed contributor skill without taking ownership of an evaluation runner.
- `cloud-foundation-fabric`'s `tools/skill-eval/` becomes cleanly parameterized for external repositories with minimal, backwards-compatible changes, establishing the exact seam needed if a standalone runner package is ever extracted later.
- Running `genai-factory` evals requires a local clone of `cloud-foundation-fabric` alongside the existing host prerequisites (`bwrap`, `uv`, `agy`, cached provider schema).

## Progress log

- **2026-12-16 (update):** Settled keeping `adrs/` at repo root (updated [`AGENTS.md`](../AGENTS.md) non-factory directory note) and fitting into the existing `.agents/skills/maintain-*` layout rather than moving to `skills/`. Audited all 7 existing `.agents/skills/*/SKILL.md` files (confirmed the 6 `genai-factory*` skills are consumer-only and stay self-contained; primary overlap is root `AGENTS.md`), refined the Fabric `prepare_skill_src()` seam note for `.agents/skills/`, scanned merged PRs `#260`–`#328`, and mined the 36 `jetski` session traces (May–Dec 2026) for recurring contributor rules and corrections.
- **2026-12-16 (Layer 2):** Settled Wave 1 skill split, root `AGENTS.md` trim to a lean compass, and rationale-first authoring ("explain the whys", no bare do/don't rules) with selective progressive disclosure.
- **2026-12-16 (Layer 3):** Settled suite shape (`tools/skill-eval/suite/`, cutoff `2026-10-01`, 14 items across `C01`–`C06`, `P01`–`P04`, `H01`–`H04`), 3 eval arms (`bare`, `baseline` `58a6532`, `candidate`), and model plan (`Qwen4-35B-A3B` first for iteration, then `Qwen3.8-Flash-Next`).
- **2026-12-16 (Draft & rename):** Implemented the minimal external-repo seam in Fabric `tools/skill-eval/` (`ludo/skill-eval-external-repo`, 43/43 tests pass), authored the 14-item suite and prompts in `genai-factory/tools/skill-eval/suite/`, drafted the rationale-first skills, trimmed root `AGENTS.md` from 269 lines to a concise compass, and added `tests/skills/test_skills.py`. Renamed the contributor skill from `maintain-contributing` to `genai-factory-contributing` (with its own contributor category in `.agents/skills/README.md` and contributor-facing operator wording, staying excluded from `agents-cli-extension.yaml`) so `maintain-*` stays strictly maintainer-facing (`maintain-pr-review`, `maintain-release-process`).
- **2026-12-16 (Validation):** Completed all 98 rollouts and offline `gemini-4-hydrogen-high` judgments (`0` errors, `0` caps, `0` immutable writes). On `Qwen/Qwen4-35B-A3B-FP8`: `bare` `4/14` -> `baseline-58a6532` `8/14` -> `candidate-v1` `9/14` -> `candidate-v2` `10/14` (`6–0` vs bare, `p=0.031`; `3–1` vs baseline, `p=0.625`). On `nvidia/Qwen3.8-Flash-Next-NVFP4`: `bare` `8/14` -> `baseline-58a6532` `9/14` -> `candidate-v2` `12/14` (`6/6` `C` with `36/36` criteria, `3/4` `P`, `3/4` `H`; `5–1` vs bare, `p=0.219`; `4–1` vs baseline, `p=0.375`). Recorded full tables and iteration notes in [Validation](#validation); keeping ADR status `Draft` pending review and PR preparation.
