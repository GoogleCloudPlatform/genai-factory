---
name: genai-factory-gecx-agent-studio
description: Use when deploying or configuring the genai-factory gecx-agent-studio blueprint (Gemini Enterprise for Customer Experience / CX Agent Studio google_ces_app with DLP PII redaction, BigQuery export and KPI reporting views, governance alerts and Cloud Monitoring dashboard, endpoint control, Private CAS TLS, Discovery Engine data stores, and private Cloud Run or on-prem OpenAPI toolsets over Service Directory and Internal Regional TCP Proxy Load Balancers), or deploying CES agents with CXAS SCRAPI (cxas) and kb_ingest.py.
---

# GenAI Factory - GECX Agent Studio (`gecx-agent-studio`)

## Overview

Deploys a **Gemini Enterprise for Customer Experience (CX Agent Studio / `google_ces_app`)** application ([`gecx-agent-studio`](./README.md)) with enterprise **data governance** (DLP PII redaction, BigQuery conversation export with configurable retention, endpoint control policy, optional audio recordings, CMEK, and optional IAM deny policy), **observability and KPI reporting** (log-based metrics, governance/SLO/quota-utilization alerts, Cloud Monitoring operational and Quotas dashboards, and authorized BigQuery KPI views without conversation content), **Discovery Engine** knowledge base data stores, Terraform-published per-app **deployment kits**, and private **Cloud Run** (optional, with Private CAS managed TLS) and **on-premises** OpenAPI toolsets over **Service Directory** and **Internal Regional TCP Proxy Load Balancers**.

## When to Use

- Deploying or customizing [`0-prereqs/`](./0-prereqs/README.md) or [`1-apps/`](./1-apps/README.md) in `gecx-agent-studio`.
- Configuring `agents_configs`, `data_governance_config`, `observability_config`, `ces_security_settings`, `cloud_run_config`, `datastores_configs`, `service_directory_configs`, or `governance_deny_policy`, or running [`1-apps/scripts/kb_ingest.py`](./1-apps/scripts/kb_ingest.py) and the CXAS SCRAPI `cxas` CLI to ingest data stores, validate, and push the CES agent bundle.
- **REQUIRED SUB-SKILL:** Load [`genai-factory-prerequisites-and-fast`](../.agents/skills/genai-factory-prerequisites-and-fast/SKILL.md) for Stage 0 (`0-prereqs`), BYO Shared VPC, and Fabric FAST.
- **REQUIRED SUB-SKILL:** Load [`genai-factory-discovery-engine-and-gecx`](../.agents/skills/genai-factory-discovery-engine-and-gecx/SKILL.md) for `region_discovery_engine` (`eu`/`us`) and Service Directory + Internal Regional TCP Proxy LB architecture.
- **REQUIRED SUB-SKILL:** Load [`genai-factory-operations-and-teardown`](../.agents/skills/genai-factory-operations-and-teardown/SKILL.md) for `CLOUDSDK_BILLING_QUOTA_PROJECT`, Serverless VPC IP reservation delays, and clean teardown.
- For contributor test inventory workflows (`plan_summary.py` / `pytest`), see [`AGENTS.md`](./AGENTS.md).

## Quick Reference

| Attribute | Value / Definition |
| :--- | :--- |
| **Projects (`0-prereqs`)** | Service: `gf-gecx-as-0` ([`service-01.yaml`](./0-prereqs/data/projects/service-01.yaml)); Host: `gf-gecx-as-hp-0` ([`host.yaml`](./0-prereqs/data/projects/host.yaml)) |
| **Default Name (`var.name`)** | `cx-as-0` (creates CES app `cx-as-0`, datastore `cx-as-0-ds`, DLP templates, BigQuery export table, `<name>_reporting` authorized KPI views, Cloud Monitoring alerts & operational/Quotas dashboards, deployment kit under `kits/cx-as-0/`, and private Cloud Run toolset `run_example_com`) |
| **Required SA Keys (`1-apps`)** | `service-01/iac-rw` (Terraform + agent/KB deployment SA), `service-01/gecx-as-0` (Cloud Run toolset runtime SA, `roles/logging.logWriter` only) |
| **Service Agent IAM** | Service `ces` SA: `servicedirectory.viewer` (service proj) & `servicedirectory.pscAuthorizedService` (host proj); Host `iac-rw`: `compute.networkUser`, `dns.admin`, `servicedirectory.networkAttacher` |
| **Extra `networking_config` Key** | `networking_config.host_project_number` is required in [`1-apps/variables.tf`](./1-apps/variables.tf) (and in [`0-prereqs/variables.tf`](./0-prereqs/variables.tf) when `networking_config.create = false`) alongside `subnet` and `vpc` |

