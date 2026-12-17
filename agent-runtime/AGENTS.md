# Agent Runtime (`agent-runtime`) — Agent Instructions

For repository-wide conventions, Terraform style rules, and cross-cutting learnings, see the root [`AGENTS.md`](../AGENTS.md).

## Overview & Architecture

The `agent-runtime` factory deploys **Vertex AI Agent Engine** runtimes (ADK and A2A agents) in a private VPC environment:

- **`0-prereqs`** ([`0-prereqs/README.md`](./0-prereqs/README.md)):
  - Service project (`0-prereqs/data/projects/service-01.yaml`) and optional Shared VPC host project (`0-prereqs/data/projects/host.yaml`).
  - VPC, subnet, Cloud DNS response policies (with a `*.rep.googleapis.com.` bypass), private managed DNS zones, and regional PSC endpoints (`0-prereqs/networking.tf`) for multi-regional Vertex AI (`aiplatform.<multi_region>.rep.googleapis.com`).
  - Stage 1 automation service account (`iac-rw`), with a project-level `psc_manager` custom role (shared with `service_agents/_self_/aiplatform`) for managing the PSC-I network attachment in the service project, `roles/compute.networkUser` on the host project (shared with `service-01/aiplatform`), and a delegated `roles/resourcemanager.projectIamAdmin` limited to granting the agent identity `roles/datastore.user`.
- **`1-apps`** ([`1-apps/README.md`](./1-apps/README.md)):
  - **PSC-I Network Attachment (`google_compute_network_attachment`)** ([`1-apps/main.tf`](./1-apps/main.tf)): Created in `var.project_id` (`name = var.name`, `ACCEPT_MANUAL`, `ignore_changes = [producer_accept_lists]`) targeting `var.networking_config.subnet` (resolved through `var.subnet_self_links`) when `var.agent_gateway_ids` and `var.network_attachment_id` are both unset. Pass `var.network_attachment_id` to reuse an externally managed attachment.
  - **Reasoning Engine (`google_vertex_ai_reasoning_engine`)** ([`1-apps/main.tf`](./1-apps/main.tf)): Deploys ADK (`1-apps/apps/adk`) or A2A (`1-apps/apps/adk-a2a`) agents using inline source archives (`inline_source[0].source_archive`) and PSC-I private egress (`psc_interface_config`).
  - **Session & Task Storage**: Native Firestore database (`var.name`, default `agent-0`) used by the ADK and A2A agents to persist conversation sessions, artifacts, memories, and tasks with per-caller document scoping.
  - **Agent Identity**: The agent runs with `identity_type = "AGENT_IDENTITY"`. `module.agent` grants `roles/datastore.user` to the identity through `service_account_config.roles`, and the `agent_identity` output returns `module.agent.identity`. Runtime-bound tokens are off by default (`agent_runtime_config.enable_runtime_bound_token`, env `GOOGLE_API_ENABLE_RUNTIME_BOUND_TOKEN`) because the multi-regional Vertex AI endpoints (`model_location` `eu` / `us`, env `MODEL_LOCATION`) don't support mTLS yet; turn them on together with `model_location = "global"`.
  - **Agent Gateways**: Optional integration with `ge-agent-platform` Agent Gateways (`var.agent_gateway_ids`).

## Key Files & Test Cases

- **Stage 0 (`0-prereqs`)**:
  - [`0-prereqs/data/projects/service-01.yaml`](./0-prereqs/data/projects/service-01.yaml)
  - [`0-prereqs/data/projects/host.yaml`](./0-prereqs/data/projects/host.yaml)
  - [`0-prereqs/networking.tf`](./0-prereqs/networking.tf)
- **Stage 1 (`1-apps`)**:
  - [`1-apps/main.tf`](./1-apps/main.tf), [`1-apps/variables.tf`](./1-apps/variables.tf), [`1-apps/outputs.tf`](./1-apps/outputs.tf)
  - Sample ADK agent: [`1-apps/apps/adk/`](./1-apps/apps/adk)
  - Sample A2A agent: [`1-apps/apps/adk-a2a/`](./1-apps/apps/adk-a2a)
