# Architecture, Stage Split, and IAM

This guide explains the structural invariants behind `genai-factory` blueprints so you can place resources, IAM grants, and variables cleanly and judge edge cases from intent rather than guesswork.

## Two-Stage Split (`0-prereqs` vs `1-apps`)

Every factory splits into exactly two Terraform stages because enterprise customers separate platform teams (who own project creation, billing, VPCs, and IAM guardrails) from application teams (who deploy and iterate on workloads):

- **`0-prereqs` (infrastructure team):** Uses Cloud Foundation Fabric `modules/project-factory` and FAST-compatible `data/projects/*.yaml` templates so customers can either run `0-prereqs` directly, drop those YAML files into their own FAST `2-project-factory`, or wire equivalent custom projects. It creates projects, GCS state buckets, service accounts (`iac-rw` plus workload SAs), API enablement, optional Shared VPC networking, and IAM grants, then writes `1-apps/providers.tf` (impersonation + backend) and `1-apps/terraform.auto.tfvars` (IDs, numbers, SA emails, multi-region values) from `templates/`.
- **`1-apps` (application team):** Runs entirely by impersonating Stage 0's `service-01/iac-rw` service account. Because of that privilege boundary, any API or IAM permission required by `1-apps` resources or by post-apply `gcloud` deployment commands must be declared in `0-prereqs/data/projects/service-01.yaml` (or `host.yaml` for Shared VPC host resources) — never escalate `1-apps` to bootstrap its own APIs or projects. Leave `0-prereqs` untouched when a change belongs strictly inside `1-apps`.
- **FAST compatibility:** Never edit `1-apps/variables-fast.tf` casually — it mirrors FAST stage output conventions so customers can drop FAST `*.auto.tfvars.json` files straight into `1-apps/`. See [`genai-factory-prerequisites-and-fast`](../../genai-factory-prerequisites-and-fast/SKILL.md) for the four prerequisite modes.

## Host-Project Networking and `*.rep.googleapis.com`

Private Google Access (`199.36.153.8/30`) and wildcard `*.googleapis.com` DNS rules only route global endpoints. Regional and multi-regional endpoints (`<service>.<location>.rep.googleapis.com`, such as `aiplatform.eu.rep.googleapis.com`, `aiplatform.us.rep.googleapis.com`, or `modelarmor.<region>.rep.googleapis.com`) fail with TLS certificate mismatches or timeouts from private VPC workloads unless fronted by a dedicated regional PSC endpoint and Cloud DNS response policy rule.

- **Keep both the regional PSC endpoint and Cloud DNS rules in the Shared VPC host project (`0-prereqs/networking.tf`), not the service project.** Shared VPC DNS policies and regional PSC attachment lifecycle belong to the host VPC; placing them in the service project breaks BYO-VPC ownership and creates cross-project dependency/teardown issues.
- **Route only `*.rep.googleapis.com` through regional PSC endpoints.** Global `*.googleapis.com` APIs stay on `199.36.153.8/30` so we do not duplicate or bloat routing for endpoints Private Google Access already handles.
- **Reuse Fabric's `modules/net-psc-endpoint` (`regional_apis` in `0-prereqs`, `published_services` in `1-apps`) and `modules/dns` `context.addresses`** at the pinned repository Fabric tag rather than hand-rolling `google_network_connectivity_regional_endpoint` or standalone forwarding rules. Guard host-created VPC/PSC resources with `var.networking_config.create` so BYO-VPC (`no_host_prj`) mode stays clean.
- **Enable `networkconnectivity.googleapis.com` and grant least-privilege regional endpoint permissions** (e.g. `roles/networkconnectivity.regionalEndpointAdmin` or a minimal custom role on `host.yaml`) whenever `regional_apis` is used.

## Fabric-First Boundary and Bridging Upstream Features

`genai-factory` is a consumer of Cloud Foundation Fabric, not a fork of it. When a Fabric module lacks a needed field or has a bug (such as migrating Agent Gateway from IAM v1 to IAM v3 UAPs):

- **Fix or add it upstream in `cloud-foundation-fabric` first**, then adopt the tagged release repo-wide via [`tools/update_fabric_ref.py`](../../../../tools/update_fabric_ref.py). Local module copies immediately miss upstream bug fixes and break the single-version assumption that the nightly upgrade workflow relies on.
- **If an upstream module cannot be adopted yet** (for example while validating a pending Fabric PR or during an incremental bridge like porting `geap-gemini-enterprise` features into `ge-agent-platform`), align variable names, object shapes, IAM interfaces, and assistant/data-store bindings with the upstream Fabric module's interface so switching to the released module later is a drop-in swap rather than a breaking redesign. Clearly treat it as a temporary bridge and drop dead legacy toggles (such as an IAM v1 option when the underlying module only supports IAM v3).
- **Test unreleased Fabric changes locally or in draft PRs only** (using `GIT_CONFIG_COUNT=1` `insteadOf` against a local clone, documented in [workflow/verification.md](../workflow/verification.md)); never merge a raw commit SHA or branch pin into `master`.

## Least-Privilege IAM and Custom Roles

Blueprints are often copied directly into customer production landing zones, so any overly broad role granted for convenience propagates into real environments:

