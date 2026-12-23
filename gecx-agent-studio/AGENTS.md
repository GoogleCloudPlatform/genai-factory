# `gecx-agent-studio` Factory Guide

## Overview & Architecture

The `gecx-agent-studio` factory deploys a **Gemini Enterprise for Customer Experience (GECX) - CX Agent Studio** application (`google_ces_app`) with enterprise data governance controls, Discovery Engine data stores, and private tools reachable over Service Directory and internal load balancers.

- **`0-prereqs`** ([`0-prereqs/README.md`](./0-prereqs/README.md)):
  - Service project (`0-prereqs/data/projects/service-01.yaml`) and optional Shared VPC host project (`0-prereqs/data/projects/host.yaml`).
  - VPC, subnet, proxy-only subnet (for internal TCP proxy load balancer), Private Google Access, and Cloud DNS response policies (`0-prereqs/networking.tf`).
  - Stage 1 automation service account (`iac-rw`), least-privilege Cloud Run runtime SA (`roles/logging.logWriter` only), CX Agent Studio service agent permissions, DLP/CES `ADMIN_READ` Data Access audit logs, optional governance IAM deny policy (`governance_deny_policy`), and versioned/PAP-enforced state bucket.
- **`1-apps`** ([`1-apps/README.md`](./1-apps/README.md)):
  - **Discovery Engine Data Store & GCS Buckets** ([`1-apps/main.tf`](./1-apps/main.tf)): Unstructured data store backed by a dedicated `-kb` GCS bucket ([`1-apps/data/datastores/`](./1-apps/data/datastores)) and a `-build` bucket for deployment kits.
  - **Data Governance** ([`1-apps/data-governance.tf`](./1-apps/data-governance.tf), [`1-apps/main.tf`](./1-apps/main.tf)): DLP inspect/de-identify templates for PII redaction, BigQuery export dataset and per-app tables with configurable partition retention ([`1-apps/data/bigquery/conversations-schema.json`](./1-apps/data/bigquery/conversations-schema.json)), optional audio recordings bucket, optional CMEK, endpoint control policy (`google_ces_security_settings`), and Terraform-owned `logging_settings`.
  - **Observability & KPI Reporting** ([`1-apps/observability.tf`](./1-apps/observability.tf), [`1-apps/reporting.tf`](./1-apps/reporting.tf), [`1-apps/templates/reporting/`](./1-apps/templates/reporting)): Log-based metrics, alerts (including critical DLP redaction failure, governance-change, and > 60% CES quota utilization PromQL alerts), Cloud Monitoring operational and Quotas dashboards, and authorized BigQuery KPI views (`turns`, `conversations`, `daily_kpis`, `tool_calls`) that exclude conversation content.
  - **CX Agent Studio App & Deployment Kits** ([`1-apps/main.tf`](./1-apps/main.tf), [`1-apps/deployment-kit.tf`](./1-apps/deployment-kit.tf)): Creates `google_ces_app` and publishes per-app deployment kits (`environment.json` and `overlay/` platform toolsets) to the build bucket.
  - **Private Cloud Run Toolset (optional)** ([`1-apps/cloud-run.tf`](./1-apps/cloud-run.tf), [`1-apps/cloud-run-lb.tf`](./1-apps/cloud-run-lb.tf)): Internal Cloud Run service fronted by an Internal Application Load Balancer with a Private CAS CA + Certificate Manager managed certificate, registered in Service Directory.
  - **On-Premises Private Access** ([`1-apps/private-network-access.tf`](./1-apps/private-network-access.tf)): Service Directory namespace, Cloud DNS zone, and Internal TCP Proxy Load Balancer with hybrid NEGs.
  - **Agent Deployment & KB Ingestion** ([`1-apps/scripts/kb_ingest.py`](./1-apps/scripts/kb_ingest.py), [`1-apps/data/apps/`](./1-apps/data/apps), [`1-apps/templates/outputs.sh`](./1-apps/templates/outputs.sh)): Ingests Markdown documents into Discovery Engine and deploys agents via the CXAS SCRAPI `cxas` CLI (`cxas lint`, `cxas apps get`, `cxas push --env-file`).

## Key Files & Test Cases

- **Stage 0 (`0-prereqs`)**:
  - [`0-prereqs/data/projects/service-01.yaml`](./0-prereqs/data/projects/service-01.yaml)
  - [`0-prereqs/data/projects/host.yaml`](./0-prereqs/data/projects/host.yaml)
  - [`0-prereqs/networking.tf`](./0-prereqs/networking.tf)
- **Stage 1 (`1-apps`)**:
  - [`1-apps/main.tf`](./1-apps/main.tf), [`1-apps/data-governance.tf`](./1-apps/data-governance.tf), [`1-apps/observability.tf`](./1-apps/observability.tf), [`1-apps/reporting.tf`](./1-apps/reporting.tf), [`1-apps/deployment-kit.tf`](./1-apps/deployment-kit.tf), [`1-apps/cloud-run.tf`](./1-apps/cloud-run.tf), [`1-apps/cloud-run-lb.tf`](./1-apps/cloud-run-lb.tf), [`1-apps/private-network-access.tf`](./1-apps/private-network-access.tf), [`1-apps/variables.tf`](./1-apps/variables.tf), [`1-apps/outputs.tf`](./1-apps/outputs.tf)
  - Agent data, SQL views & helper scripts: [`1-apps/data/`](./1-apps/data), [`1-apps/scripts/kb_ingest.py`](./1-apps/scripts/kb_ingest.py), [`1-apps/templates/outputs.sh`](./1-apps/templates/outputs.sh), [`1-apps/templates/reporting/`](./1-apps/templates/reporting)
