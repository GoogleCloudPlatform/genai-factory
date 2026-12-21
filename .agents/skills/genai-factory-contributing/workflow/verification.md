# Verification: Offline Checks and Live E2E

The most common contributor mistake in `genai-factory` is confusing offline `pytest` inventory tests with live end-to-end (E2E) deployment verification — they test completely different things and neither replaces the other.

## Offline Verification (Before Every Commit and Push)

Offline checks verify syntax, formatting, links, boilerplate, documentation tables, unit tests, and Terraform plan inventories (using `tftest`). Always invoke them through `uv run` rather than bare `pytest` or system Python so dependencies match [`pyproject.toml`](../../../../pyproject.toml) and [`uv.lock`](../../../../uv.lock) (CI runs them through `uv run` as well).

```shell
# 1. Regenerate tfdoc tables whenever variables.tf or outputs.tf changes (never hand-edit)
uv run tools/tfdoc.py <factory>/0-prereqs
uv run tools/tfdoc.py <factory>/1-apps

# 2. Regenerate tftest inventory YAML whenever planned resources/outputs change
#    (redirect to a temp file first so a failure does not truncate the baseline)
uv run tools/plan_summary.py <factory>/0-prereqs \
  tests/<factory_underscored>/0_prereqs/simple.tfvars \
  > /tmp/simple.yaml && mv /tmp/simple.yaml tests/<factory_underscored>/0_prereqs/simple.yaml

# 3. Format regenerated inventory YAML for repository consistency
#    (convention via [tool.yamlfix] in pyproject.toml; .yamllint ignores **/tests/ and CI does not run yamlfix)
uv run yamlfix tests/<factory_underscored>/0_prereqs/simple.yaml

# 4. Run targeted pytest (note underscores, not dashes: cloud_run_single/0_prereqs)
uv run pytest tests/<factory_underscored>

# 5. Run full pre-commit (boilerplate, terraform fmt, tflint, check_documentation,
#    check_links, yapf, yamllint, codespell, end-of-file-fixer, trailing-whitespace)
uv run pre-commit run --all-files
```

- **Audit every changed inventory line:** Run `git diff tests/` after regenerating inventories. Unexpected resource count changes, dropped attributes, or accidental secret/path leakage are real bugs, not baselines to overwrite blindly.
- **Local `cloud-foundation-fabric` mirror for speed or offline runs:** Rewrite the Fabric git URL via environment variables instead of editing module `source` strings:

```shell
GIT_CONFIG_COUNT=1 \
  GIT_CONFIG_KEY_0="url.file:///path/to/cloud-foundation-fabric.insteadOf" \
  GIT_CONFIG_VALUE_0="https://github.com/GoogleCloudPlatform/cloud-foundation-fabric.git" \
  uv run pytest tests/<factory_underscored>
```

- **Do not leave stale Terraform state/generated files around:** `tests/fixtures.py` (`_prepare_root_module`, also used by `tools/plan_summary.py`) already excludes `providers.tf`, `[0-9]-*-providers.tf`, `*.auto.tfvars`, `.terraform`, and `terraform.tfstate*`, so leaving them does not break offline `pytest` or `plan_summary.py`. Still remove `0-prereqs`-generated `1-apps/providers.tf` and `1-apps/terraform.auto.tfvars` after teardown for repository hygiene, to avoid accidentally committing local state config, and to keep direct `terraform` commands clean (see cleanup below).
- **Add regression unit tests for logic and security fixes:** Terraform inventories do not test Python application logic, IAM scoping invariants in YAML, or security edge cases. Add focused unit tests under `tests/<factory_underscored>/test_*.py` (for example `test_firestore_idor.py`, `test_iam_sa_scoping.py`, `test_model_armor.py`), and if a test introduces a new dev dependency, add it cleanly to the `test` dependency group in `pyproject.toml` and update `uv.lock` so CI passes too.
- **Check `.agents/skills` contracts when touching skills:** `uv run pytest tests/skills` validates skill layout, frontmatter, `.agents/skills/README.md`, and `agents-cli-extension.yaml`.
- **Keep scope discipline during interactive debugging:** When a user asks only to run or fix a specific script or deployment command, do not launch the full repo `pytest` suite unasked; run the full offline checks before committing and pushing a PR.

## Live End-to-End (E2E) Verification

Offline `tftest` plans cannot catch live IAM propagation, missing service-agent grants, `*.rep.googleapis.com` DNS/PSC timeouts, `AGENT_IDENTITY` mTLS / certificate-bound token rejections, Cloud Build `uv.lock` failures, or broken sample app runtime code. Whenever a PR changes infrastructure, IAM, networking, models, scripts, or sample apps meaningfully (and always when asked):

1. **Follow the READMEs as a user would:** Do not shortcut around the documented commands. Running the exact flow in `0-prereqs/README.md` and `1-apps/README.md` simultaneously validates the code and catches stale instructions.
2. **Confirm target and isolate in fresh projects (blocking gate):** Before running `terraform apply`, confirm the target parent org/folder, billing account, and random short prefix (`<= 9` lowercase chars/digits) with the user unless already provided for this run, since provisioning creates billable projects and resources. Verify local ADC has a `quota_project_id` set (`gcloud auth application-default set-quota-project`) before `0-prereqs` so `orgpolicy.googleapis.com` does not fall back to `764086051850`, then deploy `0-prereqs` and allow ~60s for `ServiceAccountTokenCreator` on `iac-rw` to propagate before running `1-apps`. Never put `enable_deletion_protection = false` inside `*.tpl` files; set it only in your temporary local `1-apps/terraform.tfvars` if needed.
3. **Test without uncertain roles first:** When adding a role you suspect might not be required, start without it during E2E and add it only if deployment or runtime actually fails with permission denied.
4. **Run all output commands and exercise actual functionality:** A clean `terraform apply` alone is not an E2E test. Run every emitted deployment command from `terraform output` (exporting `CLOUDSDK_BILLING_QUOTA_PROJECT=<service-project-id>` if local `gcloud` sets a different quota project) and test the real workload — for example send a natural-language query to an NL2SQL agent and verify a rejected/blocked prompt or dataset, test both OAuth and non-OAuth MCP connectors, or exercise both `adk` and `adk-a2a` apps in `agent-runtime`.
5. **Ask before tearing down (blocking gate):** Keep the deployed projects up after E2E completes and wait for the user to confirm teardown, since they may want to inspect the live environment or run follow-up checks.
6. **Tear down cleanly and delete generated files:** Follow [`genai-factory-operations-and-teardown`](../../genai-factory-operations-and-teardown/SKILL.md) (disable deletion protection if enabled, destroy `1-apps`, then destroy `0-prereqs`, accounting for the 5–15 minute `serverless-ipv4-cloudrun-*` Direct VPC Egress release window). Delete `1-apps/providers.tf`, `1-apps/terraform.auto.tfvars`, temporary `terraform.tfvars`, `.terraform*`, and `terraform.tfstate*` after teardown (for repository hygiene and clean direct `terraform` runs) before committing.