- **Tests** ([`tests/agent_runtime/`](../tests/agent_runtime)):
  - `0_prereqs`: `simple`, `no_host_prj`
  - `1_apps`: `simple`, `fast`, `a2a`, `agent_gateways`, `existing_network_attachment`
  - Unit tests: [`tests/agent_runtime/test_firestore_idor.py`](../tests/agent_runtime/test_firestore_idor.py)

## Testing & Inventory Regeneration

```shell
# Run all agent-runtime tests
uv run pytest tests/agent_runtime

# Regenerate 0-prereqs inventories
for t in simple no_host_prj; do
  uv run tools/plan_summary.py agent-runtime/0-prereqs \
    tests/agent_runtime/0_prereqs/${t}.tfvars \
    > tests/agent_runtime/0_prereqs/${t}.yaml
done

# Regenerate 1-apps inventories
for t in simple fast a2a agent_gateways existing_network_attachment; do
  uv run tools/plan_summary.py agent-runtime/1-apps \
    tests/agent_runtime/1_apps/${t}.tfvars \
    > tests/agent_runtime/1_apps/${t}.yaml
done

# Format regenerated YAML files
uv run yamlfix tests/agent_runtime
```

## Factory-Specific Learnings & Gotchas

- **Inline Source Archive in Terraform Plan (`inline_source[0].source_archive`):**
  - `1-apps/main.tf` packages [`1-apps/apps/adk`](./1-apps/apps/adk) and [`1-apps/apps/adk-a2a`](./1-apps/apps/adk-a2a) into an inline base64-encoded `.tar.gz` archive inside the `google_vertex_ai_reasoning_engine` resource.
  - Whenever **any** file inside `1-apps/apps/adk/` or `1-apps/apps/adk-a2a/` is modified, the base64 tarball in the Terraform plan changes; you **must** regenerate `tests/agent_runtime/1_apps/{simple,fast,a2a,agent_gateways,existing_network_attachment}.yaml` and run `uv run yamlfix`.
- **Reserved `GOOGLE_CLOUD_LOCATION` Env Var on Agent Engine:**
  - Vertex AI Agent Engine reserves the `GOOGLE_CLOUD_LOCATION` environment variable (automatically injecting the regional deployment location, e.g., `europe-west1`) and rejects custom environment variables with that name.
  - To target multi-regional Vertex AI models (`eu` or `us`), pass the model location via `MODEL_LOCATION` in `spec.deployment_spec.env` and set `os.environ["GOOGLE_CLOUD_LOCATION"] = MODEL_LOCATION` inside `agent.py` before initializing ADK agents.
- **PSC-I & Regional Endpoints:**
  - Because the reasoning engine runs with PSC-I private egress and Cloud DNS peering (`dns_peering_configs`) evaluates private managed zones rather than response policies, calls to `aiplatform.<multi_region>.rep.googleapis.com` require the regional PSC endpoint (with `global_access = true`) and private managed DNS zone in [`0-prereqs/networking.tf`](./0-prereqs/networking.tf), paired with the `*.rep.googleapis.com.` bypass rule in [`0-prereqs/data/dns-policy-rules.yaml`](./0-prereqs/data/dns-policy-rules.yaml).
- **Firestore Session/Task Isolation & Verified A2A Caller Identity:**
  - `FirestoreSessionService` (in both `apps/adk` and `apps/adk-a2a`) and `FirestoreTaskStore` (`apps/adk-a2a`) namespace Firestore document IDs by `(app_name, user_id, session_id)` and `(owner_id, task_id)` and verify stored ownership fields on read/delete.
  - Never derive `user_id` from untrusted `context.message.metadata`; [`apps/adk-a2a/src/auth.py`](./1-apps/apps/adk-a2a/src/auth.py) (`AuthenticatedCallContextBuilder`) cryptographically verifies inbound Google OIDC/OAuth2 Bearer or IAP JWT credentials and binds `ServerCallContext.user` before session or task access.
- **Firestore over mTLS (`_new_firestore_client`):**
  - `firestore.AsyncClient` builds its own one-way TLS channel to `firestore.googleapis.com`, which rejects runtime-bound tokens. Every Firestore service in `apps/adk/src` and `apps/adk-a2a/src` creates its client through `_new_firestore_client`, which hands transport setup to the GAPIC `FirestoreAsyncClient` (`firestore.mtls.googleapis.com`) when `google.auth.transport.mtls.should_use_client_cert()` is true. Keep it when adding new Firestore services.
