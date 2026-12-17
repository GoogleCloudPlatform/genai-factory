# Gemini Enterprise & Agent Platform (`ge-agent-platform`) — Agent Instructions

For repository-wide conventions, Terraform style rules, and cross-cutting learnings, see the root [`AGENTS.md`](../AGENTS.md).

## Overview & Architecture

The `ge-agent-platform` factory provisions an enterprise-ready **Gemini Enterprise** and **Agent Platform** foundation on Google Cloud:

- **`0-prereqs`** ([`0-prereqs/README.md`](./0-prereqs/README.md)):
  - Service project (`0-prereqs/data/projects/service-01.yaml`) and optional Shared VPC host project (`0-prereqs/data/projects/host.yaml`).
  - VPC, subnet, Private Service Connect (PSC), Private Google Access, Cloud DNS response policies, and regional PSC endpoints (`0-prereqs/networking.tf`).
  - Stage 1 RW/RO automation service accounts, application service accounts, and Discovery Engine / Vertex AI / IAM v3 / Secret Manager permissions.
- **`1-apps`** ([`1-apps/README.md`](./1-apps/README.md)):
  - **Location-Level Singletons** ([`1-apps/gemini-enterprise.tf`](./1-apps/gemini-enterprise.tf)): `google_discovery_engine_acl_config.default`, `google_discovery_engine_cmek_config.default`, and `google_discovery_engine_user_store.default` (`default_user_store`), ordered before stores, engines, and connectors.
  - **Gemini Enterprise App, Assistant, Widget & IAM** ([`1-apps/gemini-enterprise-apps.tf`](./1-apps/gemini-enterprise-apps.tf)): `google_discovery_engine_search_engine` (`APP_TYPE_INTRANET`), opt-in `google_discovery_engine_assistant` (`default_assistant`, `ABANDON`), `google_discovery_engine_widget_config`, conditional `NO_CONTENT` companion store (`google_discovery_engine_data_store.companion`, created only when an app has exactly 1 attached store), per-app Egress Agent Gateway binding (`egress_agent_gateway = ""` opts out), and Fabric-style app IAM (`iam`, `iam_by_principals`, `iam_bindings`, `iam_bindings_additive`) + project-level `agentspaceRestrictedUser` and Antigravity grants.
  - **Native Data Stores, Schemas & SaaS/MCP Data Connectors** ([`1-apps/gemini-enterprise-ds.tf`](./1-apps/gemini-enterprise-ds.tf)):
    - Native GCP data stores (`google_discovery_engine_data_store.default`) and optional custom JSON schemas (`google_discovery_engine_schema.default`).
    - 3rd-party SaaS data connectors (`google_discovery_engine_data_connector.default`, e.g., Jira, Confluence, SharePoint, Outlook, OneDrive, Teams, ServiceNow).
    - Custom MCP data connectors (`google_discovery_engine_data_connector.mcp`) derived from `var.agent_registry_services` (`type = "mcp_server"` with `agent_gateway_app_ids`), patched with OAuth 2.0 and Egress Agent Gateway config via `terraform_data.mcp_agent_gateway_patch`.
  - **Agent Registry & Custom MCP Servers** ([`1-apps/agent-registry.tf`](./1-apps/agent-registry.tf)):
    - Service Directory namespace, endpoints, and services backing custom MCP servers (`var.custom_mcp_servers`), patched with `agentregistry.googleapis.com/actionConfig` via `local-exec`.
    - Discovery of `agentregistry-0000...` principal IDs for agents (`var.agents`) and MCP servers (`var.mcp_servers`) via Cloud Asset Inventory (`data.google_cloud_asset_search_all_resources`).
  - **Model Armor & Agent Gateways** ([`1-apps/agent-gateway-model-armor.tf`](./1-apps/agent-gateway-model-armor.tf)):
    - Regional Model Armor templates (`google_model_armor_template.default`) patched with `modalities` and `dataResidencyCompliant` metadata.
    - Agent Gateways (`var.agent_gateways`) enforcing Model Armor policies on target agents and MCP servers.
  - **Unified Access Policies (IAM v3)** ([`1-apps/agent-gateway.tf`](./1-apps/agent-gateway.tf)):
    - `google_iam_access_policy` and `google_iam_Organizations_policy_binding` / project policy bindings governing agent-to-agent and agent-to-MCP access via `principalSet://.../attribute.agent_registry_id/<agentregistry-id>`.

