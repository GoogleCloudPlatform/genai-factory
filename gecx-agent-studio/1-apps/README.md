# Gemini Enterprise for Customer Experience (GECX) - CX Agent Studio / Platform and Agent Deployment

This stage is part of the `# Gemini Enterprise for Customer Experience (GECX) - CX Agent Studio` factory.

It is responsible for deploying the components enabling the AI use case, either in the project you created in [0-prereqs](../0-prereqs/README.md) or in an existing project.

It performs the following tasks:

- Deploys the CX Agent Studio application (`google_ces_app`).
- Creates an unstructured Discovery Engine data store backed by sample Markdown documents loaded via a GCS bucket.
- Publishes a per-app **deployment kit** (`environment.json` and platform-owned toolsets) to the build bucket for deployment with the [CXAS SCRAPI](https://github.com/GoogleCloudPlatform/cxas-scrapi) `cxas` CLI.
- Deploys a sample Cloud Run instance, privately accessible from CX Agent Studio (through an OpenAPI toolset and Service Directory) and with private access to your VPC.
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

```shell
terraform init
terraform apply

# Run the generated commands to:
# - Ingest the sample documents into the data store
# - Download the deployment kit, lint, and push the agent to CX Agent Studio
terraform output -raw commands | bash
```

For each app, Terraform publishes a **deployment kit** to the build bucket (see the `deployment_kits` output):

- `environment.json`: environment-specific values CX Agent Studio substitutes for `$env_var` placeholders at import time (data store resource names, toolset Service Directory services, and toolset URLs).
- `overlay/`: platform-owned OpenAPI toolsets (private connectivity and TLS trust), copied over the agent export before deployment.

The generated commands download the kit, assemble the agent from `data/apps/<app id>` plus `overlay/`, validate it (`cxas lint --validate-only`), verify that the Terraform-managed app exists (`cxas apps get`), and import it (`cxas push --env-file`). CI/CD pipelines can run the same steps without reading Terraform state.

## Query the agent

After running the generated commands, open the CX Agent Studio console URL printed at the end (or inspect `terraform output apps`) to test the agent.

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

## Pull remote agents

After editing an agent in the CX Agent Studio console, pull it back into a temporary folder and copy the changes into `data/apps/<app id>` (excluding `environment.json` and platform-owned toolsets under `toolsets/`):

```shell
uvx --from cxas-scrapi==1.11.0 cxas pull \
  --app projects/<project id>/locations/<eu|us>/apps/<app id> \
  --target-dir ./build/pulled
```

## Cloud Run Certificate

We created a sample certificate for Cloud Run by using these commands:

```shell
openssl req -x509 -newkey rsa:4096 -keyout key.pem -out cert.pem -sha256 -days 18262 -nodes -subj "/CN=run.example.com" -addext "subjectAltName = DNS:run.example.com"

openssl x509 -in cert.pem -outform der -out cert.der
```

We stored the certificates in `data/cloud-run`.
You can customize this path by using the `cloud_run_config/cert_bundle_path` variable.

Notice the certificate matches the domain `run.example.com` in the variable `cloud_run_config/cert_common_name`

In production you should replace the certificate with your own certificate and domain.
We recommend you to DO NOT store the certificate in clear text in the Terraform state but rather leveraging secret manager to store the key outside Terraform.
<!-- BEGIN TFDOC -->
## Variables

| name | description | type | required | default |
|---|---|:---:|:---:|:---:|
| [networking_config](variables.tf#L105) | The networking configuration. For vpc and subnet, pass full resource IDs or FAST keys such as 'main' (or '$networks:main') and 'main/europe-west1/default' (or '$subnets:main/europe-west1/default') from var.vpc_self_links and var.subnet_self_links. | <code title="object&#40;&#123;&#10;  host_project_number &#61; number&#10;  subnet              &#61; string&#10;  vpc                 &#61; string&#10;&#125;&#41;">object&#40;&#123;&#8230;&#125;&#41;</code> | ✓ |  |
| [prefix](variables.tf#L115) | The unique name prefix to be used for all global unique resources. | <code>string</code> | ✓ |  |
| [project_id](variables.tf#L121) | The id of the project where to create the resources. | <code>string</code> | ✓ |  |
| [service_account_emails](variables.tf#L148) | The service account emails. Each element is the email of the service account or the key of the map var.service_accounts. | <code>map&#40;string&#41;</code> | ✓ |  |
| [agents_configs](variables.tf#L18) | The CX Agent Studio apps configurations, keyed by app id. | <code title="map&#40;object&#40;&#123;&#10;  data_store_tools            &#61; optional&#40;map&#40;string&#41;&#41;&#10;  enable_cloud_logging        &#61; optional&#40;bool, true&#41;&#10;  enable_conversation_logging &#61; optional&#40;bool, true&#41;&#10;  speaking_rate               &#61; optional&#40;number, 0&#41;&#10;  supported_languages         &#61; optional&#40;list&#40;string&#41;, &#91;&#34;en-US&#34;&#93;&#41;&#10;  timezone                    &#61; optional&#40;string, &#34;Europe&#47;Rome&#34;&#41;&#10;  tool_execution_mode         &#61; optional&#40;string, &#34;PARALLEL&#34;&#41;&#10;&#125;&#41;&#41;">map&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;</code> |  | <code title="&#123;&#10;  cx-as-0 &#61; &#123;&#125;&#10;&#125;">&#123;&#8230;&#125;</code> |
| [bucket_name](variables.tf#L38) | The name for all GCS buckets added after the prefix. If not specified, var.name is used instead. | <code>string</code> |  | <code>null</code> |
| [cloud_run_config](variables.tf#L44) | The Cloud Run configuration. | <code title="object&#40;&#123;&#10;  cert_bundle_path  &#61; optional&#40;string, &#34;data&#47;cloud-run&#34;&#41;&#10;  cert_common_name  &#61; optional&#40;string, &#34;example.com&#34;&#41;&#10;  cert_organization &#61; optional&#40;string, &#34;ACME Examples, Inc&#34;&#41;&#10;  containers &#61; optional&#40;map&#40;any&#41;, &#123;&#10;    ai &#61; &#123;&#10;      image &#61; &#34;us-docker.pkg.dev&#47;cloudrun&#47;container&#47;hello&#34;&#10;      resources &#61; &#123;&#10;        limits &#61; &#123;&#10;          cpu    &#61; &#34;1000m&#34;&#10;          memory &#61; &#34;512Mi&#34;&#10;        &#125;&#10;      &#125;&#10;    &#125;&#10;  &#125;&#41;&#10;  gpu_zonal_redundancy_disabled &#61; optional&#40;bool, null&#41;&#10;  ingress                       &#61; optional&#40;string, &#34;INGRESS_TRAFFIC_INTERNAL_LOAD_BALANCER&#34;&#41;&#10;  max_instance_count            &#61; optional&#40;number, 3&#41;&#10;  min_instance_count            &#61; optional&#40;number, 1&#41;&#10;  node_selector                 &#61; optional&#40;map&#40;string&#41;, null&#41;&#10;  service_invokers              &#61; optional&#40;list&#40;string&#41;, &#91;&#93;&#41;&#10;  vpc_access_egress             &#61; optional&#40;string, &#34;ALL_TRAFFIC&#34;&#41;&#10;  vpc_access_tags               &#61; optional&#40;list&#40;string&#41;, &#91;&#93;&#41;&#10;&#125;&#41;">object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [datastores_configs](variables.tf#L74) | The CX Agent Studio Datastores configurations. | <code title="map&#40;object&#40;&#123;&#10;  industry_vertical            &#61; optional&#40;string, &#34;GENERIC&#34;&#41;&#10;  content_config               &#61; optional&#40;string, &#34;CONTENT_REQUIRED&#34;&#41;&#10;  solution_types               &#61; optional&#40;list&#40;string&#41;, &#91;&#34;SOLUTION_TYPE_CHAT&#34;&#93;&#41;&#10;  skip_default_schema_creation &#61; optional&#40;bool, true&#41;&#10;  schema_path                  &#61; optional&#40;string&#41;&#10;&#125;&#41;&#41;">map&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;</code> |  | <code title="&#123;&#10;  cx-as-0 &#61; &#123;&#10;    schema_path &#61; &#34;data&#47;datastores&#47;ds-kb&#47;knowledge_base_data_store_schema.json&#34;&#10;  &#125;&#10;&#125;">&#123;&#8230;&#125;</code> |
| [enable_deletion_protection](variables.tf#L91) | Whether deletion protection should be enabled. | <code>bool</code> |  | <code>true</code> |
| [name](variables.tf#L98) | The name of the resources. | <code>string</code> |  | <code>&#34;cx-as-0&#34;</code> |
| [region](variables.tf#L127) | The GCP region where to deploy the resources. | <code>string</code> |  | <code>&#34;europe-west1&#34;</code> |
| [region_discovery_engine](variables.tf#L134) | The GCP region where to deploy the data store and CX Agent Studio App. | <code>string</code> |  | <code>&#34;eu&#34;</code> |
| [service_accounts](variables-fast.tf#L20) | The service accounts created for this stage. | <code title="map&#40;object&#40;&#123;&#10;  email     &#61; string&#10;  iam_email &#61; string&#10;  id        &#61; string&#10;&#125;&#41;&#41;">map&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;</code> |  | <code>&#123;&#125;</code> |
| [service_directory_configs](variables.tf#L154) | The service to create in Service Directory (key is the namespace name). | <code title="map&#40;object&#40;&#123;&#10;  cloud_dns_domain &#61; optional&#40;string&#41;&#10;  endpoints &#61; optional&#40;map&#40;object&#40;&#123;&#10;    address   &#61; string&#10;    port      &#61; number&#10;    create_lb &#61; optional&#40;bool, true&#41;&#10;    metadata  &#61; optional&#40;map&#40;string&#41;, &#123;&#125;&#41;&#10;  &#125;&#41;&#41;, &#123;&#125;&#41;&#10;  services &#61; optional&#40;map&#40;object&#40;&#123;&#10;    endpoints        &#61; list&#40;string&#41;&#10;    openapi_spec     &#61; string&#10;    allowed_ca_certs &#61; optional&#40;list&#40;string&#41;&#41;&#10;    metadata         &#61; optional&#40;map&#40;string&#41;, &#123;&#125;&#41;&#10;  &#125;&#41;&#41;, &#123;&#125;&#41;&#10;&#125;&#41;&#41;">map&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;</code> |  | <code title="&#123;&#10;  example-com &#61; &#123;&#10;    cloud_dns_domain &#61; &#34;example.com&#34;&#10;    endpoints &#61; &#123;&#10;      &#34;onprem&#47;onprem-01&#34; &#61; &#123;&#10;        address &#61; &#34;10.0.0.2&#34;&#10;        port    &#61; 443&#10;      &#125;&#10;    &#125;&#10;    services &#61; &#123;&#10;      onprem &#61; &#123;&#10;        endpoints    &#61; &#91;&#34;onprem-01&#34;&#93;&#10;        openapi_spec &#61; &#34;data&#47;onprem&#47;openapi-spec.yaml&#34;&#10;      &#125;&#10;    &#125;&#10;  &#125;&#10;&#125;">&#123;&#8230;&#125;</code> |
| [subnet_self_links](variables-fast.tf#L32) | Shared VPCs subnet IDs. | <code>map&#40;map&#40;string&#41;&#41;</code> |  | <code>&#123;&#125;</code> |
| [vpc_self_links](variables-fast.tf#L40) | Shared VPC name => self link mappings. | <code>map&#40;string&#41;</code> |  | <code>&#123;&#125;</code> |
| [zones](variables.tf#L191) | The three zones in the region in use. | <code>list&#40;string&#41;</code> |  | <code>&#91;&#34;b&#34;, &#34;c&#34;, &#34;d&#34;&#93;</code> |

## Outputs

| name | description | sensitive |
|---|---|:---:|
| [apps](outputs.tf#L71) | The CX Agent Studio apps. |  |
| [commands](outputs.tf#L81) | Run these commands to complete the deployment. |  |
| [datastores](outputs.tf#L104) | The data stores resource names. |  |
| [deployment_kits](outputs.tf#L111) | The deployment kits of the apps (environment.json, platform toolsets). |  |
<!-- END TFDOC -->
