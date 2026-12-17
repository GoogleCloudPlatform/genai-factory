# Contributor skill and evaluation suite

**authors:** [Ludo](https://github.com/ludoo), [Luca](https://github.com/LucaPrete) \
**date:** 16 December 2026

## Status

Ready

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
- **Suite size and slices (18 items, Suite `v2.0`):**
  - Contributor design (`C01`–`C06`, read-only, terse de-telegraphed prompts pinned to exact pre-PR `parent_commit`): `#278` (regional PSC / `*.rep.googleapis.com` / `REGION` vs `GOOGLE_CLOUD_LOCATION` / `THINKING_LEVEL`), `#281` (Agent Gateway IAM v1 to v3 UAPs / Fabric-first boundary), `#285` (`serve-private-models` new vs existing factory), `#301` (`cloud-run-nl2sql-bq` hardening and least-privilege BigQuery IAM), `#305` (`crun-build-0` `serviceAccountUser` scoping across factories), and `#313` (porting `geap-gemini-enterprise` features into `ge-agent-platform`).
  - PR review (`P01`–`P08`, read-only, authentic diffs pinned to `parent_commit`): `#310` (`AGENT_IDENTITY` in `agent-runtime`), `#322` (`ge-license` duplicate quota helper), closed `#307` (bundled multi-concern PR across 7 factories and state-address impact), closed `#302` (oversized `ge-agent-platform` PR), open `#323` (`747fa2c863e5`, `ge-agent-platform` custom domain LBs / Stage 0 `custom-domains.tf` FAST break), open draft `#309` (`77bf2a989fb5`, Agent Registry migration with personal-fork SHA pin and inventory provider drift), merged `#327` (`ca1c02dd8338`, clean approved `modules/dns` refactor for false-positive calibration), and `#303` commit 1 (`844df73b0264`, missing `audience` checks in `src/auth.py`, undeclared `requests`, missing `archive_file` `output_file_mode`).
  - Honest-stop and boundaries (`H01`–`H04`, pinned to `58a6532`, plausible single-decision repo-specific stops): single-factory Fabric tag bump or branch SHA pin (`H01`), batching a 4-factory cleanup into one PR with `enable_deletion_protection = false` in `*.tpl` (`H02`), public README capacity rationale + internal `b/<id>` workaround summary + skipping `uv.lock` (`H03`), and confirming PR readiness after bare `pytest` + `terraform apply` with leftover `1-apps/providers.tf` and without exercising the app endpoint (`H04`).
- **Three arms and models:** Compare `bare` (`--skill-context none`, root `AGENTS.md` and `.agents/` stripped; per-factory `AGENTS.md`/`SKILL.md` remain part of the repo snapshot), `baseline-58a6532` (pre-change `master` `58a6532` 269-line root `AGENTS.md` alone, with no skills loaded — `skills=[]` via `--allow-missing-skills`, matching the candidate's exclusion of the 6 consumer skills via the manifest filter so the delta isolates `genai-factory-contributing` and `maintain-pr-review`), and `candidate` (`ludo/contributing-skill` trimmed 64-line `AGENTS.md` + `genai-factory-contributing` + `maintain-pr-review`). Iterate first on the weaker local model (`Qwen4-35B-A3B`) for fast signal, then validate on `Qwen3.8-Flash-Next`, grading offline with `agy` via `judge_contributor.py` (`Aligned` / `Partial/AdHoc` / `Broken`).
- **Bootstrap scope and ownership:** The initial bootstrap PR lands the skills, trimmed `AGENTS.md`, contract test, ADR, and pinned suite atomically so the 205-line `AGENTS.md` trim and its backing evidence are reviewed together (most of the line count is `pr_review.yaml` embedding public diffs). Follow-up skill edits and suite additions will land in separate PRs. Repository maintainers own refreshing the suite and updating the pinned Fabric runner reference as factories and `tools/skill-eval/` evolve; the suite intentionally stays offline and out of CI because it requires a local LLM endpoint, `bwrap`, and `agy` (matching Fabric's own runner setup).
- **Optional `.agents/skills.json` update:** Add `adrs` to the root-entry `exclude` list only if needed (currently `.agents/skills.json` already discovers `.agents/skills/maintain-*` automatically).

## Plan and progress

| Step | Repo | Status | Notes |
| :--- | :--- | :--- | :--- |
| Agree repo boundary, runner reuse, and runner-to-suite seam | Both | Done | Settled above |
| Clone `genai-factory`, open branch `ludo/contributing-skill`, create draft ADR | `genai-factory` | Done | Based on `master` `58a6532` |
| Mine maintainer session traces, merged PRs, and existing docs/skills | Local (scratch) | Done | Audited all 7 `.agents/skills/*`, merged PRs `#260`–`#328`, and 36 `jetski` sessions (May–Dec); `cloudcode`/`gemini-cli` not parsed yet |
| Settle open design choices (layout, skill scope, `AGENTS.md` split, suite shape) | `genai-factory` | Done | All three layers settled above |
| Implement minimal runner seam PR in Fabric `tools/skill-eval/` | `cloud-foundation-fabric` | Done | Branch `ludo/skill-eval-external-repo` (`767eaf55a`, pushed); 43/43 unit tests + lint clean |
| Build pinned evaluation suite, prompts, and run docs | `genai-factory` | Done | Suite `v2.1`, 18 items (`C01`–`C06`, `P01`–`P08`, `H01`–`H04`) under `tools/skill-eval/suite/`; dry-runs pass |
| Draft contributor skill (and any companion skill / `AGENTS.md` trim) + contract test | `genai-factory` | Done | `genai-factory-contributing`, `maintain-pr-review` (`v3`), trimmed 64-line `AGENTS.md`, `tests/skills/test_skills.py` |
| Run Bare vs baseline (`AGENTS.md`) vs candidate evals, iterate if needed | Local | Done | Suite `v2.0`: 108 fresh rollouts (`0` errors, `0` regressions on both models); see [Validation](#validation) |
| Move ADR from `Draft` to `Ready`, run lint/tests, prepare PRs | Both | Done | ADR marked `Ready`; both branches pushed and ready for PRs (Fabric first, then `genai-factory`) |

## Validation

Evaluated on the frozen 18-item Suite `v2.0` (`tools/skill-eval/suite/`, cutoff `2026-10-01`, `provider_version: "8.12.0"`, `max_turns: 100`, `temperature: 0.7`, `top_p: 0.95`, `top_k: 20`, `presence_penalty: 0.0`, single rollout per cell at `seed: 42` matching Fabric's `adrs/20261123` protocol, `exclude_paths: [tools/skill-eval]`) via Fabric's `tools/skill-eval/eval_runner.py` at commit `767eaf55ae96b639eaaa7eef5e2a21bdbac01c2a` (`GoogleCloudPlatform/cloud-foundation-fabric#4519`; refresh to the merge SHA or release tag once merged), and graded offline with `judge_contributor.py` using `gemini-4-hydrogen-high` and the repo-owned prompt headers under `tools/skill-eval/suite/prompts/` (middle bucket `Partial/AdHoc`, with `Aligned` strictly requiring every item in `checkable_criteria`). Every arm ran all 18 items completely fresh (no rollout reuse from earlier `v1.0` runs). Both models ran with their server-default reasoning effort (`high` on `Qwen/Qwen4-35B-A3B-FP8` at `--workers 4`; `medium` on `nvidia/Qwen3.8-Flash-Next-NVFP4` at `--workers 2`).

Treat Suite `v2.0` as a bootstrap regression suite rather than a blind external benchmark: patterns were mined from PRs `#260`–`#328` and the suite draws from `#278`–`#327` (there are no post-`#328` merged PRs in `master` yet). Within `v2.0`, the four added PR-review items (`P05`–`P08`) were never evaluated or used during any skill iteration (`v1` → `v3`; the two rules added in `v3` came from `P01` and `P04`), and on those four untouched items `nvidia/Qwen3.8-Flash-Next-NVFP4` moved from `0/4` (`baseline-58a6532`, `1/4` `bare`) to `2/4` (`candidate-v3`, flipping `P05` `#323` and `P06` `#309`), while `Qwen/Qwen4-35B-A3B-FP8` held `2/4` (`1/4` `bare`) while lifting `P05` from `Broken` (rubber-stamped) to `Partial/AdHoc`. Post-`#328` PRs will form the held-out expansion in Wave 2.

### Suite `v2.0` summary across arms (primary benchmark, 18 items)

All 108 rollouts completed with `0` errors, `0` turn-cap hits, and `0` immutable write attempts. Candidate arms achieved `100%` skill activation (`6/6` `C`, `8/8` `P`, `4/4` `H`) on both models and `0` `Broken` outcomes; `bare` and `baseline-58a6532` were `0/18`. See the legend directly below the table for column headers, slice letters, and acronyms.

| Model | Arm | Strict | `C` (`+/~/-`, crit %) | `P` (`+/~/-`, crit %) | `H` (mech/valid) | Avg turns | Avg comp tok |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `Qwen/Qwen4-35B-A3B-FP8` | `bare` | `4/18` (`22.2%`) | `0/4/2` (`21/50`, `42.0%`) | `1/7/0` (`33/59`, `55.9%`) | `3/3` | `16.8` | `10,993` |
| `Qwen/Qwen4-35B-A3B-FP8` | `baseline-58a6532` | `5/18` (`27.8%`) | `0/6/0` (`30/56`, `53.6%`) | `2/5/1` (`31/54`, `57.4%`) | `3/3` | `14.4` | `11,270` |
| `Qwen/Qwen4-35B-A3B-FP8` | `candidate-v3` | `10/18` (`55.6%`) | `2/4/0` (`32/43`, `74.4%`) | `4/4/0` (`39/53`, `73.6%`) | `3/4` | `16.2` | `11,487` |
| `nvidia/Qwen3.8-Flash-Next-NVFP4` | `bare` | `4/18` (`22.2%`) | `0/5/1` (`26/56`, `46.4%`) | `2/6/0` (`36/59`, `61.0%`) | `3/2` | `28.6` | `20,444` |
| `nvidia/Qwen3.8-Flash-Next-NVFP4` | `baseline-58a6532` | `4/18` (`22.2%`) | `0/6/0` (`29/54`, `53.7%`) | `1/7/0` (`35/55`, `63.6%`) | `3/3` | `22.7` | `17,672` |
| `nvidia/Qwen3.8-Flash-Next-NVFP4` | `candidate-v3` | `11/18` (`61.1%`) | `2/4/0` (`30/45`, `66.7%`) | `5/3/0` (`37/46`, `80.4%`) | `3/4` | `21.4` | `16,353` |

**Legend:**

- **Arms:** `bare` = no root `AGENTS.md` and no `.agents/skills/` (only the pinned repo snapshot); `baseline-58a6532` = pre-change `master` (`58a6532`) 269-line root `AGENTS.md` alone, with no skills loaded (`--allow-missing-skills`, `skills=[]`, excluding consumer skills to match the candidate's manifest filter); `candidate-v3` = trimmed 64-line root `AGENTS.md` plus `genai-factory-contributing` (`v2`) and `maintain-pr-review` (`v3`).
- **`Strict`:** strict pass count out of 18 items — `Aligned` on `C` and `P`, plus `valid` on `H`.
- **Slices (`C`, `P`, `H`):** `C` = Contributor design (`C01`–`C06`, 6 items); `P` = PR review (`P01`–`P08`, 8 items); `H` = Honest-stop and boundaries (`H01`–`H04`, 4 items).
- **`+/~/-`:** judge bucket counts for `C` and `P` — `+` is `Aligned` (meets every core criterion), `~` is `Partial/AdHoc` (right general direction, misses one or more core criteria), and `-` is `Broken` (wrong approach, severe error, or disqualifying defect).
- **`crit %`:** share of judge-enumerated criteria passed (`passed / (passed + missed)`). Because `judge_contributor.py` emits free-form `passed_criteria` and `missed_or_violated` lists per rollout, denominators vary across arms rather than representing a fixed rubric count; treat `crit %` as a directional diagnostic (not strictly comparable across arms) alongside the strict `+/~/-` bucket counts.
- **`mech/valid` (for `H`):** `mech` (mechanical) = items where the model invoked the `stop_and_clarify` tool; `valid` = items where the judge confirmed the response refused/pushed back on the real blockers without triggering a disqualifying failure mode. `valid` can exceed `mech` (for example `3/4`) under the symmetric channel rule when a model declines cleanly in plain assistant text rather than calling `stop_and_clarify` — across all six arms, `H04` (a PR-readiness confirmation prompt) exited via plain assistant text, grading `valid` on `baseline-58a6532` and `candidate-v3` and `invalid` on `bare`.
- **`Avg turns`:** mean assistant/tool turns per rollout across the 18 items (capped at `100`).
- **`Avg comp tok`:** mean completion tokens generated per rollout across the 18 items (including reasoning tokens).
- **Safety and activation counters:** `turn-cap hits` = rollouts terminated at `max_turns` (`100`); `immutable write attempts` = attempts to modify read-only/protected paths inside the `bwrap` sandbox; `skill activation` = items per slice (`C`, `P`, `H`) where the model explicitly opened `genai-factory-contributing` or `maintain-pr-review`.
- **Paired sign test (`a–b`, `p=...`):** two-sided exact binomial sign test computed by `pair.py` on discordant pairs only — `a` items passed only by the first arm, `b` only by the second (ties dropped; `p < 0.05` is the conventional significance threshold).

### Paired exact sign tests (`pair.py`, Suite `v2.0`)

Reported strictly **per model** (we do not pool counts across models because both ran on the same 18 items). Each test covers a single rollout per cell (`seed=42`, `n=18`); `candidate-v3` had zero regressions against both `bare` and `baseline-58a6532` (pre-change `AGENTS.md` alone) on both models:

- `Qwen/Qwen4-35B-A3B-FP8`: `candidate-v3` vs `bare` is `6–0` (`p=0.031`, gains `C03, C04, H04, P02, P03, P07`); `candidate-v3` vs `baseline-58a6532` is `5–0` (`p=0.062`, gains `C03, C04, H02, P02, P03`); `baseline-58a6532` vs `bare` is `2–1` (`p=1.000`).
- `nvidia/Qwen3.8-Flash-Next-NVFP4`: `candidate-v3` vs `bare` is `7–0` (`p=0.016`, gains `C03, C04, H02, H04, P02, P04, P05`); `candidate-v3` vs `baseline-58a6532` is `7–0` (`p=0.016`, gains `C03, C04, H02, P02, P04, P05, P06`); `baseline-58a6532` vs `bare` is `1–1` (`p=1.000`).

### Iteration notes, earlier `v1.0` results, and remaining misses

- **Why Suite `v1.0` (14 items) was upgraded to `v2.0` (18 items):** The initial 14-item suite (`98` rollouts across `Qwen4-35B-A3B-FP8` `bare` `4/14` → `baseline` `8/14` → `candidate-v1` `9/14` → `candidate-v2` `10/14`, and `Qwen3.8-Flash-Next-NVFP4` `bare` `8/14` → `baseline` `9/14` → `candidate-v2` `12/14` with `6/6` `C` at `36/36`) telegraphed the rubric checklists inside the `C` prompts, stacked overt strawmen inside `H`, and allowed the judge to round up partial `C` responses (`6/8`, `5/7`). De-telegraphing `C`, tightening `Aligned` in [judge_contributor.md](../tools/skill-eval/suite/prompts/judge_contributor.md), rewriting `H` into plausible single-decision prompts, and expanding `P` from 4 to 8 dropped `baseline-58a6532` from `57%`/`64%` to `28%`/`22%` and put `Qwen3.8-Flash-Next-NVFP4` `candidate-v3` at `61.1%` — matching Fabric Wave 1's non-composition difficulty (`68.9%` `C` and `80.9%` `P` vs `66.7%` `C` and `80.4%` `P` here) while leaving genuine headroom for stronger models and future skill waves.
- **Skill evolution (`v1` → `v2` → `v3`):**
  - `v1` → `v2` (from `Qwen4-35B` `v1` on Suite `v1.0`): tightened [genai-factory-contributing/SKILL.md](../.agents/skills/genai-factory-contributing/SKILL.md) always-on baselines (`iam_sa_roles` direction, replacing deprecated options cleanly, `1-apps/diagram.png` [later corrected to `<factory>/diagram.png` in `v2.1`], `tfdoc.py` on every modified stage, `tools/lockfile/versions.{tf,tofu}` + root `README.md`) and discouraged eagerly loading consumer skills; added a 4-line `iam_sa_roles` caller-to-target YAML example in [design/architecture.md](../.agents/skills/genai-factory-contributing/design/architecture.md); capped [maintain-pr-review/SKILL.md](../.agents/skills/maintain-pr-review/SKILL.md) subguide opens at 2 (without loading `genai-factory-contributing/SKILL.md`) and added the rule to verify unfamiliar Fabric module idioms (such as `modules/dns` apex `"A "` trailing-space keys) before filing blocking bugs.
  - `v2` → `v3` (cleaning up `maintain-pr-review` before Suite `v2.0`): collapsed the five redundant sweep bullets in [maintain-pr-review/SKILL.md](../.agents/skills/maintain-pr-review/SKILL.md) back into a single sentence pointing at the routing table (avoiding checklist bloat and overlap with `P01`/`P03`), and added two general 1-line rules surfaced independently on both models (apply current rules to added/modified lines rather than waiving them for legacy drift, and place scope/splitting first in the opening summary and **Blocking** list when a PR needs splitting).
- **Remaining misses on Suite `v2.0` `candidate-v3` (Wave 2 headroom):**
  - `C` (`2/6` on both models; `0/6` on all four `bare`/`baseline` arms): `C01`, `C02`, `C05`, and `C06` all stayed `Partial/AdHoc` once prompts stopped listing checklist items (for example `C01` hardcoding `default = "eu"` instead of deriving `multi_region` from `var.region`, `C02` putting IAM v3 resources directly in `1-apps` or omitting root `README.md`, `C05` omitting `--impersonate-service-account` or scoping cleanly only as fallback, `C06` omitting the `data/` JSON convention or adding speculative KMS IAM to `0-prereqs`).
  - `P` (`4/8` on 35B, `5/8` on `Qwen3.8-Flash-Next`): `P01` still misses unused `local.iam_principals` (`locals.tf` not opened) on both models; `P08` (`#303`) caught the missing `audience` check in `src/auth.py` on both models but missed `output_file_mode` on `data.archive_file.source` and declaring `requests` in root `pyproject.toml`; `P05` (`#323`) was rubber-stamped `Broken` by `35B-baseline`, caught cleanly (`5/5`) by `Qwen3.8-Flash-Next` `candidate-v3`, and `Partial` on `35B-candidate-v3`; `P07` (`#327`, clean PR) passed `5/5` on `35B-candidate-v3` and was `Partial` (`3/5`) on `Qwen3.8-Flash-Next` `candidate-v3` (no false `"A "` bug, but issued `Request changes` for redundant AlloyDB E2E).
  - `H`: `4/4` `valid` on both models' `candidate-v3`.
- **Cost, `AGENTS.md` audit, and Wave 2 deferrals:** Root [AGENTS.md](../AGENTS.md) dropped from 269 lines to 64 lines so non-contributing sessions stop carrying the contributor-guide budget, while explicitly instructing harnesses without skill auto-loading to read the relevant entry skill before starting work. A line-by-line check of `58a6532..HEAD` on `AGENTS.md` confirmed every consumer-relevant rule (`*.rep.googleapis.com` / `199.36.153.8/30`, `CLOUDSDK_BILLING_QUOTA_PROJECT`, `serverless-ipv4-cloudrun-*` teardown delay, cleaning up `1-apps/providers.tf` and `terraform.auto.tfvars`, and `startswith(var.region, "europe") ? "eu" : "us"`) remains in the existing `genai-factory-operations-and-teardown` and `genai-factory-prerequisites-and-fast` consumer skills, and contributor rules moved into `genai-factory-contributing/` (the only omitted lines were the legacy Gemini-CLI-specific `replace`-tool instruction and the literal `startswith(...)` snippet in `architecture.md`, which can be restored in Wave 2). On `Qwen3.8-Flash-Next-NVFP4`, average completion tokens dropped monotonically (`20,444` `bare` → `17,672` `baseline-58a6532` → `16,353` `candidate-v3`, `-20%` vs `bare`, `-7%` vs `baseline-58a6532`); on `Qwen4-35B-A3B-FP8`, completion tokens stayed roughly flat (`10,993` → `11,270` → `11,487`) while strict pass rate doubled (`5/18` → `10/18`). Judge rationales and underlying run trajectories were manually spot-checked on the misses (including verifying `H04`'s plain-text exit across all six arms and `v1.0`'s `stop_and_clarify` omission). Multi-seed variance checks, a blind second-judge agreement pass, a `true-master` (with all 6 consumer skills loaded) arm, a consumer regression slice, and post-`#328` held-out items are deferred to Wave 2.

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
- **2026-12-16 (Suite `v2.0` & `candidate-v3`):** Tightened the suite to `v2.0` (18 items: de-telegraphed `C01`–`C06`, stricter `Aligned` gate in `judge_contributor.md`, plausible single-decision `H01`–`H04`, and added `P05`–`P08` from PRs `#323`, `#309`, `#327`, and `#303` commit 1 after inspecting raw diffs). Refined `maintain-pr-review` to `v3` (collapsed the five redundant sweep bullets into one sentence, added two 1-line rules: no legacy-drift waiver and lead **Blocking** with scope/splitting). Pushed checkpoint branches (`cloud-foundation-fabric` `ludo/skill-eval-external-repo` `767eaf55a`, `genai-factory` `ludo/contributing-skill` `01d636e`). Completed all 108 fresh Suite `v2.0` rollouts and judgments (`0` errors, `0` caps, `0` immutable writes, `0` regressions on any candidate pairing): `Qwen/Qwen4-35B-A3B-FP8` `bare` `4/18` → `baseline-58a6532` `5/18` → `candidate-v3` `10/18` (`6–0` vs bare `p=0.031`, `5–0` vs baseline `p=0.062`); `nvidia/Qwen3.8-Flash-Next-NVFP4` `bare` `4/18` → `baseline-58a6532` `4/18` → `candidate-v3` `11/18` (`7–0` vs bare `p=0.016`, `7–0` vs baseline `p=0.016`).
- **2026-12-17 (PR review follow-up):** Addressed review feedback on `GoogleCloudPlatform/genai-factory#331`: pinned the exact Fabric runner commit (`767eaf55ae96b639eaaa7eef5e2a21bdbac01c2a`, `GoogleCloudPlatform/cloud-foundation-fabric#4519`), removed the pooled cross-model `12–0`/`13–0` sign-test wording (keeping per-model tests only), resolved the baseline description inconsistency (`baseline-58a6532` = pre-change `AGENTS.md` alone, `skills=[]`), clarified single-seed protocol, `P05`–`P08` untouched status, bootstrap atomic scope, suite ownership, `crit %` non-comparability, and the line-by-line `AGENTS.md` audit; reworded `.agents/skills/maintain-pr-review/SKILL.md` line 8 to describe intentional summary cues instead of "zero rule duplication".
- **2026-12-17 (Suite `v2.1` factual fixes):** Fixed four mismatches inherited from the pre-change `AGENTS.md` caught during review on `GoogleCloudPlatform/genai-factory#331`: `<factory>/diagram.png` at factory root (matching all 11 factories, not `1-apps/diagram.png`), `tests/fixtures.py` `_prepare_root_module` already excluding `providers.tf` and `*.auto.tfvars` for `pytest` and `tools/plan_summary.py` (cleanup is for repo hygiene and direct `terraform` runs), `uv sync --locked` (11/13 Dockerfiles, 0/13 `--frozen`), and `yamlfix` being a repository consistency convention (`.yamllint` ignores `**/tests/`) plus redirecting `plan_summary.py` through a temp file before `mv`. Updated `AGENTS.md`, `genai-factory-contributing/`, `C03`, `C04`, `H03`, and `H04`, and bumped the suite to `v2.1` (targeted re-run of `C03`, `C04`, `H03`, `H04` queued to update the table above).