## Key Files & Test Cases

- **Stage 0 (`0-prereqs`)**:
  - [`0-prereqs/data/projects/service-01.yaml`](./0-prereqs/data/projects/service-01.yaml)
  - [`0-prereqs/data/projects/host.yaml`](./0-prereqs/data/projects/host.yaml)
  - [`0-prereqs/networking.tf`](./0-prereqs/networking.tf)
  - [`0-prereqs/custom-domains.tf`](./0-prereqs/custom-domains.tf)
- **Stage 1 (`1-apps`)**:
  - [`1-apps/variables.tf`](./1-apps/variables.tf) & [`1-apps/variables-fast.tf`](./1-apps/variables-fast.tf)
  - [`1-apps/gemini-enterprise.tf`](./1-apps/gemini-enterprise.tf)
  - [`1-apps/gemini-enterprise-apps.tf`](./1-apps/gemini-enterprise-apps.tf)
  - [`1-apps/gemini-enterprise-ds.tf`](./1-apps/gemini-enterprise-ds.tf)
  - [`1-apps/agent-registry.tf`](./1-apps/agent-registry.tf)
  - [`1-apps/agent-gateway.tf`](./1-apps/agent-gateway.tf)
  - [`1-apps/agent-gateway-model-armor.tf`](./1-apps/agent-gateway-model-armor.tf)
  - [`1-apps/lb-ext.tf`](./1-apps/lb-ext.tf), [`1-apps/lb-int.tf`](./1-apps/lb-int.tf) & [`1-apps/lb-int-cert.tf`](./1-apps/lb-int-cert.tf)
  - [`1-apps/outputs.tf`](./1-apps/outputs.tf)
  - [`1-apps/ge-license/`](./1-apps/ge-license/README.md) (`gemini-common.sh`, `gemini-license-sync.sh`, `gemini-helpers.sh`, `Dockerfile`, `entrypoint.sh`, `config.json.example`)
- **Tests** ([`tests/ge_agent_platform/`](../tests/ge_agent_platform)):
  - `0_prereqs`: `simple`, `no_host_prj`, `custom_domains`
  - `1_apps`: `simple`, `gemini_enterprise`, `gemini_enterprise_global`, `iam`, `model_armor`, `custom_domains`, `custom_domains_existing_ip_fast`

## Testing & Inventory Regeneration

```shell
# Run all ge-agent-platform tests
uv run pytest tests/ge_agent_platform

# Regenerate 0-prereqs inventories
for t in simple no_host_prj custom_domains; do
  uv run tools/plan_summary.py ge-agent-platform/0-prereqs \
    tests/ge_agent_platform/0_prereqs/${t}.tfvars \
    > tests/ge_agent_platform/0_prereqs/${t}.yaml
done

# Regenerate 1-apps inventories
for t in simple gemini_enterprise gemini_enterprise_global iam model_armor custom_domains custom_domains_existing_ip_fast; do
  uv run tools/plan_summary.py ge-agent-platform/1-apps \
    tests/ge_agent_platform/1_apps/${t}.tfvars \
    > tests/ge_agent_platform/1_apps/${t}.yaml
done

# Format regenerated YAML files
uv run yamlfix tests/ge_agent_platform
```

## Factory-Specific Learnings & Gotchas

### 1. Opt-In `default_assistant` Import Workflow

- `gemini_enterprise_apps[*].assistant` defaults to `null` (opt-in), so apps without an `assistant` block deploy cleanly in a single `terraform apply`.
- Creating a `google_discovery_engine_search_engine` with `APP_TYPE_INTRANET` automatically provisions a `default_assistant` resource on the backend.
- When you enable `assistant = { ... }` on an app, import its `default_assistant` first to avoid `409 AlreadyExists`:
  1. `terraform apply` (with `assistant` omitted, or `-target=google_discovery_engine_search_engine.default`)
  2. `terraform import 'google_discovery_engine_assistant.default["<app_key>"]' projects/<project_id>/locations/<location>/collections/default_collection/engines/<engine_id>/assistants/default_assistant`
  3. Add `assistant = { ... }` and run `terraform apply`

