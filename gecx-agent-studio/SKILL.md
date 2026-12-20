---
name: genai-factory-gecx-agent-studio
description: Use when deploying or configuring the genai-factory gecx-agent-studio blueprint (Gemini Enterprise for Customer Experience / CX Agent Studio google_ces_app with Discovery Engine data stores and private Cloud Run or on-prem OpenAPI toolsets over Service Directory and Internal Regional TCP Proxy Load Balancers), or deploying CES agents with CXAS SCRAPI (cxas) and kb_ingest.py.
---

# GenAI Factory - GECX Agent Studio (`gecx-agent-studio`)

## Overview

Deploys a **Gemini Enterprise for Customer Experience (CX Agent Studio / `google_ces_app`)** application ([`gecx-agent-studio`](./README.md)) with **Discovery Engine** knowledge base data stores, Terraform-published per-app **deployment kits**, and private **Cloud Run** and **on-premises** OpenAPI toolsets reached privately over **Service Directory** and **Internal Regional TCP Proxy Load Balancers**.

## When to Use

- Deploying or customizing [`0-prereqs/`](./0-prereqs/README.md) or [`1-apps/`](./1-apps/README.md) in `gecx-agent-studio`.
- Configuring `agents_configs`, `datastores_configs`, or `service_directory_configs`, or running [`1-apps/scripts/kb_ingest.py`](./1-apps/scripts/kb_ingest.py) and the CXAS SCRAPI `cxas` CLI to ingest data stores, validate, and push the CES agent bundle.
- **REQUIRED SUB-SKILL:** Load [`genai-factory-prerequisites-and-fast`](../.agents/skills/genai-factory-prerequisites-and-fast/SKILL.md) for Stage 0 (`0-prereqs`), BYO Shared VPC, and Fabric FAST.
- **REQUIRED SUB-SKILL:** Load [`genai-factory-discovery-engine-and-gecx`](../.agents/skills/genai-factory-discovery-engine-and-gecx/SKILL.md) for `region_discovery_engine` (`eu`/`us`), Service Directory + Internal Regional TCP Proxy LB architecture, and DER CA certificate requirements.
- **REQUIRED SUB-SKILL:** Load [`genai-factory-operations-and-teardown`](../.agents/skills/genai-factory-operations-and-teardown/SKILL.md) for `CLOUDSDK_BILLING_QUOTA_PROJECT`, Serverless VPC IP reservation delays, and clean teardown.
- For contributor test inventory workflows (`plan_summary.py` / `pytest`), see [`AGENTS.md`](./AGENTS.md).

## Quick Reference

| Attribute | Value / Definition |
| :--- | :--- |
| **Projects (`0-prereqs`)** | Service: `gf-gecx-as-0` ([`service-01.yaml`](./0-prereqs/data/projects/service-01.yaml)); Host: `gf-gecx-as-hp-0` ([`host.yaml`](./0-prereqs/data/projects/host.yaml)) |
| **Default Name (`var.name`)** | `cx-as-0` (creates CES app `cx-as-0`, datastore `cx-as-0-ds`, deployment kit under `kits/cx-as-0/`, and private Cloud Run toolset `run_example_com`) |
| **Required SA Keys (`1-apps`)** | `service-01/iac-rw` (Terraform + agent/KB deployment SA), `service-01/gecx-as-0` (Cloud Run toolset runtime SA) |
| **Service Agent IAM** | Service `ces` SA: `servicedirectory.viewer` (service proj) & `servicedirectory.pscAuthorizedService` (host proj); Host `iac-rw`: `compute.networkUser`, `dns.admin`, `servicedirectory.networkAttacher` |
| **Extra `networking_config` Key** | `networking_config.host_project_number` is required in [`1-apps/variables.tf`](./1-apps/variables.tf) alongside `subnet` and `vpc` |

## Core Patterns

### Customize CES Apps, Data Stores & Private Toolsets (`1-apps/terraform.tfvars`)

```hcl
region_discovery_engine = "eu" # Must be "eu" or "us"

agents_configs = {
  cx-as-0 = {
    data_store_tools            = { kb_data_store = "cx-as-0" }
    enable_cloud_logging        = true
    enable_conversation_logging = true
    supported_languages         = ["en-US", "it-IT"]
    timezone                    = "Europe/Rome"
    tool_execution_mode         = "PARALLEL"
  }
}

service_directory_configs = {
  example-com = {
    cloud_dns_domain = "example.com"
    endpoints = {
      "onprem/onprem-01" = { address = "10.0.0.2", port = 443, create_lb = true }
    }
    services = {
      onprem = { endpoints = ["onprem-01"], openapi_spec = "data/onprem/openapi-spec.yaml" }
    }
  }
}
```

### Ingest Data Stores & Push CES Agent (`cxas` CLI + `kb_ingest.py`)

After `terraform apply` in `1-apps/`, run `terraform output -raw commands | bash` ([`1-apps/templates/outputs.sh`](./1-apps/templates/outputs.sh)) to:

1. Set `CLOUDSDK_BILLING_QUOTA_PROJECT` and fetch an impersonated `CXAS_OAUTH_TOKEN` for `iac-rw`.
2. Ingest `data/datastores/ds-kb/` into GCS and Discovery Engine (`uv run scripts/kb_ingest.py`).
3. Download the Terraform-published deployment kit (`environment.json` and `overlay/` platform toolsets) from the build bucket and assemble `./build/<app_id>/agent`.
4. Validate (`cxas lint --env-file ... --validate-only`), verify the app exists (`cxas apps get`), and push (`cxas push --env-file ...`) using `cxas-scrapi==1.11.0` (override via `CXAS_SCRAPI_VERSION` if needed).

## Common Mistakes

| Symptom / Error | Cause | Fix |
| :--- | :--- | :--- |
| Terraform ignores subsequent edits to `google_ces_app` fields | `google_ces_app.gecx_as_app` sets `lifecycle { ignore_changes = [...] }` in [`1-apps/main.tf`](./1-apps/main.tf) by design | Use `cxas push` (or the CX Agent Studio UI + `cxas pull`) to update prompts, guardrails, datastores, and toolsets. |
| CES toolset calls fail TLS validation over Service Directory | `cert.der` is PEM-encoded instead of binary DER, or SAN/CN mismatches `<service_id>.<cert_common_name>` | Provide a binary **DER** certificate in `data/cloud-run/cert.der` whose SAN and `openapi-spec.yaml` `servers:` URL match the toolset hostname. |
| `cxas lint` fails with `S002` on toolset references | Toolset directory/display name contains hyphens instead of underscores, or kit `overlay/` was not copied | Keep platform toolsets in the Terraform deployment kit (`run_example_com`, `onprem_example_com`) and copy `overlay/` before running `cxas lint`. |
| `403 serviceusage.services.use` during `gcloud` impersonation | Local `gcloud` `billing/quota_project` points to another project | Export `CLOUDSDK_BILLING_QUOTA_PROJECT="<service-project-id>"` (done automatically in `outputs.sh`). |