## Core Patterns

### Customize CES Apps, Data Governance & Private Toolsets (`1-apps/terraform.tfvars`)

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

ces_security_settings = {
  allowed_origins   = [] # Add public API origins if tools call non-SD endpoints
  enforcement_scope = "ALWAYS"
}

data_governance_config = {
  bigquery_export             = { enabled = true, retention_days = 30 }
  conversation_retention_days = 90
  redaction                   = { enabled = true }
}

cloud_run_config = {
  cert_common_name = "example.com"
  enable           = true # Set false to omit the sample Cloud Run backend & CAS CA
}

observability_config = {
  alerts = {
    notification_emails = ["cx-oncall@example.com"]
    out_of_band_changes = true # Alert on console/non-iac-rw app edits in prod
  }
  reporting = {
    readers = ["group:cx-analysts@example.com"] # Authorized KPI views only
  }
}
```

### Ingest Data Stores & Push CES Agent (`cxas` CLI + `kb_ingest.py`)

After `terraform apply` in `1-apps/`, run `terraform output -raw commands | bash` ([`1-apps/templates/outputs.sh`](./1-apps/templates/outputs.sh)) to:

1. Set `CLOUDSDK_BILLING_QUOTA_PROJECT` and fetch an impersonated `CXAS_OAUTH_TOKEN` for `iac-rw`.
2. Ingest `data/datastores/ds-kb/` into the dedicated `-kb` bucket and Discovery Engine (`uv run scripts/kb_ingest.py`).
3. Download the Terraform-published deployment kit (`environment.json` and optional `overlay/` platform toolsets with the Private CAS CA cert) from the `-build` bucket, assemble `./build/<app_id>/agent`, and merge Terraform-owned `app.loggingSettings` from `environment.json` into `./build/<app_id>/agent/app.json`.
4. Validate (`cxas lint --env-file ... --validate-only`), verify the app exists (`cxas apps get`), and push (`cxas push --env-file ...`) using `cxas-scrapi==1.11.0` (override via `CXAS_SCRAPI_VERSION` if needed).

## Common Mistakes

| Symptom / Error | Cause | Fix |
| :--- | :--- | :--- |
| Terraform ignores subsequent edits to `google_ces_app` fields | `google_ces_app.gecx_as_app` ignores conversational fields in [`1-apps/main.tf`](./1-apps/main.tf) by design (while Terraform still owns `logging_settings` and `locked`) | Use `cxas push` (or the CX Agent Studio UI + `cxas pull`) for prompts, guardrails, datastores, and toolsets; run `terraform plan` to catch `logging_settings` drift. |
| Public API tool calls are blocked after apply | `ces_security_settings` defaults to `enforcement_scope = "ALWAYS"` with `allowed_origins = []` | Add required public origins (`https://host[:port]`) to `ces_security_settings.allowed_origins` (Service Directory tools are unaffected). |
| `cxas push` fails on a locked app | `agents_configs.<app>.locked = true` blocks CLI imports | Unlock the app before running `cxas push`, or only lock apps not deployed through the CLI. |
| BigQuery export goes to `<dataset>_<LOCATION>` | BYO dataset location does not match `EU`/`US` from `region_discovery_engine` | Ensure the BigQuery dataset is in `EU` (for `eu` apps) or `US` (for `us` apps). |
| `cxas lint` fails with `S002` or `S011` on toolset references | Toolset directory/display name contains hyphens instead of underscores, kit `overlay/` was not copied, or `cloud_run_config.enable=false` / omitted `service_directory_configs` left dangling references in `cx-as-0` | Keep platform toolsets in the Terraform deployment kit (`run_example_com`, `onprem_example_com`), copy `overlay/` when present, and remove disabled toolsets from `data/apps/cx-as-0/agents/root_agent/root_agent.json` & `instruction.txt`. |
| `403 serviceusage.services.use` during `gcloud` impersonation | Local `gcloud` `billing/quota_project` points to another project | Export `CLOUDSDK_BILLING_QUOTA_PROJECT="<service-project-id>"` (done automatically in `outputs.sh`). |
| PII redaction failure alert never fires | `dlp.googleapis.com` `ADMIN_READ` Data Access audit logs are disabled on a BYO project | Enable `ADMIN_READ` Data Access audit logs on `dlp.googleapis.com` (configured automatically in `0-prereqs`). |
| Reporting view readers get permission denied running BigQuery queries | `observability_config.reporting.readers` grants `roles/bigquery.dataViewer` on the reporting dataset only | Also grant `roles/bigquery.jobUser` on a project so analysts can execute queries. |
