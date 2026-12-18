# GenAI Factory Skill Evaluation Suite

This directory holds the offline evaluation suite for `GoogleCloudPlatform/genai-factory` contributor and maintainer skills (`.agents/skills/genai-factory-contributing/` and `.agents/skills/maintain-pr-review/`), backing [adrs/20261216-contributing-skill.md](../../adrs/20261216-contributing-skill.md).

Rather than duplicating an evaluation runner inside this repository, this suite reuses Cloud Foundation Fabric's `tools/skill-eval/` runner directly from a local sibling checkout (with `--repo` and `--manifest`). Every item runs inside a network-disabled `bwrap --tmpfs / --unshare-net` sandbox against a pinned `git archive` snapshot (with `tools/skill-eval/` stripped so items and rubrics never leak).

## Prerequisites

- A full (non-shallow) local clone of `GoogleCloudPlatform/genai-factory` so `git archive` can extract every pinned `parent_commit`.
- A local clone of `GoogleCloudPlatform/cloud-foundation-fabric` containing the external-repo `tools/skill-eval/` support (set `FABRIC_REPO` below; merged into Fabric `master` at commit `bfbdcbf29a6b0ef37e3feb433bcb1f6e6ae0237f` via PR [GoogleCloudPlatform/cloud-foundation-fabric#4519](https://github.com/GoogleCloudPlatform/cloud-foundation-fabric/pull/4519)). The Suite `v2.0` and `v2.1` numbers in [adrs/20261216-contributing-skill.md](../../adrs/20261216-contributing-skill.md) were produced against that PR's pre-merge commit `767eaf55ae96b639eaaa7eef5e2a21bdbac01c2a`. Repository maintainers own refreshing this suite and runner pin as factories and Fabric's runner evolve.
- The standard Fabric `tools/skill-eval/` host prerequisites: `bwrap`, `uv`, `agy` (for offline rubric grading via `judge_contributor.py`), an OpenAI-compatible model endpoint (for example vLLM on `http://127.0.0.1:8000/v1`), and the offline `8.12.0` provider schema cache under `~/.cache/fabric-skill-eval/` (see `$FABRIC_REPO/tools/skill-eval/README.md`).

## Running an evaluation (bare, baseline, candidate)

Run all commands from the `genai-factory` root (or pass `--repo /path/to/genai-factory`). Keep `--out-dir` outside both repositories (for example under `~/.cache/genai-factory-skill-eval/runs/`).

```shell
FABRIC_REPO="${FABRIC_REPO:-../cloud-foundation-fabric}"
RUNS_ROOT="${GENAI_EVAL_RUNS_DIR:-$HOME/.cache/genai-factory-skill-eval/runs}"
BASE_REV="58a6532"
CAND_REV="$(git rev-parse --short HEAD)"

# 1. Stage baseline (pre-skill AGENTS.md) and candidate skill trees
rm -rf "/tmp/gf-skill-src/$BASE_REV" "/tmp/gf-skill-src/$CAND_REV"
mkdir -p "/tmp/gf-skill-src/$BASE_REV" "/tmp/gf-skill-src/$CAND_REV"
git archive "$BASE_REV" -- AGENTS.md .agents/skills | tar -x -C "/tmp/gf-skill-src/$BASE_REV"
git archive "$CAND_REV" -- AGENTS.md .agents/skills | tar -x -C "/tmp/gf-skill-src/$CAND_REV"

# 2. Dry-run manifest, snapshots, provider schema cache, and skill mounts
uv run --with pyyaml --with jsonschema --with openai \
  python3 "$FABRIC_REPO/tools/skill-eval/eval_runner.py" \
  --repo . \
  --manifest tools/skill-eval/suite/manifest.yaml \
  --skill-src "/tmp/gf-skill-src/$CAND_REV" \
  --out-dir /tmp/gf-eval-dryrun \
  --dry-run

# 3. Run the three arms with identical decoding settings
COMMON=(
  --repo .
  --manifest tools/skill-eval/suite/manifest.yaml
  --base-url http://127.0.0.1:8000/v1
  --api-key EMPTY
  --model "<model>"
  --workers 1 --max-turns 100
  --temperature 0.7 --top-p 0.95 --top-k 20 --presence-penalty 0.0 --seed 42
  --items all
)

uv run --with pyyaml --with jsonschema --with openai \
  python3 "$FABRIC_REPO/tools/skill-eval/eval_runner.py" \
  "${COMMON[@]}" --skill-context none --out-dir "$RUNS_ROOT/bare"

uv run --with pyyaml --with jsonschema --with openai \
  python3 "$FABRIC_REPO/tools/skill-eval/eval_runner.py" \
  "${COMMON[@]}" --skill-src "/tmp/gf-skill-src/$BASE_REV" --allow-missing-skills \
  --out-dir "$RUNS_ROOT/baseline-$BASE_REV"

uv run --with pyyaml --with jsonschema --with openai \
  python3 "$FABRIC_REPO/tools/skill-eval/eval_runner.py" \
  "${COMMON[@]}" --skill-src "/tmp/gf-skill-src/$CAND_REV" \
  --out-dir "$RUNS_ROOT/candidate-$CAND_REV"
```

Pass `--resume` to continue an interrupted arm. Use `--reasoning-effort medium` when supported by the target model (or omit to use the model default, for example `Qwen4-35B-A3B`).

## Grading and pairing

Grade each arm offline with `judge_contributor.py` using the repo-owned prompt headers under [suite/prompts/](suite/prompts/system.md) (which default the middle bucket to `Partial/AdHoc`), then compare arms with `pair.py`:

```shell
for arm in "bare" "baseline-$BASE_REV" "candidate-$CAND_REV"; do
  for slice in contributor pr_review honest_stop; do
    uv run --with pyyaml python3 "$FABRIC_REPO/tools/skill-eval/judge_contributor.py" \
      --suite "tools/skill-eval/suite/${slice}.yaml" \
      --prompt-file "tools/skill-eval/suite/prompts/judge_${slice}.md" \
      --runs-dir "$RUNS_ROOT/$arm/runs" \
      --out "$RUNS_ROOT/$arm/${slice}-judgments.json"
  done
done

python3 "$FABRIC_REPO/tools/skill-eval/pair.py" \
  "$RUNS_ROOT/bare" \
  "$RUNS_ROOT/baseline-$BASE_REV" \
  "$RUNS_ROOT/candidate-$CAND_REV"
```

See [suite/README.md](suite/README.md) for provenance, item tables, and freezing rules.