### 2. Decoupled Search Engine `data_store_ids` & Single-Data-Store Companion Workaround

- **Decoupled Attachment (`terraform_data.app_data_stores`):**
  - Do **not** set `data_store_ids` directly on `google_discovery_engine_search_engine.default` (leave `data_store_ids = []` and ignore it in `lifecycle.ignore_changes`).
  - If `data_store_ids` is set on the engine resource, Terraform embeds data store and connector dependencies into the engine's dependency graph, preventing targeted destruction of a connector (`terraform destroy -target='google_discovery_engine_data_connector.default["..."]'`) and causing `400 FAILED_PRECONDITION: DataStore ... is still associated with Engines` when removing a data store or connector.
  - Instead, `terraform_data.app_data_stores` manages engine `dataStoreIds` via a REST `PATCH` (`?updateMask=dataStoreIds`) on create/update and detaches all data stores (`{"dataStoreIds": []}`) via a `when = destroy` provisioner before any underlying data store or connector is deleted.
- **Discovery Engine Single-Data-Store Constraint (`0` or `>= 2`):**
  - The Discovery Engine `UpdateEngine` API rejects `PATCH` requests that set `dataStoreIds` to a list of length `1` (`Error 400: Number of DataStores must be 0 or >= 2`), even though `CreateEngine` accepts a single store.
  - When an app resolves to exactly `1` attached data store, [`1-apps/gemini-enterprise-ds.tf`](./1-apps/gemini-enterprise-ds.tf) automatically provisions a lightweight companion `NO_CONTENT` data store (`google_discovery_engine_data_store.companion`, ID `<app_id>-companion`) and appends it to the engine's `dataStoreIds` payload so the list has length `2`.

### 3. Location-Level Identity Provider (`google_discovery_engine_acl_config.default`)

- Creating any data connector with `acl_enabled = true` in a fresh GCP project fails with `Error 400: IdP must be selected before creating an ACLed Data Connector` unless the location-level `aclConfig` has been configured first.
- Configure `var.gemini_enterprise_iam.idp_type` (`"GSUITE"` for Google Workspace/Cloud Identity or `"THIRD_PARTY"` with `workforce_pool_name` for Workforce Identity Federation) so `google_discovery_engine_acl_config.default` is provisioned before `google_discovery_engine_data_connector.default` (enforced via `depends_on`).

### 4. Third-Party SaaS Data Connectors (`google_discovery_engine_data_connector.default`)

- **OAuth UI Bootstrap & Import Workflow:**
  - Connectors that require interactive OAuth consent in the Cloud Console (such as Jira, Confluence, or SharePoint/M365 delegated flows) are bootstrapped in the UI and imported into Terraform state via:
    `terraform import 'google_discovery_engine_data_connector.default["<key>"]' projects/<project_id>/locations/<location>/collections/<collection_id>`
