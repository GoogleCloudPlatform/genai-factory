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
  ${bucket_url_build}/kb/${ds_id} \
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
cp -r ./build/${app_id}/overlay/. ./build/${app_id}/agent/ &&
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
