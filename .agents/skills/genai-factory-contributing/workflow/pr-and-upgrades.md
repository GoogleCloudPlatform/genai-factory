# Pull Requests, Fabric Upgrades, and Learning Capture

This guide covers branching, PR scoping, upgrading Cloud Foundation Fabric tags, upstreaming from customer repositories, and keeping repository knowledge fresh.

## Branching, Commits, and PR Scoping

- **Fresh branch from latest `master`:** Always start each PR on a dedicated branch created from updated `master` (`feat/<name>` for features, `bug/<name>` for bugs, or the user's preferred personal prefix). When working across multiple PRs in sequence, rebase the next branch on the latest `master` before pushing so CI runs against current code.
- **One PR per factory (and one concern per PR):** When a bug or security fix touches multiple factories, or when refactoring spans unrelated concerns (such as `0-prereqs` `regional_apis`, `1-apps` `published_services`, and `modules/dns` recordsets), split into separate focused PRs — one per factory or per concern. Large multi-factory PRs inflate inventory diffs, hide subtle bugs, and force maintainers to review and E2E-test everything together.
- **Check sibling factories for the same bug:** Before finalizing a fix in one factory, inspect sibling factories for the same pattern (for example project-level `serviceAccountUser` on `crun-build-0`, or Model Armor callback bugs). Report every affected factory to the user so you can open follow-up per-factory PRs or note why siblings are unaffected.
- **Conventional Commits and accurate PR descriptions:** Use concise Conventional Commits titles (for example `feat(agent-runtime): ...`, `fix(cloud-run-nl2sql-bq): ...`, `chore: ...`, `docs: ...`). Verify that every file and claim in the PR title and body actually appears in the git diff — stale descriptions that mention stages or features not in the diff waste review time and mislead future maintainers.
- **Confirm before publishing:** Run offline checks (`uv run pre-commit run --all-files` and impacted `uv run pytest` targets) first, check `git status` for stray generated files or scratch scripts, and present the drafted PR title and description for user approval before pushing or opening the PR for maintainer review. Note explicitly what was verified offline vs live E2E.

## Upgrading Cloud Foundation Fabric Versions

All factories must share one tagged Cloud Foundation Fabric version so the repository tests cleanly as a unit and the nightly automation stays consistent:

1. **Let the nightly workflow lead, or use the repo tools:** The nightly GitHub workflow checks for new Fabric tags with `uv run tools/fetch_latest_tag.py` and updates references with `uv run tools/update_fabric_ref.py <dir> <tag>`. Never hand-edit `ref=vX.Y.Z` in a single factory.
2. **When a new Fabric tag breaks tests, split into two PRs:** First, open a small PR on latest `master` bounding the Fabric compatibility range in root [`README.md`](../../../../README.md) to the last working tag (for example `v59.2.0`) so a patch/minor release can still be cut safely if needed (see [`maintain-release-process`](../../maintain-release-process/SKILL.md)). Second, create a separate branch, run `uv run tools/update_fabric_ref.py . <new-tag>`, update Google provider constraints in [`tools/lockfile/versions.tf`](../../../../tools/lockfile/versions.tf), [`tools/lockfile/versions.tofu`](../../../../tools/lockfile/versions.tofu), and root `README.md`, fix breaking changes, regenerate inventories (`uv run tools/plan_summary.py` + `uv run yamlfix`), and run `uv run pytest tests`.
3. **Run live E2E on substantial upgrades:** Minor/cosmetic tag bumps only need offline tests; upgrades that alter module interfaces, IAM versions, or networking should be verified live E2E on the affected factory before merging.

## Upstreaming From Customer Repositories

When porting features developed in a private customer engagement into `genai-factory`:

- Remove every customer-specific requirement, org/project ID, domain, and secret, generalizing the interface to match existing factory conventions and optional flags.
- Leave out one-off helper scripts or delicate customer-only IAM tweaks unless they are genuinely reusable and explicitly requested.
- Check both directions when done: note whether any bug fix discovered while upstreaming is worth porting back to the customer repository, and keep the two repositories strictly decoupled.

## Capturing Learnings After Significant Changes

After landing (or finalizing) a non-trivial feature, security fix, or Fabric upgrade, pause and ask whether any durable finding should be recorded for future contributors and agents:

- **Factory-specific learnings** (API quirks, unique IAM/service-agent caveats, key files, new test cases) go into `<factory>/AGENTS.md` (and `<factory>/SKILL.md` if it affects how a consumer deploys or troubleshoots the factory).
- **Cross-factory operational learnings** (teardown, quota project, shared `*.rep.googleapis.com` or Model Armor behavior) belong in the matching shared consumer skill under `.agents/skills/genai-factory-*/SKILL.md` rather than duplicated inside root `AGENTS.md`.
- **Cross-factory contributor rules or architectural decisions** belong in `.agents/skills/genai-factory-contributing/` (or a new ADR under `adrs/` when introducing a major architectural pattern), keeping root `AGENTS.md` lean.
- **User-facing operational notes** (such as an IAM propagation delay on fresh deploy, or default `model_location` / runtime-bound token tradeoffs) must live in the factory's `1-apps/README.md` as well as `<factory>/SKILL.md` so human deployers see them too.
