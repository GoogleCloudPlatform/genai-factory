# Contributing

Thank you for considering contributing to this project!

We welcome contributions of all kinds. To get started:

1. **Sign [Google CLA](https://cla.developers.google.com/about/google-individual)**
2. **Fork the repository** on GitHub.
3. **Make your changes** in a new branch (`feat/<name>` for features, `bug/<name>` for bugs).
4. **Verify all PR gates below** and **submit a pull request** against `master` with a clear description of your changes and verification results.

We will review your pull request and provide feedback as soon as possible.

Thank you for your contributions!

## Pull Request Gates

Before opening or marking a pull request ready for review, ensure all applicable gates pass:

1. **Formatting, linting, and generated docs:** Regenerate modified stage README tables with `uv run tools/tfdoc.py <factory>/<stage>` (never edit `TFDOC` blocks manually) and confirm `uv run pre-commit run --all-files` passes.
2. **Terraform plan inventories and unit tests:** Regenerate affected `tests/` inventory files (`uv run tools/plan_summary.py` followed by `uv run yamlfix`) and confirm `uv run pytest tests` passes (pass `-n4` to run 4 parallel workers, as in CI).
3. **Live end-to-end (E2E) verification:** For Terraform, script, or sample-app changes, deploy and verify the updated factory in a fresh GCP test project as an end user would (for bugfixes, optionally compare against unmodified `master`), tear down both stages cleanly, and remove generated Stage 0 files. *(Not required for documentation, skill, or CI-tooling PRs.)*
4. **Repository conventions & agent skills:** Follow this guide, [`AGENTS.md`](./AGENTS.md), and the target factory's `AGENTS.md`. If contributing with an AI coding agent, load the [`genai-factory-contributing`](./.agents/skills/genai-factory-contributing/SKILL.md) skill along with the matching factory and shared skills indexed in [`.agents/skills/README.md`](./.agents/skills/README.md).

## Diagrams

We draw factory diagrams leveraging Google Slides.
You can find the diagrams file [here](https://docs.google.com/presentation/d/1I7-OQ60DD__MtfdUtw_bPkiRADN7NEmVKCl1OxfzTNA). The deck is private and you will need to request access.
When drawing new diagrams you can leverage the [official Google Cloud Icons deck](https://docs.google.com/presentation/d/1fD1AwQo4E9Un6012zyPEb7NvUAGlzF6L-vo5DbUe4NQ).

## Prerequisites

- *[python](https://www.python.org/downloads/)* (3.12+) - Needed by gcloud and the programming language we use to develop the sample apps.
- *[uv](https://docs.astral.sh/uv/getting-started/installation/)* - Python dependency and tool runner for tests, linting, and sample apps.
- *[terraform](https://developer.hashicorp.com/terraform/install)* (or *[OpenTofu](https://opentofu.org/)*) - Infrastructure as Code tool.
- *[tflint](https://github.com/terraform-linters/tflint)* - Terraform linter required by the `terraform_tflint` pre-commit hook.
- *[gcloud](https://cloud.google.com/sdk/docs/install)* - Command line utility to authenticate and interact with Google Cloud.

## Useful Commands

These are some useful commands that you may need during different phases of the development.

### Setup the development environment

```shell
uv sync --all-groups
```

### Manage Python app dependencies with uv

```shell
# Initialize the environment
uv init

# Add dependencies
uv add <dependency>

# Refresh uv.lock after modifying pyproject.toml (required for Docker builds using uv sync --frozen)
uv lock
```

### Generate tfdoc

Never edit `<!-- BEGIN TFDOC -->` tables in READMEs by hand. Variables in `variables.tf` and outputs in `outputs.tf` must be kept in strict alphabetical order with descriptions ending in a period (`.`).

```shell
# Generate tfdoc for cloud-run-single/0-prereqs
uv run tools/tfdoc.py cloud-run-single/0-prereqs
```

### Run linting

We created a pre-commit hook that quickly executes all checks automatically before every commit.
You can install it by using:

```shell
uv run pre-commit install
```

You can also trigger all the checks manually, running:

```shell
uv run pre-commit run --all-files
```

The checks control both format and linting for Terraform, Python and Yaml.
They also check for the presence of copyright headers at the top of each file, misspelled words, missing empty lines at the end of files, broken links, and more.

For a full list of tests, look at the [.pre-commit-config.yaml config file](.pre-commit-config.yaml) or at the [Github linting.yml workflow file](./.github/workflows/linting.yml).

These are some commands people often use to fix linting errors:

```shell
# Terraform formatting
terraform fmt \
  -recursive \
  .

# Python
uv run yapf . \
  --parallel \
  --recursive \
  --in-place \
  --exclude '*/.venv/*'

# Yaml
uv run yamlfix . \
  --exclude "**/templates/**" \
  --exclude "**/.terraform/**" \
  --exclude "**/.venv/**"

# Spelling
uv run codespell . \
  --write-changes
```

### Run tests

We run Terraform tests by leveraging pytest and the [tftest framework](https://pypi.org/project/tftest/).

These Terraform tests verify for each stage in each factory that, given a set of `terraform.tfvars` in input, we get a plan with the expected outputs (meaning, expected number of modules and resources to be created, expected arguments and variables, expected outputs). We call these expected output files inventories.

Run tests by using these commands (CI runs the suite against both Terraform and OpenTofu; see [`.github/workflows/tests.yml`](./.github/workflows/tests.yml)):

```shell
# Run all tests
uv run pytest tests

# Optional: run all tests in parallel across 4 workers (as in CI)
uv run pytest -n4 tests

# Run tests for one factory stage. For example, cloud-run-single/0-prereqs
uv run pytest tests/cloud_run_single/0_prereqs
```

### Tests structure

Tests are defined in the `tests` folder, in the root of this repository.

Each factory has a dedicated test folder under `tests` that needs to be named as the factory.
If the factory name includes dashes (`-`), these need to be substituted with underscores (`_`).
For example, the `agent-runtime` factory has a corresponding `agent_runtime` test folder.

Each factory test folder includes a subfolder for each stage: `0_prereqs` and `1_apps`.
Inside these folders there must be always a `tftest.yaml` file that declares the tests. For example:

```yaml
module: agent-runtime/1-apps
tests:
  simple:
  a2a:
```

Each test needs two files, called as the test:

- A terraform.tfvars file
- An inventory yaml file

### Generate the inventory for a factory module

To generate the inventory (expected output) file for a test, given an input tfvars file, run `plan_summary.py` and format the resulting YAML with `yamlfix` so it passes `yamllint`:

```shell
# Generate the inventory for cloud-run-single/0-prereqs
uv run tools/plan_summary.py cloud-run-single/0-prereqs \
  tests/cloud_run_single/0_prereqs/simple.tfvars \
  > tests/cloud_run_single/0_prereqs/simple.yaml

# Format the generated inventory YAML
uv run yamlfix tests/cloud_run_single/0_prereqs/simple.yaml
```

### Live end-to-end (E2E) verification and teardown

For changes affecting Terraform configurations, Stage 0 templates, helper scripts, or sample applications, validate the changes live in GCP before submitting your PR:

1. Deploy and verify the updated factory end-to-end in a fresh GCP test project as an end user would (`0-prereqs` → `1-apps` → sample app/script execution, plus zero-drift `terraform plan`). For bugfixes or regression checks, comparing unmodified `master` against your branch is recommended to confirm the fix.
2. When running `gcloud` commands with `--impersonate-service-account`, export `CLOUDSDK_BILLING_QUOTA_PROJECT="<service-project-id>"` if your local `gcloud` configuration points to a different quota project.
3. Tear down cleanly: apply `enable_deletion_protection = false` and destroy `1-apps`, then destroy `0-prereqs`. See [`genai-factory-operations-and-teardown`](./.agents/skills/genai-factory-operations-and-teardown/SKILL.md) for common teardown workarounds.
4. Remove all Stage 0 generated and state files (`1-apps/providers.tf`, `1-apps/terraform.auto.tfvars`, `terraform.tfvars`, `.terraform*`, `terraform.tfstate*`) before committing so `git status` and `pytest` stay clean.

### Pull Request conventions

- **Branch naming:** Use `feat/<short-name>` for features and `bug/<short-name>` for bug fixes.
- **PR title:** PRs are squash-merged under the PR title; prefix with the change type and scope (for example, `feat(<factory>): ...`, `fix(<factory>): ...`, or `docs: ...`).
- **PR description:** Keep it concise: summarize what changed (naming key files) and list the verification checks/tests run (including any live E2E results).

## Add new factories

To add a new factory, follow these steps:

- Start by copying an existing factory. [cloud-run-single](cloud-run-single/README.md) is a typical choice. Modify it as needed.
- Update the uv `pyproject.toml` to your needs.
  - Please check the [official documentation](https://docs.astral.sh/uv/getting-started/installation/#standalone-installer) on how to install `uv`.
  - Use the commands from the [section above](#manage-python-app-dependencies-with-uv)
  - You can learn how to use `uv` [here](https://docs.astral.sh/uv/#highlights).
  - Refer to [Dockerfiles](./cloud-run-single/1-apps/apps/chat/Dockerfile) from other applications in this repository to learn how to use `uv` with Docker.
- Create corresponding tests in the `tests` folder.
  - Follow the example of other factories. For example, [this](tests/cloud_run_single/0_prereqs/tftest.yaml) is the test definition for 0-prereqs of the `cloud-run-single` factory. Refer to the test section for more details.
- Document the new factory for both humans and AI coding agents:
  - Update the list of factories in the [main README.md](README.md).
  - Add `<factory>/AGENTS.md` and link it in the Factory Index of [`AGENTS.md`](./AGENTS.md).
  - Add `<factory>/SKILL.md` and link it in [`.agents/skills/README.md`](./.agents/skills/README.md) and [`.agents/skills/genai-factory/SKILL.md`](./.agents/skills/genai-factory/SKILL.md).
