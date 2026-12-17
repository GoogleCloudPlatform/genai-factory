# Sample Applications, Scripts, and Security Hygiene

This guide covers `1-apps/apps/`, operational helper scripts (such as `ge-license` or `scripts/agentutil.py`), security hardening invariants, and public-repository hygiene.

## Sample Application Boundary

`genai-factory` is an infrastructure repository, not an application framework. Sample apps under `1-apps/apps/` exist so users and contributors can verify the deployed infrastructure end-to-end and start from a secure, minimal base template:

- **Keep app deployment independent of Terraform:** Emit copy-pasteable deployment commands (`gcloud builds submit`, `gcloud run deploy`, `curl`, `uv run`) via `1-apps` `outputs.tf` rather than embedding `local-exec` app deploys inside Terraform. Application teams normally own and move those commands into their own CI/CD pipelines.
- **Separate `REGION` and `GOOGLE_CLOUD_LOCATION`:** `google-genai` and `google-adk` read `GOOGLE_CLOUD_LOCATION` automatically. Because newer Gemini models run on multi-regional endpoints (`eu` or `us`, e.g. `aiplatform.eu.rep.googleapis.com`) while Model Armor, AlloyDB, Cloud SQL, Artifact Registry, and Cloud Run stay regional (`europe-west1`), keep `REGION` and `GOOGLE_CLOUD_LOCATION` as distinct environment variables with consistent names across factories.
- **Explicit `THINKING_LEVEL` and embedding batching:** Expose `THINKING_LEVEL = os.environ.get("THINKING_LEVEL", "MEDIUM")` (or `LLM_THINKING_LEVEL` in RAG apps) and pass it through `types.ThinkingConfig` so users can inspect and tune reasoning depth without chasing API defaults. For RAG ingestion using `gemini-embedding-001` (3072 dimensions), chunk calls to `client.models.embed_content` to at most 250 inputs per request to stay within the API limit.
- **Always sync `uv.lock` with `pyproject.toml`:** `uv`-based sample app `Dockerfile`s run `uv sync --locked` (none use `--frozen`; `agent-runtime` uses `requirements.txt`). Whenever you edit `pyproject.toml` inside an app directory, run `uv lock` in that directory and commit the updated `uv.lock`; skipping it leaves the lockfile out of sync and breaks Cloud Build on deploy.
- **Pin base/tool images and run as non-root:** Add a non-root `USER` in sample app `Dockerfile`s and pin explicit versions instead of floating `:latest` tags on base or build-tool images so builds remain reproducible and least-privilege.

## Security Hardening Invariants

Recent security fixes across `genai-factory` (`agent-runtime`, `cloud-run-single`, `cloud-run-nl2sql-bq`, `ge-agent-platform`) established four defaults that apply to every factory sample app and config:

- **Fail closed, never open:** When Model Armor is enabled (or misconfigured/unset where required), IAP headers are missing, or an auth/token verification check errors, reject the request rather than bypassing protection. Failing open turns a transient outage or typo into a silent security bypass.
- **Scan all prompt, response, and tool payloads:** In `google-adk` / FastAPI Model Armor callbacks, concatenate every `part.text` segment (including thought parts) and serialized `function_call` / `function_response` payloads across all user-role contents and all response parts before calling `sanitize_user_prompt` / `sanitize_model_response` — never return on the first text part. See [`genai-factory-model-armor`](../../genai-factory-model-armor/SKILL.md) for the exact callback pattern.
- **Disable default prompt and message-content capture/logging:** Keep prompt/response logging and OTEL message-content capture (`OTEL_INSTRUMENTATION_GENAI_CAPTURE_MESSAGE_CONTENT`, Model Armor `logging`) off by default so sensitive user inputs are not persisted unless a deployer explicitly opts in.
- **Scope sessions, tasks, queries, and tokens to verified identity:** Bind Firestore sessions/tasks and A2A state to the verified caller principal (OIDC/OAuth2 Bearer token or IAP identity, never an unverified metadata field), enforce A2A token audience verification, and enforce SQL/dataset allowlists on NL2SQL/data-querying agents so a prompt injection cannot become a cross-user or cross-dataset confused deputy.

## Operational Scripts and Service Account Impersonation

Users run post-apply commands directly from `terraform output` against the project and permissions created in Stage 0. Every script and emitted command must work exactly as printed without requiring hidden interactive prompts or personal admin credentials:

- **Use `--impersonate-service-account` everywhere:** Scripts and commands that talk to GCP must impersonate the delegated Stage 0 service account rather than relying on the caller's ambient ADC, so deployment tests actually prove Stage 0's least-privilege grants work. Place `--impersonate-service-account` cleanly before line-wrapped positional arguments for readability.
- **Propagate `CLOUDSDK_BILLING_QUOTA_PROJECT`:** When a developer's local `gcloud` sets `billing/quota_project` to another project, impersonated `gcloud` calls fail with `403 Permission 'serviceusage.services.use' denied`. Export or pass `CLOUDSDK_BILLING_QUOTA_PROJECT` (and use the `X-Goog-User-Project` header on direct REST/`curl` calls where applicable). See [`genai-factory-operations-and-teardown`](../../genai-factory-operations-and-teardown/SKILL.md).
- **Do not duplicate helper logic across scripts:** When two or more shell or Python scripts share helpers (such as quota-project resolution and wrapped `gcloud` invocation), extract them into a single shared helper file (for example `gemini-common.sh`) sourced relative to `SCRIPT_DIR` (`"$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"`). Include the Apache 2.0 copyright header required by [`tools/check_boilerplate.py`](../../../../tools/check_boilerplate.py) on every new `.sh`, `.py`, `.tf`, `.yaml`, `.yml`, and `Dockerfile`, and check whether any companion `Dockerfile` must `COPY` the new file.
- **Return clear errors on failure:** Operational helper scripts should catch predictable API/CLI errors and report actionable messages instead of dumping raw tracebacks or silently continuing.

## Public-Repository Hygiene

- **Generalize before upstreaming:** Never commit customer names, internal domains, real project IDs/numbers, org IDs, or credentials in code, tests, `.tfvars`, or READMEs; use neutral placeholders (such as `example.com`).
- **Internal Google bugs:** Never paste internal bug descriptions, repros, or confidential workaround details into public comments, commit messages, or READMEs. When a public limitation tracks an internal bug (such as an upstream mTLS endpoint gap), write a short, public-safe explanation of the behavior and reference only the bare `b/<id>` code so future Googlers can look it up.
- **Neutral rationale for default SKUs/configs:** Do not explain default model or accelerator choices in public READMEs as "for capacity issues" or expose internal quota/capacity constraints; state the default and document how users can configure larger or alternative options.
- **No scratch scripts in the repository:** Never commit ad-hoc debug or manual smoke-test scripts inside a factory directory. Keep temporary files in `/tmp` and place permanent automated regression tests under `tests/<factory_underscored>/test_*.py`.
