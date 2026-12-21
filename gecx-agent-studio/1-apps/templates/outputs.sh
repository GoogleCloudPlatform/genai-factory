# Run these commands to ingest the knowledge base documents and deploy the
# agents with the CXAS SCRAPI cxas CLI. Alternatively, run the same steps
# from your CI/CD pipeline. See the README for the prerequisites.

# Deploy as the automation service account (iac-rw).
export IAC_SA="${iac_sa_email}"
export CLOUDSDK_BILLING_QUOTA_PROJECT="${project_id}"
CXAS_OAUTH_TOKEN="$${CXAS_OAUTH_TOKEN:-$(gcloud auth print-access-token \
  --impersonate-service-account="$IAC_SA")}"
export CXAS_OAUTH_TOKEN
CXAS="uvx --from cxas-scrapi==$${CXAS_SCRAPI_VERSION:-1.11.0} cxas --no-input"

# Ingest the knowledge base documents (content pipeline)
%{ for ds_id, ds_config in datastores ~}
echo "Ingesting data store: ${ds_id}..."
uv run scripts/kb_ingest.py \
  "$(dirname "${ds_config.schema_path}")" \
  ${bucket_url_kb}/${ds_id} \
  ${ds_config.name}
%{ endfor ~}

# Build, verify and deploy the agents (using the Terraform deployment kit:
# environment.json and platform toolsets). `cxas apps get` ensures the app
# exists so `cxas push` cannot silently create an unmanaged app.
%{ for app_id, app in agents ~}
echo "Deploying agent: ${app_id}..."
rm -rf ./build/${app_id} &&
mkdir -p ./build &&
gcloud storage cp --impersonate-service-account="$IAC_SA" \
  -r ${app.kit_url} ./build/ &&
cp -r ./data/apps/${app_id} ./build/${app_id}/agent &&
([ ! -d ./build/${app_id}/overlay ] || cp -r ./build/${app_id}/overlay/. ./build/${app_id}/agent/) &&
python3 -c 'import json, pathlib, sys
app_p, env_p = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
app, env = json.loads(app_p.read_text()), json.loads(env_p.read_text())
logging_cfg = env.get("app", {}).get("loggingSettings")
if logging_cfg is not None:
    app["loggingSettings"] = logging_cfg
    app_p.write_text(json.dumps(app, indent=2) + "\n")
' ./build/${app_id}/agent/app.json ./build/${app_id}/environment.json &&
$CXAS lint \
  --app-dir ./build/${app_id}/agent \
  --env-file ./build/${app_id}/environment.json \
  --validate-only &&
$CXAS apps get ${app.app_name} &&
$CXAS push \
  --app-dir ./build/${app_id}/agent \
  --to ${app.app_name} \
  --env-file ./build/${app_id}/environment.json \
  --project-id ${project_id} \
  --location ${region_discovery_engine}

# To test the agent go to
# https://ces.cloud.google.com/${app.app_name}

%{ endfor ~}