- **No default service accounts, no primitive roles (`owner`, `editor`, `viewer`), and no broad project-level admin roles** (such as `roles/bigquery.admin` or `roles/compute.networkAdmin`) when a narrower role or resource-scoped binding works.
- **Scope service-account impersonation to the exact target SA (mind the `iam_sa_roles` direction).** Never leave `roles/iam.serviceAccountUser` on `crun-build-0` (or another build SA) in project-level `iam_by_principals` — that lets the builder impersonate `iac-rw` and escalate to project admin. In Fabric `project-factory`'s `service-01.yaml`, `service_accounts.<caller>.iam_sa_roles` is the **reverse** of a raw resource IAM binding: you place it under the *caller* (actor) SA and key it by the *target* SA ID, so `<caller>` receives the role **on** `<target>` (always verify against `iac-rw`'s own `iam_sa_roles` block in the same file):

```yaml
service_accounts:
  crun-build-0: # caller (the SA performing actAs)
    iam_sa_roles:
      $service_account_ids:service-01/crun-0: # target (the SA being acted as)
        - roles/iam.serviceAccountUser
```
- **Use delegated conditional `projectIamAdmin` only when an identity does not exist at Stage 0** (such as `AGENT_IDENTITY` in `agent-runtime`), and strictly constrain `api.getAttribute('iam.googleapis.com/modifiedGrantsByRole', []).hasOnly([...])` to the exact roles Stage 1 must grant.
- **Use minimal custom roles when no narrow predefined role exists** (for example `psc_manager`), and add a concise one-line comment (`<= 80` chars) above any non-obvious role explaining what requires it so future reviewers know why it exists.
- **Drop "just in case" roles and test without uncertain roles first.** If you are unsure whether a role is actually needed (for instance a read-only viewer role when a workload runs inline or does not read that service), omit it during live E2E testing and add it back only if a real call fails.

## Variables, Templates, Defaults, and HCL Style

- **Compact, consistent variable spaces:** Prefer `object()` variables with `optional()` defaults over scattered scalars, and maps over lists so Terraform state keys stay stable. Reuse the exact variable names and shapes of sibling factories (`lbs_configs`, `cloud_run_config`, `networking_config`, `service_account_emails`, `region`, `multi_region` / `default_location`) so users and shared skills transfer across factories effortlessly. Do not add redundant parallel top-level variables when an existing object or Fabric module interface already carries the concept.
- **Keep optional features genuinely optional:** For example, in `ge-agent-platform`, only create or apply a directional Model Armor template when referenced by an assistant or Agent Gateway (and respect regional vs multi-regional modality support documented in [`genai-factory-model-armor`](../../genai-factory-model-armor/SKILL.md)).
- **Protect deletion-protection templates:** Never write `enable_deletion_protection = false` inside `0-prereqs/templates/terraform.auto.tfvars.tpl` (or similar checked-in templates). Those templates generate default configurations for real deployments; disabling deletion protection there weakens every user's deployment just to speed up one E2E teardown. Pass `enable_deletion_protection = false` only in a temporary local `terraform.tfvars` or via `-var` during teardown.
- **Out-of-the-box quota and explicit tunable defaults:** Choose default models and accelerator SKUs that work on fresh GCP projects without requiring manual quota increases (users can override for larger production workloads). Keep important user-tunable defaults explicit (for example `THINKING_LEVEL` defaulting to `MEDIUM`, and multi-regional `eu`/`us` vs `global` inference) rather than hiding them as implicit API defaults, so users can see and adjust them quickly.
- **Naming and HCL craft:** Never use random suffixes for Terraform resource naming (use `name` and optional `prefix` for global resources). Keep `variables.tf` (and `outputs.tf`) in strict alphabetical order (`check_documentation.py` fails with `[SV]` otherwise). Keep HCL lines within 79 characters, split large `main.tf` files by domain (`networking.tf`, `iam.tf`, `database.tf`), use `_`-prefixed private locals for intermediate transformations, and keep complex `for`/`for_each` logic in `locals`. Keep JSON connector/spec payloads as files in `data/` rather than inlining them in `terraform.tfvars`.

## Adding a New Factory

Only after confirming the delta from the nearest sibling justifies a separate factory (for example `serve-private-models` vs `cloud-run-single`):

- Name the folder after the product, use case, or both (e.g. `cloud-run-nl2sql-bq`, `serve-private-models`), and pick a short abbreviation (e.g. `mg`, `ar`) matching sibling project naming.
- Start from a clean sibling (`cloud-run-single` is typical) with identical `0-prereqs` structure (customizing `data/projects/*.yaml` and `templates/terraform.auto.tfvars.tpl` only where needed) and `1-apps` stage.
- Include `<factory>/diagram.png` at the factory root (a placeholder is fine initially if the maintainer will export the final diagram from Google Slides later; see [`CONTRIBUTING.md`](../../../../CONTRIBUTING.md#diagrams)) and link it from `<factory>/README.md` (`./diagram.png`) and `1-apps/README.md` (`../diagram.png`).
- Provide `README.md` at the factory root, `0-prereqs/`, and `1-apps/` matching sibling structure, plus `<factory>/AGENTS.md` (linked in the root [`AGENTS.md`](../../../../AGENTS.md) Factory Index) and `<factory>/SKILL.md` (referencing the shared `.agents/skills/genai-factory*` skills).
- Add the new factory to the root [`README.md`](../../../../README.md) factory list, and add `tests/<factory_underscored>/{0_prereqs,1_apps}/` with `tftest.yaml`, `.tfvars`, and `.yaml` inventories (underscores, not dashes; default case named `simple`, plus `no_host_prj` for `0_prereqs` when Shared VPC creation is optional).