- **Zero-Diff Idempotency Rules after Import:**
  1. **`lifecycle { ignore_changes = [collection_display_name] }`:** Although `collection_display_name` is required in HCL, the Discovery Engine `GetDataConnector` API does not return it on read, leaving it `null` in state after `terraform import` (`ForceNew`). Ignoring changes prevents replacement after import.
  2. **`params = {}` Default in Variable Type:** For `entities` items in `var.gemini_enterprise_data_connectors`, default `params` to `optional(map(any), {})` (and `json_params = optional(string)`). The Google provider enforces `ExactlyOneOf: [entities.0.params, entities.0.json_params]`; if both are `null`, `terraform plan` fails validation.
  3. **Auto-Appended Entities (`outlook` & `sharepoint`):** On creation, the Discovery Engine backend automatically appends a `root` entity to `ms_graph_outlook_connector` (`outlook`) and a `site` entity to `ms_graph_sharepoint_connector` (`sharepoint`). Because `entities` is `ForceNew`, always include `root` for `outlook` and `site` for `sharepoint` in `var.gemini_enterprise_data_connectors[*].entities`.
  4. **Sequential `terraform import` Guards:** Because `terraform import` evaluates resource references across all keys in `var.gemini_enterprise_data_connectors`, guard cross-resource lookups in `gemini-enterprise-apps.tf` with `contains(keys(google_discovery_engine_data_connector.default), k)` so importing one connector at a time does not fail when other connectors are not yet in state.
  5. **File-or-Inline `params` & `json_params`:** Connector `params` (string) and entity `json_params` (string) support either a path to a JSON file under `1-apps/data/` (detected via `endswith(..., ".json")` and loaded with `file(...)`) or an inline JSON string. Remind users never to use `jsonencode(...)` inside `.tfvars` files (Terraform forbids function calls in `.tfvars`).
  6. **Connector-Specific Validation Rules:**
     - `confluence` entity names must be from `space`, `page`, `whiteboard`, `blog`, `attachment`, `comment` (`blog`, not `blogpost`).
     - `jira` does not accept `auth_type = "OAUTH2"` in `params` (`Connector source with id 'jira' does not have authorization type 'OAUTH2'`).
  7. **Discovery Engine Service Agent Secret Manager Access:** When connectors reference secrets in Secret Manager (`client_secret` resource version path), the Discovery Engine service agent (`service-<project_number>@gcp-sa-discoveryengine.iam.gserviceaccount.com`) requires both `roles/secretmanager.viewer` and `roles/secretmanager.secretAccessor` (configured in `0-prereqs/data/projects/service-01.yaml`).

### 5. Native Unstructured Data Stores (`google_discovery_engine_data_store`)

- Always configure `document_processing_config` (including `default_parsing_config { digital_parsing_config {} }`) directly on the `google_discovery_engine_data_store` resource so unstructured document imports (`import_documents`) work immediately after provisioning.

### 6. Custom MCP Servers, Agent Registry & Model Armor

- **Custom MCP Server Tool Schemas (`var.custom_mcp_servers`):**
  - `tool_schema` accepts either a path to a `.json` file under `1-apps/data/` or an inline JSON string.
  - [`1-apps/agent-registry.tf`](./1-apps/agent-registry.tf) attaches the MCP `actionConfig` metadata to the Service Directory service via a `local-exec` `PATCH` using `agentregistry.googleapis.com/actionConfig`.
- **Model Armor Regional Modalities (`var.model_armor_templates`):**
  - [`1-apps/agent-gateway-model-armor.tf`](./1-apps/agent-gateway-model-armor.tf) sets `modalities` and `data_residency_compliant = true` natively in `google_model_armor_template.default.template_metadata` (provider `>= 8.12.0`).
  - Regional Model Armor endpoints (e.g., `europe-west1`) only support `MODALITY_TEXT` (`["MODALITY_TEXT"]`). Passing `MODALITY_IMAGE` or `MODALITY_AUDIO` in unsupported regions causes `400 INVALID_ARGUMENT`.
- **Location-Level CMEK & User Store Gotchas:**
  - When `gemini_enterprise_encryption_config` is enabled in `eu` with data connectors, Discovery Engine requires `kms_key` in Cloud KMS location `europe` plus `single_region_keys` covering all three EU connector regions (`europe-west1`, `europe-west4`, `europe-north1`), with `roles/cloudkms.cryptoKeyEncrypterDecrypter` granted to `service-<project_number>@gcp-sa-discoveryengine.iam.gserviceaccount.com`. When `set_default = true`, Discovery Engine stamps `kmsKeyName` on created data connectors on Read, so `google_discovery_engine_data_connector.default`/`.mcp` and `companion` inherit `kms_key` automatically to prevent `ForceNew` drift.
  - On `google_discovery_engine_user_store.default`, `enable_expired_license_auto_update` and `enable_license_auto_register` can only be set to `true` when `default_license_config` is non-null (enforced via variable validation).
- **Stage 0 APIs & Roles (`0-prereqs/data/projects/service-01.yaml`):**
  - Requires `discoveryengine.googleapis.com`, `agentregistry.googleapis.com`, `servicedirectory.googleapis.com`, `cloudasset.googleapis.com`, `modelarmor.googleapis.com`, and `iam.googleapis.com`, plus `roles/discoveryengine.admin`, `roles/iam.accessPolicyAdmin`, `roles/modelarmor.admin`, `roles/servicedirectory.editor`, and `roles/cloudasset.viewer` on the `service-01` RW service account.

