# `gecx-agent-studio` Factory Guide

## Overview & Architecture

The `gecx-agent-studio` factory deploys a **Gemini Enterprise for Customer Experience (GECX) - CX Agent Studio** application (`google_ces_app`) backed by Discovery Engine data stores and private tools reachable over Service Directory and internal load balancers.

- **`0-prereqs`** ([`0-prereqs/README.md`](./0-prereqs/README.md)):
  - Service project (`0-prereqs/data/projects/service-01.yaml`) and optional Shared VPC host project (`0-prereqs/data/projects/host.yaml`).
  - VPC, subnet, proxy-only subnet (for internal TCP proxy load balancer), Private Google Access, and Cloud DNS response policies (`0-prereqs/networking.tf`).
  - Stage 1 automation service account (`iac-rw`), Cloud Run runtime SA, and CX Agent Studio service agent permissions.
- **`1-apps`** ([`1-apps/README.md`](./1-apps/README.md)):
  - **Discovery Engine Data Store & GCS Bucket** ([`1-apps/main.tf`](./1-apps/main.tf)): Unstructured data store backed by GCS documents ([`1-apps/data/datastores/`](./1-apps/data/datastores)).
  - **CX Agent Studio App & Deployment Kits** ([`1-apps/main.tf`](./1-apps/main.tf), [`1-apps/deployment-kit.tf`](./1-apps/deployment-kit.tf)): Creates `google_ces_app` and publishes per-app deployment kits (`environment.json` and `overlay/` platform toolsets) to the build bucket.
  - **Private Cloud Run Toolset** ([`1-apps/cloud-run.tf`](./1-apps/cloud-run.tf), [`1-apps/cloud-run-lb.tf`](./1-apps/cloud-run-lb.tf)): Internal Cloud Run service fronted by an Internal Application Load Balancer and registered in Service Directory.
  - **On-Premises Private Access** ([`1-apps/private-network-access.tf`](./1-apps/private-network-access.tf)): Service Directory namespace, Cloud DNS zone, and Internal TCP Proxy Load Balancer with hybrid NEGs.
  - **Agent Deployment & KB Ingestion** ([`1-apps/scripts/kb_ingest.py`](./1-apps/scripts/kb_ingest.py), [`1-apps/data/apps/`](./1-apps/data/apps), [`1-apps/templates/outputs.sh`](./1-apps/templates/outputs.sh)): Ingests Markdown documents into Discovery Engine and deploys agents via the CXAS SCRAPI `cxas` CLI (`cxas lint`, `cxas apps get`, `cxas push --env-file`).

## Key Files & Test Cases

- **Stage 0 (`0-prereqs`)**:
  - [`0-prereqs/data/projects/service-01.yaml`](./0-prereqs/data/projects/service-01.yaml)
  - [`0-prereqs/data/projects/host.yaml`](./0-prereqs/data/projects/host.yaml)
  - [`0-prereqs/networking.tf`](./0-prereqs/networking.tf)
- **Stage 1 (`1-apps`)**:
  - [`1-apps/main.tf`](./1-apps/main.tf), [`1-apps/deployment-kit.tf`](./1-apps/deployment-kit.tf), [`1-apps/cloud-run.tf`](./1-apps/cloud-run.tf), [`1-apps/cloud-run-lb.tf`](./1-apps/cloud-run-lb.tf), [`1-apps/private-network-access.tf`](./1-apps/private-network-access.tf), [`1-apps/variables.tf`](./1-apps/variables.tf), [`1-apps/outputs.tf`](./1-apps/outputs.tf)
  - Agent data & helper scripts: [`1-apps/data/`](./1-apps/data), [`1-apps/scripts/kb_ingest.py`](./1-apps/scripts/kb_ingest.py), [`1-apps/templates/outputs.sh`](./1-apps/templates/outputs.sh)
- **Tests** ([`tests/gecx_agent_studio/`](../tests/gecx_agent_studio)):
  - `0_prereqs`: `simple`, `no_host_prj`
  - `1_apps`: `simple`
  - Python unit tests: [`test_kb_ingest.py`](../tests/gecx_agent_studio/test_kb_ingest.py), [`test_sample_agent.py`](../tests/gecx_agent_studio/test_sample_agent.py)

## Testing & Inventory Regeneration

```shell
# Run all gecx-agent-studio tests (Terraform plans + Python unit tests)
uv run pytest tests/gecx_agent_studio

# Regenerate 0-prereqs inventories
for t in simple no_host_prj; do
  uv run tools/plan_summary.py gecx-agent-studio/0-prereqs \
    tests/gecx_agent_studio/0_prereqs/${t}.tfvars \
    > tests/gecx_agent_studio/0_prereqs/${t}.yaml
done

# Regenerate 1-apps inventory
uv run tools/plan_summary.py gecx-agent-studio/1-apps \
  tests/gecx_agent_studio/1_apps/simple.tfvars \
  > tests/gecx_agent_studio/1_apps/simple.yaml

# Format regenerated YAML files
uv run yamlfix tests/gecx_agent_studio
```

## Factory-Specific Learnings & Gotchas

- **Private Toolset Access via Service Directory & Internal TCP Proxy LB:**
  - CX Agent Studio reaches private VPC backends through Service Directory private network access, fronted here by an **Internal Application Load Balancer** (Cloud Run serverless NEG, in [`1-apps/cloud-run-lb.tf`](./1-apps/cloud-run-lb.tf)) and **Internal TCP Proxy Load Balancers** (hybrid NEGs to on-premises, in [`1-apps/private-network-access.tf`](./1-apps/private-network-access.tf)), which need a `REGIONAL_MANAGED_PROXY` subnet in `0-prereqs/networking.tf`.
  - The CX Agent Studio service agent (`service-<project_number>@gcp-sa-ces.iam.gserviceaccount.com`) requires `roles/servicedirectory.viewer` on the service project and `roles/servicedirectory.pscAuthorizedService` on the host project.
- **Agent Imports (`cxas push`, CXAS SCRAPI):**
  - Environment-specific values (`DataStore.name`, `ServiceDirectoryConfig.service`, OpenAPI server URL) use `$env_var` placeholders resolved from the deployment kit `environment.json`. Never commit `environment.json` inside `data/apps/<app id>`.
  - `TlsConfig.ca_certs` is not an `$env_var`-portable field, so platform-owned toolsets are published in the kit's `overlay/` directory and copied over the agent export before pushing.
  - Toolset names use underscores (`run_example_com`, `onprem_example_com`) so `cxas lint` rule `S002` matches `{@TOOL: <toolset>_<operationId>}` references cleanly.
  - `cxas push --to <resource name>` does not verify app existence beforehand and `importApp` silently creates a new unmanaged app if missing, so `outputs.sh` runs `cxas apps get` first.
  - `fileexists()` fails on long strings such as base64-encoded certificates: use `try(filebase64(x), x)`.
  - `CLOUDSDK_BILLING_QUOTA_PROJECT` is exported in `outputs.sh` so impersonated `gcloud` calls succeed even when the developer's local `gcloud` points to another quota project.