- **Tests** ([`tests/gecx_agent_studio/`](../tests/gecx_agent_studio)):
  - `0_prereqs`: `simple`, `no_host_prj`
  - `1_apps`: `simple`, `enterprise`
  - Python unit tests: [`test_deployment_kit.py`](../tests/gecx_agent_studio/test_deployment_kit.py), [`test_kb_ingest.py`](../tests/gecx_agent_studio/test_kb_ingest.py), [`test_packaged_agent_lint.py`](../tests/gecx_agent_studio/test_packaged_agent_lint.py) (runs `outputs.sh` and `cxas lint` on the packaged sample agent), [`test_sample_agent.py`](../tests/gecx_agent_studio/test_sample_agent.py)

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

# Regenerate 1-apps inventories
for t in simple enterprise; do
  uv run tools/plan_summary.py gecx-agent-studio/1-apps \
    tests/gecx_agent_studio/1_apps/${t}.tfvars \
    > tests/gecx_agent_studio/1_apps/${t}.yaml
done

# Format regenerated YAML files
uv run yamlfix tests/gecx_agent_studio
```

## Factory-Specific Learnings & Gotchas

- **Private Toolset Access via Service Directory & Internal TCP Proxy LB:**
  - CX Agent Studio reaches private VPC backends through Service Directory private network access, fronted here by an **Internal Application Load Balancer** (Cloud Run serverless NEG, in [`1-apps/cloud-run-lb.tf`](./1-apps/cloud-run-lb.tf)) and **Internal TCP Proxy Load Balancers** (hybrid NEGs to on-premises, in [`1-apps/private-network-access.tf`](./1-apps/private-network-access.tf)), which need a `REGIONAL_MANAGED_PROXY` subnet in `0-prereqs/networking.tf`.
  - Ingress firewall rules for the Service Directory range (`35.199.192.0/19`) are only needed for VM or passthrough Network Load Balancer endpoints, not for Envoy-based load balancers.
  - The CX Agent Studio service agent (`service-<project_number>@gcp-sa-ces.iam.gserviceaccount.com`) requires `roles/servicedirectory.viewer` on the service project and `roles/servicedirectory.pscAuthorizedService` on the host project. Its service agent role already covers same-project Cloud Run invocation, DLP template usage, BigQuery export, GCS audio recordings, and data store search (do not re-grant these).
- **Data Governance (`1-apps/data-governance.tf`):**
  - DLP templates must be in `europe` for `eu` apps, and in the same location as the app otherwise. Redaction **fails open** (stores conversation history, logs, and BigQuery rows unredacted) if a template is deleted or unreadable (`NOT_FOUND` / `PERMISSION_DENIED`).
  - The BigQuery export dataset must be in `EU` / `US` matching the app location, otherwise CX Agent Studio silently exports to `<dataset>_<LOCATION>`.
  - CX Agent Studio creates missing export tables (table id = app id) with a fixed 30-day partition expiration, and only adds new columns and a primary key to existing ones. Terraform-created tables must match top-level column types and modes exactly (legacy `INTEGER` / `RECORD` names in [`1-apps/data/bigquery/conversations-schema.json`](./1-apps/data/bigquery/conversations-schema.json)), or CX Agent Studio silently drops rows. They also need the exact primary key it expects (`project_id`, `conversation_id`, `turn_index`), or turns can be duplicated. Don't set `max_staleness`: BigQuery doesn't return it for these tables, which causes permanent plan drift.
  - `google_ces_security_settings` is `google-beta` only (v1beta API), one per project and location, and cannot be deleted (destroy only removes it from Terraform state).
  - `metric_analysis_settings` must be rendered dynamically only when `llm_metrics_opted_out = true` because CX Agent Studio omits the default `false` value (which would otherwise cause permanent plan drift).
- **Agent Imports (`cxas push`, CXAS SCRAPI):**
  - Environment-specific tool and data store references (`DataStore.name`, `ServiceDirectoryConfig.service`, OpenAPI server URL) use `$env_var` placeholders resolved from `environment.json`. Terraform-owned `loggingSettings` (`RedactionConfig`, `BigQueryExportSettings`, `AudioRecordingConfig`, `CloudLoggingSettings`, `ConversationLoggingSettings`, `MetricAnalysisSettings`) are emitted in `environment.json` and merged into `./build/<app_id>/agent/app.json` in `templates/outputs.sh` (rather than hardcoded in `data/apps/<app id>/app.json`) so disabled features or custom retention/audio/metrics opt-out settings never fail import or drift on `cxas push`. Never commit `environment.json` inside `data/apps/<app id>`.
  - `TlsConfig.ca_certs` is not an `$env_var`-portable field, so platform-owned toolsets (with the private CAS CA certificate) are published in the kit's `overlay/` directory and copied over the agent export before pushing.
  - Toolset names use underscores (`run_example_com`, `onprem_example_com`) so `cxas lint` rule `S002` matches `{@TOOL: <toolset>_<operationId>}` references cleanly.
  - `cxas push --to <resource name>` does not verify app existence beforehand and `importApp` silently creates a new unmanaged app if missing, so `outputs.sh` runs `cxas apps get` first.
  - `CLOUDSDK_BILLING_QUOTA_PROJECT` is exported in `outputs.sh` so impersonated `gcloud` calls succeed even when the developer's local `gcloud` points to another quota project.
- **Upgrades:**
  - The `moved` blocks in `1-apps/cloud-run.tf` and `1-apps/cloud-run-lb.tf` upgrade existing deployments in place when `cloud_run_config.enable` is `true`. Remove any legacy self-managed certificate from Terraform state before applying so Terraform does not try to delete it while still attached to the HTTPS proxy.
  - `fileexists()` fails on long strings such as base64-encoded certificates: use `try(filebase64(x), x)`.
