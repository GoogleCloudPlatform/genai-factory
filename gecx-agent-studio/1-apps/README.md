# Gemini Enterprise for Customer Experience (GECX) - CX Agent Studio / Platform and Agent Deployment

This stage is part of the `# Gemini Enterprise for Customer Experience (GECX) - CX Agent Studio` factory.

It is responsible for deploying the components enabling the AI use case, either in the project you created in [0-prereqs](../0-prereqs/README.md) or in an existing project.

It performs the following tasks:

- Deploys the CX Agent Studio application (`google_ces_app`) with Terraform-owned data governance controls: PII redaction (DLP templates), BigQuery conversation export dataset and tables with configurable retention, optional audio recordings bucket, optional CMEK, and an endpoint control policy (`google_ces_security_settings`).
- Creates an unstructured Discovery Engine data store backed by a dedicated knowledge base GCS bucket (`-kb`).
- Publishes a per-app **deployment kit** (`environment.json` and platform-owned toolsets) to the build bucket (`-build`) for deployment with the [CXAS SCRAPI](https://github.com/GoogleCloudPlatform/cxas-scrapi) `cxas` CLI.
- Optionally deploys a sample Cloud Run tool backend (`cloud_run_config.enable`), privately accessible from CX Agent Studio over Service Directory and an Internal Application Load Balancer backed by a private Certificate Authority Service (CAS) CA and Certificate Manager managed certificate.
- Deploys Service Directory endpoints connected to an internal TCP Proxy LB reaching on-premises via hybrid NEGs.

![Architecture Diagram](../diagram.png)

## Prerequisites for agent deployment

Agent deployment uses the [CXAS SCRAPI](https://github.com/GoogleCloudPlatform/cxas-scrapi) `cxas` CLI and [uv](https://docs.astral.sh/uv/getting-started/installation/).

The generated commands run `cxas` on demand with `uvx` (`cxas-scrapi==1.11.0`). If your organization mirrors Python packages and lags behind PyPI, override the pinned version before running the commands:

```shell
export CXAS_SCRAPI_VERSION=1.10.0
```

If you develop agents interactively (`cxas pull`, `cxas lint`, `cxas push`), install the CLI once instead:

```shell
uv tool install "cxas-scrapi==1.11.0"
cxas --help
```

### Authenticate as the automation service account

Deployments run as the automation service account (`iac-rw`), the same one that runs Terraform. The [0-prereqs](../0-prereqs/README.md) stage allows the user running it to impersonate this service account. The generated deployment commands set `CLOUDSDK_BILLING_QUOTA_PROJECT` and obtain an access token automatically unless `CXAS_OAUTH_TOKEN` is already set. To get a token manually (for example, to run `cxas pull`):

```shell
export CLOUDSDK_BILLING_QUOTA_PROJECT="<project id>"
export CXAS_OAUTH_TOKEN="$(gcloud auth print-access-token \
  --impersonate-service-account="iac-rw@<project id>.iam.gserviceaccount.com")"
```

`cxas` and [kb_ingest.py](./scripts/kb_ingest.py) use `CXAS_OAUTH_TOKEN` for API calls (tokens expire after one hour). In CI/CD, authenticate with Workload Identity Federation (for example with `google-github-actions/auth`): SCRAPI picks up the resulting Application Default Credentials automatically. Never use service account keys.

## Deploy the stage

If you created your project(s) through [0-prereqs](../0-prereqs/README.md), you should already see a `providers.tf` and a `terraform.auto.tfvars` file in this folder.

Review the security and compliance settings in [terraform.tfvars.sample](./terraform.tfvars.sample) and copy it to `terraform.tfvars` if you want to customize them.

```shell
terraform init
terraform apply

# Run the generated commands to:
# - Ingest the sample documents into the data store
# - Download the deployment kit, lint, and push the agent to CX Agent Studio
terraform output -raw commands | bash
```

For each app, Terraform publishes a **deployment kit** to the build bucket (see the `deployment_kits` output):

- `environment.json`: environment-specific values applied at import time (data store resource names and toolset Service Directory services/URLs substituted for `$env_var` placeholders, plus Terraform-owned `app.loggingSettings` merged into the staged `app.json`).
- `overlay/`: platform-owned OpenAPI toolsets (private connectivity and TLS trust, including the private CAS CA certificate), copied over the agent export when present.

The generated commands download the kit, assemble the agent from `data/apps/<app id>` plus `overlay/` (when present), merge Terraform-owned `app.loggingSettings` into `app.json`, validate it (`cxas lint --validate-only`), verify that the Terraform-managed app exists (`cxas apps get`), and import it (`cxas push --env-file`). CI/CD pipelines can run the same steps without reading Terraform state.

## Query the agent

After running the generated commands, open the CX Agent Studio console URL printed at the end (or inspect `terraform output apps`) to test the agent.

## Security and compliance baseline

Responsibilities are split between Terraform and the agent export:

| Owner | Settings |
|---|---|
| Terraform (`data_governance_config`, `agents_configs`, `ces_security_settings`) | Logging, PII redaction, conversation retention, BigQuery export and table retention, audio recording, app lock, deletion protection, endpoint control policy |
| Agent export (`data/apps/<app id>`) | Agents, instructions, tools, toolsets, callbacks, guardrails, variables, languages, voice, model settings |

Environment-specific tool and data store references resolve `$env_var` placeholders from `environment.json`, while Terraform-owned `logging_settings` (Cloud/conversation logging, PII redaction, BigQuery export, audio recording, retention, and LLM metrics opt-out) are emitted in `environment.json` and merged into the staged `app.json` before `cxas lint` and `cxas push`. Terraform also tracks `logging_settings` and `locked` on `google_ces_app`, so `terraform plan` detects and reconciles any drift introduced by a console edit.

- **PII redaction** is enabled by default. Templates are created in the location required by CX Agent Studio (`europe` for `eu` apps, `us` for `us` apps), or you can bring your own templates. If a template referenced by an app is deleted or unreadable (`NOT_FOUND` / `PERMISSION_DENIED`), CX Agent Studio logs conversations unredacted.
- **Conversation history** is exported to a BigQuery dataset in the multi-region matching the app (`EU` or `US`). If you bring your own dataset, it must be in the same multi-region and dedicated to the export, otherwise CX Agent Studio silently exports to `<dataset>_<LOCATION>`. Terraform creates the per-app export tables so their partition retention is configurable (`data_governance_config.bigquery_export.retention_days`, 30 days by default). The tables have the primary key that CX Agent Studio uses to replace a turn exported twice instead of duplicating it. While these updates are being applied, BigQuery rejects `DELETE`, `UPDATE`, and `MERGE` statements on the tables.
- **Retention**: conversations are retained for 365 days by default. Set `data_governance_config.conversation_retention_days` to match your retention policy.
- **Endpoint control policy**: by default (`ces_security_settings`), tools can only call the allowed origins (none by default). Tools using Service Directory are not affected. Add the origins of any public API your tools must reach.
- **App lock and deletion protection**: `deletion_policy` defaults to `PREVENT` when `enable_deletion_protection = true`. Note that `cxas push` cannot deploy to locked apps (`agents_configs.<app>.locked = true`): unlock them during deployment or lock only apps not managed by the CLI.

### Customer-managed encryption keys (CMEK)

`data_governance_config.encryption_keys` sets CMEK for buckets, the BigQuery dataset/tables, and Discovery Engine data stores. Keys and IAM grants to the corresponding service agents must be provisioned in advance.

CX Agent Studio data at rest is encrypted with CMEK via the Conversational Insights encryption specification, which is irreversible and must be initialized before any app exists in the project and location. See the [CMEK documentation](https://docs.cloud.google.com/contact-center/insights/docs/cmek) for details.

### Data residency

Apps, data stores, DLP templates, and the BigQuery dataset are created in the multi-region configured by `region_discovery_engine` (`eu` or `us`), while regional resources use `region`. A Terraform `check` warns if they are in different geographies. To keep CLI API traffic in the multi-region, set `CES_API_ENDPOINT` (for example `ces.eu.rep.googleapis.com`).

### Bring your own network

If you use your own host project and Shared VPC, ensure:

- If you run [0-prereqs](../0-prereqs/README.md) with `networking_config.create = false`, set `networking_config.host_project_number` alongside `networking_config.host_project_id`.
- The CX Agent Studio service agent (`service-<project number>@gcp-sa-ces.iam.gserviceaccount.com`) has `roles/servicedirectory.pscAuthorizedService` on the host project.
- The automation service account (`iac-rw`) has `roles/compute.networkUser`, `roles/dns.admin`, and `roles/servicedirectory.networkAttacher` on the host project.
- The Cloud Run service agent has `roles/compute.networkUser` on the subnet used by Cloud Run.
- Your on-premises firewalls allow traffic from the proxy-only subnet range to your on-premises endpoints.

## Observability

This stage monitors the agents and data governance controls as configured in `observability_config`. The `observability` output lists the alert policies, the dashboard URLs, and the reporting views.

### Alerts

| Alert | Fires when | Source |
|---|---|---|
| PII redaction failures (critical) | CX Agent Studio could not de-identify conversation data. If a template is deleted or not readable, conversations are stored unredacted. | DLP Data Access audit logs |
| Governance controls changed outside Terraform (critical) | A principal other than `iac-rw` changes or deletes a DLP template, changes the endpoint control policy, deletes an app, or disables an API the apps depend on. | Admin Activity audit logs |
| App changes outside the deployment pipeline (`out_of_band_changes`, off by default) | A principal other than `iac-rw` changes an app, for example in the console. Recommended in production. | Admin Activity audit logs |
| Session errors | Session requests fail (more than 5 in 5 minutes by default). Client errors such as requests to ended sessions are ignored. | `ces.googleapis.com/responses` log |
| CES API 5xx / 429 errors | CES API calls return 5xx or 429 responses (more than 5 in 5 minutes by default). | `serviceruntime.googleapis.com/api/request_count` |
| Tool errors | Turns have failed tool calls (more than 5 in 5 minutes by default). | `ces.googleapis.com/responses` log |
| LLM fallbacks | Turns trigger an LLM fallback (more than 5 in 10 minutes by default). | `ces.googleapis.com/responses` log |
| Reasoning loop limit reached | Turns hit the maximum reasoning loop limit (more than 5 in 10 minutes by default). | `ces.googleapis.com/responses` log |
| Guardrail trigger spike | Turns trigger a guardrail (more than 10 in 15 minutes by default). | `ces.googleapis.com/responses` log |
| Response latency | The p95 of the latency perceived by users is above 10 seconds over 10 minutes (default). | `ces.googleapis.com/responses` log |
| Quota utilization high | Any CX Agent Studio quota (RunSession LLM tokens, concurrent audio sessions, evaluation LLM tokens, API rate quotas, or apps allocation) exceeds 60% of its limit by default (`quota_utilization_percent`). | PromQL over CES and `serviceruntime` quota metrics |
| Quota exceeded | Requests are rejected by any CX Agent Studio quota (LLM tokens, concurrent audio sessions, evaluation tokens, or API rate/allocation limits). | CX Agent Studio and `serviceruntime` quota metrics |
| Tool backend errors | The sample Cloud Run backend or its load balancer returns 5xx responses. | Cloud Run and load balancer metrics |

Set `observability_config.alerts.notification_emails`, or reference existing channels in `notification_channels`, to be notified. Set a threshold to `null` to disable the corresponding alert.

> [!IMPORTANT]
> CX Agent Studio does not report redaction failures in any other way, and redaction fails open on `NOT_FOUND` / `PERMISSION_DENIED`. The alert relies on the Data Access audit logs (`ADMIN_READ`) of `dlp.googleapis.com`, enabled by [0-prereqs](../0-prereqs/README.md). If you manage the project independently, enable them. The session, tool, LLM fallback, reasoning loop, guardrail, and latency alerts rely on Cloud Logging on the apps (`agents_configs.<app>.enable_cloud_logging`, on by default).

### Dashboards

- **`CX Agent Studio - <name>`**: shows sessions, turns, escalations, response latency perceived by users, guardrail triggers, tool and session errors, CES API 5xx/429 errors, LLM fallbacks, reasoning loop limit breaches, LLM tokens, quota usage, PII redaction calls, and metrics of the sample Cloud Run backend.
- **`CX Agent Studio - <name> - Quotas`**: tracks `% of limit` utilization (with the configured alert threshold line), raw usage vs limit, and quota exceeded events across all CX Agent Studio quota families (RunSession LLM tokens, concurrent Bidi/audio sessions, evaluation LLM tokens, CES API rate quotas, and apps allocation quotas).

### Reporting views

The `<name>_reporting` BigQuery dataset contains views computed from the conversation export for business dashboards (for example Looker Studio) and troubleshooting:

| View | Content |
|---|---|
| `turns` | One row per turn: latency perceived by the user, LLM calls and tokens, tool calls and errors, triggered guardrails, end of session, and escalation. |
| `conversations` | One row per conversation with its outcome: `ESCALATED` (`end_session` with `session_escalated`), `COMPLETED` (other `end_session` calls), or `ABANDONED` (not ended by the agent, including conversations in progress). |
| `daily_kpis` | Daily KPIs per app and channel (UTC days): conversations, containment rate (not escalated), completion, escalation and abandonment rates, average turns and duration, latency percentiles, tool error rate, guardrail triggers, and LLM tokens. |
| `tool_calls` | One row per tool call with its latency and status. |

The views do not expose conversation content, tool arguments, or tool responses. Grant analysts access with `observability_config.reporting.readers`: the views are authorized to read the export dataset, so readers do not need access to raw conversations. Readers also need `roles/bigquery.jobUser` on a project to run queries.

The views read the full conversation export: filter them by date (`create_time`, `start_time`, or `date`), and for large volumes materialize `daily_kpis` with a scheduled query.

## Manage prerequisites independently

The [0-prereqs stage](../0-prereqs/README.md) generates the necessary Terraform input files for this stage. If you manage prerequisites independently (without the [0-prereqs stage](../0-prereqs/README.md)), you'll need to manually set values for your variables in a `terraform.tfvars` file (by following what is defined in [variables.tf](./variables.tf)), and provide a `providers.tf` file.

You can look at the template files ([1](../0-prereqs/templates/providers.tf.tpl), [2](../0-prereqs/templates/terraform.auto.tfvars.tpl)) and the [outputs.tf](../0-prereqs/outputs.tf) of the [0-prereqs](../0-prereqs/README.md) stage for more details about the structure of these files.

Do not edit the `variables-fast.tf` file. It needs to reflect FAST standards and it is used for integrating with FAST only.

### Working with Fabric FAST

This stage is fully compatible with the latest tagged version of [Fabric FAST](https://github.com/GoogleCloudPlatform/cloud-foundation-fabric/tree/master/fast).
You can create your host project and network resources by using your FAST networking stage, and your service project by using your own FAST project factory.
Once you have completed these operations, create your `providers.tf` file and make sure you drop your `auto.tfvars.json` files from FAST inside this folder. Finally, create your `terraform.tfvars` file and reference the keys of the maps imported from FAST.

Do not edit the `variables-fast.tf` file, as it needs to reflect FAST standard variable names.

## Manage agent variants

- A copy of the default agent export is in `data/apps/cx-as-0`.
- You can define additional apps by adding their export under `data/apps/<app id>` and adding the app key to `agents_configs`.
- Map data store tools in `agents_configs.<app id>.data_store_tools` (defaults to `{ kb_data_store = "<app id>" }` when a data store with the same key exists).
- Never commit `environment.json` inside `data/apps/<app id>`: Terraform generates it per environment in the deployment kit.

### Change the model

The sample agent pins its model in `modelSettings.model` of [app.json](./data/apps/cx-as-0/app.json). Always set it: otherwise CX Agent Studio chooses the model, and can change it when a model is retired. To use another [supported model](https://docs.cloud.google.com/gemini-enterprise-cx/cx-agent-studio/agent#model-support), change the value and run the deployment commands again. Before doing so in production, compare answers, latency, and token usage, and check your quotas, which are set per model.

## Pull remote agents

After editing an agent in the CX Agent Studio console, pull it back into a temporary folder and copy the changes into `data/apps/<app id>` (excluding `environment.json` and platform-owned toolsets under `toolsets/`):

```shell
uvx --from cxas-scrapi==1.11.0 cxas pull \
  --app projects/<project id>/locations/<eu|us>/apps/<app id> \
  --target-dir ./build/pulled
```

## Internal load balancer certificate

When `cloud_run_config.enable = true`, Terraform creates a private CA in Certificate Authority Service (`module.cas`) and a Certificate Manager managed certificate (`module.certificate-manager`) for `run.<cloud_run_config.cert_common_name>`. Private keys are generated and rotated automatically by Certificate Manager and are never stored in Git or Terraform state.

The CA certificate is automatically embedded in the `run_example_com` platform toolset inside each app's deployment kit.

> **Upgrading from an older deployment using self-managed certificates:** Remove the old self-managed certificate from Terraform state before applying (`terraform state rm 'module.certificate-manager.google_certificate_manager_certificate.certificates["cx-as-0"]'`), then delete it manually after the apply updates the HTTPS proxy to `cx-as-0-managed`.
<!-- BEGIN TFDOC -->
## Variables

| name | description | type | required | default |
|---|---|:---:|:---:|:---:|
| [networking_config](variables.tf#L234) | The networking configuration. For vpc and subnet, pass full resource IDs or FAST keys such as 'main' (or '$networks:main') and 'main/europe-west1/default' (or '$subnets:main/europe-west1/default') from var.vpc_self_links and var.subnet_self_links. | <code title="object&#40;&#123;&#10;  host_project_number &#61; number&#10;  subnet              &#61; string&#10;  vpc                 &#61; string&#10;&#125;&#41;">object&#40;&#123;&#8230;&#125;&#41;</code> | ✓ |  |
| [prefix](variables.tf#L300) | The unique name prefix to be used for all global unique resources. | <code>string</code> | ✓ |  |
| [project_id](variables.tf#L306) | The id of the project where to create the resources. | <code>string</code> | ✓ |  |
| [service_account_emails](variables.tf#L333) | The service account emails. Each element is the email of the service account or the key of the map var.service_accounts. | <code>map&#40;string&#41;</code> | ✓ |  |
| [agents_configs](variables.tf#L19) | The CX Agent Studio apps configurations, keyed by app id. | <code title="map&#40;object&#40;&#123;&#10;  data_store_tools            &#61; optional&#40;map&#40;string&#41;&#41;&#10;  enable_cloud_logging        &#61; optional&#40;bool, true&#41;&#10;  enable_conversation_logging &#61; optional&#40;bool, true&#41;&#10;  locked              &#61; optional&#40;bool, false&#41;&#10;  speaking_rate       &#61; optional&#40;number&#41;&#10;  supported_languages &#61; optional&#40;list&#40;string&#41;, &#91;&#34;en-US&#34;&#93;&#41;&#10;  timezone            &#61; optional&#40;string, &#34;Europe&#47;Rome&#34;&#41;&#10;  tool_execution_mode &#61; optional&#40;string, &#34;PARALLEL&#34;&#41;&#10;&#125;&#41;&#41;">map&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;</code> |  | <code title="&#123;&#10;  cx-as-0 &#61; &#123;&#125;&#10;&#125;">&#123;&#8230;&#125;</code> |
| [bucket_name](variables.tf#L57) | The name for all GCS buckets added after the prefix. If not specified, var.name is used instead. | <code>string</code> |  | <code>null</code> |
| [ca_pool_name_suffix](variables.tf#L63) | The name suffix of the CA pool issuing the internal load balancer certificate. | <code>string</code> |  | <code>&#34;ca-pool-0&#34;</code> |
| [ces_security_settings](variables.tf#L70) | The CX Agent Studio endpoint control policy: the only origins tools can call directly (tools using Service Directory are not affected). Set to null to leave it unmanaged. This resource cannot be deleted: on destroy it is only removed from the Terraform state. | <code title="object&#40;&#123;&#10;  allowed_origins   &#61; optional&#40;list&#40;string&#41;, &#91;&#93;&#41;&#10;  enforcement_scope &#61; optional&#40;string, &#34;ALWAYS&#34;&#41;&#10;&#125;&#41;">object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [cloud_run_config](variables.tf#L96) | The sample private Cloud Run tool backend configuration. | <code title="object&#40;&#123;&#10;  cert_common_name &#61; optional&#40;string, &#34;example.com&#34;&#41;&#10;  containers &#61; optional&#40;map&#40;any&#41;, &#123;&#10;    ai &#61; &#123;&#10;      image &#61; &#34;us-docker.pkg.dev&#47;cloudrun&#47;container&#47;hello&#34;&#10;      resources &#61; &#123;&#10;        limits &#61; &#123;&#10;          cpu    &#61; &#34;1000m&#34;&#10;          memory &#61; &#34;512Mi&#34;&#10;        &#125;&#10;      &#125;&#10;    &#125;&#10;  &#125;&#41;&#10;  enable                        &#61; optional&#40;bool, true&#41;&#10;  gpu_zonal_redundancy_disabled &#61; optional&#40;bool, null&#41;&#10;  ingress                       &#61; optional&#40;string, &#34;INGRESS_TRAFFIC_INTERNAL_LOAD_BALANCER&#34;&#41;&#10;  max_instance_count            &#61; optional&#40;number, 3&#41;&#10;  min_instance_count            &#61; optional&#40;number, 1&#41;&#10;  node_selector                 &#61; optional&#40;map&#40;string&#41;, null&#41;&#10;  service_directory_namespace &#61; optional&#40;string, &#34;example-com&#34;&#41;&#10;  service_invokers            &#61; optional&#40;list&#40;string&#41;, &#91;&#93;&#41;&#10;  vpc_access_egress           &#61; optional&#40;string, &#34;ALL_TRAFFIC&#34;&#41;&#10;  vpc_access_tags             &#61; optional&#40;list&#40;string&#41;, &#91;&#93;&#41;&#10;&#125;&#41;">object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [data_governance_config](variables.tf#L129) | Security and compliance settings owned by Terraform and enforced on all apps (PII redaction, BigQuery export, retention, optional audio recordings and CMEK). | <code title="object&#40;&#123;&#10;  audio_recording &#61; optional&#40;object&#40;&#123;&#10;    enabled         &#61; optional&#40;bool, false&#41;&#10;    gcs_path_prefix &#61; optional&#40;string&#41;&#10;    retention_days  &#61; optional&#40;number, 30&#41;&#10;  &#125;&#41;, &#123;&#125;&#41;&#10;  bigquery_export &#61; optional&#40;object&#40;&#123;&#10;    enabled &#61; optional&#40;bool, true&#41;&#10;    dataset_id &#61; optional&#40;string&#41;&#10;    retention_days &#61; optional&#40;number, 30&#41;&#10;  &#125;&#41;, &#123;&#125;&#41;&#10;  conversation_retention_days &#61; optional&#40;number&#41;&#10;  encryption_keys &#61; optional&#40;object&#40;&#123;&#10;    bigquery         &#61; optional&#40;string&#41;&#10;    discovery_engine &#61; optional&#40;string&#41;&#10;    storage          &#61; optional&#40;string&#41;&#10;  &#125;&#41;, &#123;&#125;&#41;&#10;  llm_metrics_opted_out &#61; optional&#40;bool, false&#41;&#10;  redaction &#61; optional&#40;object&#40;&#123;&#10;    enabled &#61; optional&#40;bool, true&#41;&#10;    deidentify_template &#61; optional&#40;string&#41;&#10;    inspect_template    &#61; optional&#40;string&#41;&#10;    info_types &#61; optional&#40;list&#40;string&#41;, &#91;&#10;      &#34;CREDIT_CARD_NUMBER&#34;,&#10;      &#34;CREDIT_CARD_TRACK_NUMBER&#34;,&#10;      &#34;DATE_OF_BIRTH&#34;,&#10;      &#34;EMAIL_ADDRESS&#34;,&#10;      &#34;IBAN_CODE&#34;,&#10;      &#34;PASSPORT&#34;,&#10;      &#34;PERSON_NAME&#34;,&#10;      &#34;PHONE_NUMBER&#34;,&#10;      &#34;STREET_ADDRESS&#34;,&#10;      &#34;SWIFT_CODE&#34;,&#10;    &#93;&#41;&#10;    min_likelihood &#61; optional&#40;string, &#34;LIKELY&#34;&#41;&#10;  &#125;&#41;, &#123;&#125;&#41;&#10;&#125;&#41;">object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [datastores_configs](variables.tf#L202) | The CX Agent Studio Datastores configurations. | <code title="map&#40;object&#40;&#123;&#10;  chunk_size                   &#61; optional&#40;number, 500&#41;&#10;  content_config               &#61; optional&#40;string, &#34;CONTENT_REQUIRED&#34;&#41;&#10;  industry_vertical            &#61; optional&#40;string, &#34;GENERIC&#34;&#41;&#10;  schema_path                  &#61; optional&#40;string&#41;&#10;  skip_default_schema_creation &#61; optional&#40;bool, true&#41;&#10;  solution_types               &#61; optional&#40;list&#40;string&#41;, &#91;&#34;SOLUTION_TYPE_CHAT&#34;&#93;&#41;&#10;&#125;&#41;&#41;">map&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;</code> |  | <code title="&#123;&#10;  cx-as-0 &#61; &#123;&#10;    schema_path &#61; &#34;data&#47;datastores&#47;ds-kb&#47;knowledge_base_data_store_schema.json&#34;&#10;  &#125;&#10;&#125;">&#123;&#8230;&#125;</code> |
| [enable_deletion_protection](variables.tf#L220) | Whether deletion protection should be enabled. | <code>bool</code> |  | <code>true</code> |
| [name](variables.tf#L227) | The name of the resources. | <code>string</code> |  | <code>&#34;cx-as-0&#34;</code> |
| [observability_config](variables.tf#L244) | Monitoring of the agents and of the data governance controls: alerts, log-based metrics, a Cloud Monitoring dashboard and BigQuery reporting views. | <code title="object&#40;&#123;&#10;  alerts &#61; optional&#40;object&#40;&#123;&#10;    enabled &#61; optional&#40;bool, true&#41;&#10;    notification_channels &#61; optional&#40;list&#40;string&#41;, &#91;&#93;&#41;&#10;    notification_emails   &#61; optional&#40;list&#40;string&#41;, &#91;&#93;&#41;&#10;    out_of_band_changes &#61; optional&#40;bool, false&#41;&#10;    thresholds &#61; optional&#40;object&#40;&#123;&#10;      api_errors_per_5m             &#61; optional&#40;number, 5&#41;&#10;      backend_5xx_per_5m            &#61; optional&#40;number, 5&#41;&#10;      guardrail_triggers_per_15m    &#61; optional&#40;number, 10&#41;&#10;      llm_fallbacks_per_10m         &#61; optional&#40;number, 5&#41;&#10;      quota_utilization_percent     &#61; optional&#40;number, 60&#41;&#10;      reasoning_loop_limits_per_10m &#61; optional&#40;number, 5&#41;&#10;      session_errors_per_5m         &#61; optional&#40;number, 5&#41;&#10;      tool_errors_per_5m            &#61; optional&#40;number, 5&#41;&#10;      turn_latency_p95_ms           &#61; optional&#40;number, 10000&#41;&#10;    &#125;&#41;, &#123;&#125;&#41;&#10;  &#125;&#41;, &#123;&#125;&#41;&#10;  dashboard &#61; optional&#40;bool, true&#41;&#10;  reporting &#61; optional&#40;object&#40;&#123;&#10;    enabled &#61; optional&#40;bool, true&#41;&#10;    readers &#61; optional&#40;list&#40;string&#41;, &#91;&#93;&#41;&#10;  &#125;&#41;, &#123;&#125;&#41;&#10;&#125;&#41;">object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [region](variables.tf#L312) | The GCP region where to deploy the resources. | <code>string</code> |  | <code>&#34;europe-west1&#34;</code> |
| [region_discovery_engine](variables.tf#L319) | The multi-region where to deploy the data stores and the CX Agent Studio apps. | <code>string</code> |  | <code>&#34;eu&#34;</code> |
| [service_accounts](variables-fast.tf#L20) | The service accounts created for this stage. | <code title="map&#40;object&#40;&#123;&#10;  email     &#61; string&#10;  iam_email &#61; string&#10;  id        &#61; string&#10;&#125;&#41;&#41;">map&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;</code> |  | <code>&#123;&#125;</code> |
| [service_directory_configs](variables.tf#L339) | The service to create in Service Directory (key is the namespace name). | <code title="map&#40;object&#40;&#123;&#10;  cloud_dns_domain &#61; optional&#40;string&#41;&#10;  endpoints &#61; optional&#40;map&#40;object&#40;&#123;&#10;    address   &#61; string&#10;    port      &#61; number&#10;    create_lb &#61; optional&#40;bool, true&#41;&#10;    metadata  &#61; optional&#40;map&#40;string&#41;, &#123;&#125;&#41;&#10;  &#125;&#41;&#41;, &#123;&#125;&#41;&#10;  services &#61; optional&#40;map&#40;object&#40;&#123;&#10;    endpoints        &#61; list&#40;string&#41;&#10;    openapi_spec     &#61; string&#10;    allowed_ca_certs &#61; optional&#40;list&#40;string&#41;&#41;&#10;    metadata         &#61; optional&#40;map&#40;string&#41;, &#123;&#125;&#41;&#10;  &#125;&#41;&#41;, &#123;&#125;&#41;&#10;&#125;&#41;&#41;">map&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;</code> |  | <code title="&#123;&#10;  example-com &#61; &#123;&#10;    cloud_dns_domain &#61; &#34;example.com&#34;&#10;    endpoints &#61; &#123;&#10;      &#34;onprem&#47;onprem-01&#34; &#61; &#123;&#10;        address &#61; &#34;10.0.0.2&#34;&#10;        port    &#61; 443&#10;      &#125;&#10;    &#125;&#10;    services &#61; &#123;&#10;      onprem &#61; &#123;&#10;        endpoints    &#61; &#91;&#34;onprem-01&#34;&#93;&#10;        openapi_spec &#61; &#34;data&#47;onprem&#47;openapi-spec.yaml&#34;&#10;      &#125;&#10;    &#125;&#10;  &#125;&#10;&#125;">&#123;&#8230;&#125;</code> |
| [subnet_self_links](variables-fast.tf#L32) | Shared VPCs subnet IDs. | <code>map&#40;map&#40;string&#41;&#41;</code> |  | <code>&#123;&#125;</code> |
| [vpc_self_links](variables-fast.tf#L40) | Shared VPC name => self link mappings. | <code>map&#40;string&#41;</code> |  | <code>&#123;&#125;</code> |
| [zones](variables.tf#L380) | The three zones in the region in use (suffixes, e.g. b for europe-west1-b). They must exist in var.region. | <code>list&#40;string&#41;</code> |  | <code>&#91;&#34;b&#34;, &#34;c&#34;, &#34;d&#34;&#93;</code> |

## Outputs

| name | description | sensitive |
|---|---|:---:|
| [apps](outputs.tf#L71) | The CX Agent Studio apps. |  |
| [buckets](outputs.tf#L81) | The GCS buckets. |  |
| [commands](outputs.tf#L90) | Run these commands to complete the deployment. |  |
| [data_governance](outputs.tf#L113) | The security and compliance settings enforced on the apps. |  |
| [datastores](outputs.tf#L127) | The data stores resource names. |  |
| [deployment_kits](outputs.tf#L134) | The deployment kits of the apps (environment.json, platform toolsets). |  |
| [observability](outputs.tf#L142) | The monitoring resources: alert policies, dashboards and reporting views. |  |
<!-- END TFDOC -->