### 7. Gemini Enterprise License Sync (`1-apps/ge-license`)

- **Multi-Project Architecture & Config Schema:**
  - `gemini-license-sync.sh` assigns and optionally revokes Gemini Enterprise licenses by edition across one or more projects via the Discovery Engine v1 API (`--setup`, `--dry-run`, `--no-input`, `--project <id>`, `--config <path>`). Both `run_wizard` and `load_config_file` populate `PROJECT_CONFIGS` (compact per-project JSON objects) and iterate `sync_project` with per-project temp dirs, token refresh, and runtime error isolation.
  - `gemini-helpers.sh` provides discovery/verification utilities (`check-prereqs`, `get-project-number`, `list-configs`, `list-licenses`, `find-user`) supporting `--project <id>`, `--location <loc>`, and `--config <path>`.
  - `config.json` uses a top-level `projects[]` array and optional `quota_project_id` (shared via `gemini-common.sh`'s `get_quota_project` and `run_gcloud_with_quota`, applied to both `curl` via `X-Goog-User-Project` and `gcloud` via `CLOUDSDK_BILLING_QUOTA_PROJECT`, resolving `$QUOTA_PROJECT_ID` → `.quota_project_id` → `$CLOUDSDK_CORE_PROJECT` → entry `.project_id`). Legacy flat single-project configs are still auto-wrapped into a single-entry `projects[]` list with a deprecation warning. `project_number` auto-discovers when empty or placeholder, and `"auto"` in `group_mappings` resolves to a project's sole license config (skipping the project if multiple exist).
- **Verified Discovery Engine v1 License API Facts:**
  - Endpoint host is `{ENDPOINT_LOCATION}-discoveryengine.googleapis.com` (`global`, `us`, `eu`, or per-customer whitelisted multi-region codes such as `ca`/`au` — region names like `europe-west1` or `northamerica-northeast1` return 404). User store is `default_user_store`. There is no `locations.list` method, so the wizard probes `global us eu ca au` and offers manual entry.
  - `POST .../userStores/default_user_store:batchUpdateUserLicenses`: `inlineSource.updateMask` must be a **FieldMask string** (`"userPrincipal,licenseConfig"`), not an object. The inline source is an upsert (unlisted users are untouched); to revoke, send `userPrincipal` with no `licenseConfig` and set `deleteUnassignedUserLicenses: true`.
  - `licenseConfig` path uses the numeric **project number**, not ID: `projects/{PROJECT_NUMBER}/locations/{LOCATION}/licenseConfigs/{ID}`.
  - `GET .../userStores/default_user_store/userLicenses` paginates via `nextPageToken` (`pageSize` max `1000`); endpoints may disagree on `filter` field naming (`licenseAssignmentState` vs. `license_assignment_state`), so the sync falls back to unfiltered listing on filter errors.
  - `GET .../userStores/default_user_store/licenseConfigsUsageStats` returns top-level `licenseConfigUsageStats` (singular `Config`) and only surfaces configs that already have usage stats (`billingAccounts/{ID}/billingAccountLicenseConfigs` in `v1alpha` is needed for zero-usage discovery).
- **Bash Portability & Safety Conventions:**
  - Target **bash 3.2+** (macOS) and Cloud Shell — never use associative arrays (`declare -A`). Keep per-project state in temp TSV files (`CURRENT_LICENSES_FILE`, `DESIRED_FILE` under `RUN_TMP_DIR`) diffed with `comm`/`awk` under `LC_ALL=C`, and cache group membership lookups across projects in `GROUP_CACHE_DIR`.
  - Runs under `set -euo pipefail`: never inspect `$?` after a bare `var=$(...)` assignment — branch on the command directly.
  - Always support `--dry-run`, preserve reconcile cross-checks protecting users moving between editions, and avoid abbreviated local variable names flagged by `codespell` (use full words such as `answer`).

### 8. Optional Custom Domains & Private DNS (`1-apps/lb-*.tf`)

- **Default Zero-Resource Footprint (Both Stages):** Stage 0 (`custom_domains_config.enable = false`, `enable_managed_proxy_nat = false` in `0-prereqs/custom-domains.tf`) and Stage 1 (`lbs_configs.external.enable = false`, `lbs_configs.internal.enable = false`) both default to `false` so existing deployments create zero additional resources.
- **Managed Proxy Cloud NAT (`0-prereqs/custom-domains.tf`):** Regional Internal ALBs (`INTERNAL_MANAGED`) fronting a Regional Internet NEG (`INTERNET_FQDN_PORT`) require a Cloud NAT gateway with `endpoint_types = ["ENDPOINT_TYPE_MANAGED_PROXY_LB"]` in the Shared VPC region. Enabled via `custom_domains_config = { enable = true, enable_managed_proxy_nat = true }` in `0-prereqs` (validated to require both `custom_domains_config.enable` and `networking_config.create`, with explicit `router_name` to avoid a doubled `-nat-nat` suffix).
- **Stage 0 -> Stage 1 Deletion Protection:** `0-prereqs/templates/terraform.auto.tfvars.tpl` emits `enable_deletion_protection` so Stage 0 teardown settings propagate to Stage 1's Private CA (`module.cas`).
- **URL Routing, WIF & Cloud Armor Rules:**
  - `routes[*].match_type` defaults to `"full"` (`full_path_match`) to avoid prefix-rewrite corruption on `"/"` or sibling prefixes; `routes[*].action` supports `"rewrite"` (Cloud Identity / custom origins) and `"redirect"` (Workforce Identity Federation `THIRD_PARTY` sign-in redirects to `auth.cloud.google`).
  - `lb_external_routes` and `lb_internal_routes` assign omitted priorities by exact-first then longest-prefix-first skipping explicit priorities, and emit `route_rules` in strictly ascending priority order (required by the Cloud Load Balancing URL Maps API).
  - Cloud Armor `allowed_ip_ranges` is validated (valid CIDRs or standalone `["*"]`) and chunked with `chunklist(..., 10)` across rules at priority `100 + idx` (GCP enforces max 10 CIDRs per `SRC_IPS_V1` rule).
- **Fabric `v60.0.0` Module Gotchas:**
  - Pass `local.vpc` and `local.subnetwork` directly into `lb-int.tf` modules (without Fabric `context`) so bare FAST keys in `var.vpc_self_links` / `var.subnet_self_links` resolve consistently with `main.tf` and `agent-gateway.tf`.
  - Keep `depends_on = [module.cas]` on `module.certificate_manager` because `module.cas[0].ca_pool_id` does not depend on the root CA resource.
  - `modules/net-address` outputs `global_addresses` and `internal_addresses` keyed by the resource `name` (`"${var.name}-ext-glb-01"` / `"${var.name}-ilb-01"`), not the input map key. Always use short-circuit conditionals rather than `try(coalesce(...))` so explicit `ip_address` inputs do not evaluate the zero-count address module.
  - `modules/dns` appends `zone_config.domain` when a recordset name has no trailing dot. Use `"A "` (empty name) to create the zone apex record (`gemini.internal.`).
  - `modules/certificate-authority-service` at `v60.0.0` expects `create_pool.enterprise_tier` (not `tier`), `key_spec = { algorithm = "..." }` (not `key_spec_algorithm`), and snake_case `key_usage` keys (`cert_sign`, `crl_sign`).
- **Stage 0 APIs & Roles (`0-prereqs/custom-domains.tf`):** Gated by `custom_domains_config.enable = true`. Uses additive `google_project_service`, `google_project_service_identity`, and `google_project_iam_member` resources (non-overlapping with `project-factory` authoritative bindings in `service-01.yaml` and `host.yaml`) for `certificatemanager.googleapis.com`, `dns.googleapis.com`, `privateca.googleapis.com`, `iac-rw` LB/Cloud Armor/CA/DNS roles, Certificate Manager service agent `roles/certificatemanager.serviceAgent` + `roles/privateca.certificateRequester`, and host-project `roles/dns.admin` (when `networking_config.create = true`).
