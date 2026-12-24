# Agent Runtime / Platform and Agent Deployment

This stage is part of the `Agent Runtime` factory.

It performs the following tasks:

- Deploys Agent Runtime with PSC-I. Unless `var.agent_gateway_ids` or `var.network_attachment_id` is set, this stage creates the `ACCEPT_MANUAL` PSC network attachment in `var.project_id` targeting `var.networking_config.subnet`.
- Deploys the agent on Agent Runtime

It is responsible for deploying resources inside the service project you created in the [0-prereqs stage](../0-prereqs/README.md) or in an existing project.

## Deploy the stage

This assumes you have created a project by leveraging the [0-prereqs](../0-prereqs) stage.

```shell
terraform init
terraform apply

# If you want to deploy the ADK+A2A agent, run:
terraform apply \
  -var='agent_runtime_config={"class_methods": "apps/adk-a2a/class-methods.json"}' \
  -var='source_config={"app_path": "./apps/adk-a2a"}'

# Follow the commands in the output.
```

## Query the agents

Once you deploy the agents, use these sample commands to test them:

- [ADK](./apps/adk/README.md)
- [A2A](./apps/adk-a2a/README.md)

## Govern the agent traffic with Agent Gateway

Set `var.agent_gateway_ids` to route the agent traffic through an [Agent Gateway](https://docs.cloud.google.com/gemini-enterprise-agent-platform/govern/gateways/agent-gateway-overview): `egress` governs the calls the agent makes, `ingress` the calls it receives. Both are optional, and the agent runs without either of them.

Gateway ids come from the `agent_gateway_ids` output of the [ge-agent-platform](../../ge-agent-platform/README.md) factory:

```hcl
agent_gateway_ids = {
  egress = "projects/my-project/locations/europe-west1/agentGateways/geap"
}
```

An egress gateway only lets the agent reach destinations it is authorized for. Grant that authorization in the `ge-agent-platform` stage, naming the agent by the `agent_identity` output of this stage. When this stage deploys in a different project from `ge-agent-platform`, add this project's numeric project number (`var.number`) to `var.agent_gateway_config.consumer_project_numbers` in `ge-agent-platform/1-apps` so the Vertex AI service agent can read the gateway during deployment.

> [!IMPORTANT]
> PSC-I and Agent Gateway are mutually exclusive. The API rejects `psc_interface_config` and `agent_gateway_config` together. Setting `var.agent_gateway_ids` therefore turns PSC-I off, and the agent reaches your VPC through the connectivity template of the gateway instead of through its own network attachment.

## Agent identity

The stage deploys the agent with an [agent identity](https://docs.cloud.google.com/gemini-enterprise-agent-platform/scale/runtime/agent-identity) (`identity_type = "AGENT_IDENTITY"`), which Agent Runtime creates together with the agent. The `agent_identity` output returns it as a `principal://` IAM principal.

The platform grants the agents in the project a default set of roles, such as writing logs and traces and calling models. This stage grants the agent identity the one additional role it needs to use Firestore, `roles/datastore.user`. As the identity only exists once the agent is created, the grant is made in this stage, and the [0-prereqs](../0-prereqs/README.md) stage only lets the stage service account grant that role.

> [!NOTE]
> The role is granted right after the agent is created, and it can take a few minutes to propagate. Until then, queries after a fresh deploy may fail with `403 PERMISSION_DENIED` from Firestore, sometimes intermittently: wait a few minutes and retry.

### Direct model access

The default roles include `aiplatform.endpoints.predict`, so every agent in the project can call models directly. With one agent per project, as in this factory, there is nothing to restrict.

If the project also hosts agents that must not call models directly, for example because they go through a central model proxy, use an [IAM deny policy](https://docs.cloud.google.com/iam/docs/deny-overview). Removing the default role isn't enough, as the platform can grant it again when the next agent is deployed. You can add the policy to the [project file](../0-prereqs/data/projects/service-01.yaml) of the 0-prereqs stage:

```yaml
iam_deny_policies:
  agents-direct-inference:
    rules:
      - description: Only approved agents can call models directly.
        denied_principals:
          - principalSet://agents.global.org-ORGANIZATION_ID.system.id.goog/attribute.platformContainer/aiplatform/projects/PROJECT_NUMBER
        denied_permissions:
          - aiplatform.googleapis.com/endpoints.predict
        # Agents that can still call models: use the value of
        # the agent_identity output of this stage.
        exception_principals:
          - principal://agents.global.org-ORGANIZATION_ID.system.id.goog/resources/aiplatform/projects/PROJECT_NUMBER/locations/REGION/reasoningEngines/AGENT_ID
```

Creating deny policies requires `roles/iam.denyAdmin` on the organization. Keep all the exceptions of a project in one policy: deny policies are evaluated independently, so agents that are each the only exception of their own policy block each other. Re-creating an agent changes its identity, so update the exceptions when you do.

### Runtime-bound tokens and model location

Agent Runtime gives agent identities runtime-bound (certificate-bound) tokens by default, and these tokens need mTLS. The multi-regional Vertex AI endpoints (`aiplatform.eu.rep.googleapis.com` and `aiplatform.us.rep.googleapis.com`) don't support mTLS yet (b/516639695, b/543491384). To keep model calls in a multi-region by default, the stage sets `model_location = "eu"` and turns runtime-bound tokens off (`enable_runtime_bound_token = false`).

For deployments in the US, set the model location to `us`:

```hcl
agent_runtime_config = {
  model_location = "us"
}
```

To use runtime-bound tokens, call models through the global endpoint, which supports mTLS:

```hcl
agent_runtime_config = {
  enable_runtime_bound_token = true
  model_location             = "global"
}
```

The sample agents need no code changes for either setup: their Firestore clients switch to `firestore.mtls.googleapis.com` when mTLS is active.

## Re-deploy or update the agent

By default, this stage deploys the agent only once because we set `managed = false` in the agent module. This setting allows you to use Terraform to manage the infrastructure while deploying the agent's code through your own application pipelines.

To trigger a deployment with Terraform while `managed = false`, delete the existing `tar.gz` agent file in `1-apps` and instruct Terraform to explicitly re-deploy the agent:

```hcl
terraform apply -replace module.agent.google_vertex_ai_reasoning_engine.unmanaged[0]
```

You can also deploy the agent by using the commands returned in the Terraform output.

Alternatively, if you set `managed = true` to fully control the deployment via Terraform, Terraform re-creates the agent every time you modify the code and apply the changes. In this case, the automatic recreation occurs because the name of the source `tar.gz` archive is the hash of all files in the agent's source directory.

## Manage prerequisites independently

The [0-prereqs stage](../0-prereqs/README.md) generates the necessary Terraform input files for this stage. If you manage prerequisites independently (without the [0-prereqs stage](../0-prereqs/README.md)), you'll need to manually set values for your variables in a `terraform.tfvars` file (by following what is defined in [variables.tf](./variables.tf)), and provide a `providers.tf` file.

You can look at the template files ([1](../0-prereqs/templates/providers.tf.tpl), [2](../0-prereqs/templates/terraform.auto.tfvars.tpl)) and the [outputs.tf](../0-prereqs/outputs.tf) of the [0-prereqs](../0-prereqs/README.md) stage for more details about the structure of these files.

Do not edit the `variables-fast.tf` file. It needs to reflect FAST standards and it is used for integrating with FAST only.

### Working with Fabric FAST

This stage is fully compatible with the latest tagged version of [Fabric FAST](https://github.com/GoogleCloudPlatform/cloud-foundation-fabric/tree/master/fast).
You can create your host project and network resources by using your FAST networking stage, and your service project by using your own FAST project factory.
Once you have completed these operations, create your `providers.tf` file and make sure you drop your `auto.tfvars.json` files from FAST inside this folder. Finally, create your `terraform.tfvars` file and reference the keys of the maps imported from FAST.

Do not edit the `variables-fast.tf` file, as it needs to reflect FAST standard variable names.
<!-- BEGIN TFDOC -->
## Variables

| name | description | type | required | default |
|---|---|:---:|:---:|:---:|
| [networking_config](variables.tf#L79) | The networking configuration. For vpc and subnet, pass full resource IDs or FAST keys such as 'main' (or '$networks:main') and 'main/europe-west1/default' (or '$subnets:main/europe-west1/default') from var.vpc_self_links and var.subnet_self_links. | <code title="object&#40;&#123;&#10;  subnet &#61; optional&#40;string&#41;&#10;  vpc    &#61; string&#10;&#125;&#41;">object&#40;&#123;&#8230;&#125;&#41;</code> | ✓ |  |
| [number](variables.tf#L88) | The project number where to create the resources. | <code>string</code> | ✓ |  |
| [prefix](variables.tf#L94) | The unique name prefix to be used for all global unique resources. | <code>string</code> | ✓ |  |
| [project_id](variables.tf#L100) | The project ID where to create the resources. | <code>string</code> | ✓ |  |
| [proxy_config](variables.tf#L106) | The proxy configuration. | <code title="object&#40;&#123;&#10;  ip_address &#61; string&#10;  port       &#61; number&#10;&#125;&#41;">object&#40;&#123;&#8230;&#125;&#41;</code> | ✓ |  |
| [region](variables.tf#L115) | The GCP region where to deploy the resources. | <code>string</code> | ✓ |  |
| [service_account_emails](variables.tf#L122) | The service account emails. | <code>map&#40;string&#41;</code> | ✓ |  |
| [agent_gateway_ids](variables.tf#L15) | The ids of the Agent Gateways governing the traffic to (ingress) and from (egress) the agent. Deploy them with the ge-agent-platform factory. Setting either turns PSC-I off, as the API rejects the two together: the agent then reaches the VPC through the connectivity template of the gateway. | <code title="object&#40;&#123;&#10;  egress  &#61; optional&#40;string&#41;&#10;  ingress &#61; optional&#40;string&#41;&#10;&#125;&#41;">object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [agent_runtime_config](variables.tf#L25) | The agent configuration. | <code title="object&#40;&#123;&#10;  agent_framework &#61; optional&#40;string, &#34;google-adk&#34;&#41;&#10;  auth_config &#61; optional&#40;object&#40;&#123;&#10;    allowed_oauth_client_ids &#61; optional&#40;list&#40;string&#41;, &#91;&#93;&#41;&#10;    expected_iap_audience    &#61; optional&#40;string&#41;&#10;    expected_oidc_audience   &#61; optional&#40;string&#41;&#10;  &#125;&#41;, &#123;&#125;&#41;&#10;  class_methods              &#61; optional&#40;string&#41;&#10;  enable_adk_msg_capture     &#61; optional&#40;bool, false&#41;&#10;  enable_adk_telemetry       &#61; optional&#40;bool, true&#41;&#10;  enable_psc_i               &#61; optional&#40;bool, true&#41;&#10;  enable_runtime_bound_token &#61; optional&#40;bool, false&#41;&#10;  max_instances              &#61; optional&#40;number, 5&#41;&#10;  min_instances              &#61; optional&#40;number, 1&#41;&#10;  model_location             &#61; optional&#40;string, &#34;eu&#34;&#41;&#10;  python_version             &#61; optional&#40;string, &#34;3.13&#34;&#41;&#10;&#125;&#41;">object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [dns_peering_configs](variables.tf#L48) | DNS peering configurations for the Agent Runtime network. | <code title="map&#40;object&#40;&#123;&#10;  target_network_name &#61; optional&#40;string&#41;&#10;  target_project_id   &#61; optional&#40;string&#41;&#10;&#125;&#41;&#41;">map&#40;object&#40;&#123;&#8230;&#125;&#41;&#41;</code> |  | <code title="&#123;&#10;  &#34;.&#34; &#61; &#123;&#125;&#10;&#125;">&#123;&#8230;&#125;</code> |
| [enable_deletion_protection](variables.tf#L59) | Whether deletion protection should be enabled. | <code>bool</code> |  | <code>true</code> |
| [name](variables.tf#L66) | The name of the agent. | <code>string</code> |  | <code>&#34;agent-0&#34;</code> |
| [network_attachment_id](variables.tf#L73) | Optional existing PSC-I network attachment ID. When null and var.agent_gateway_ids is unset, this stage creates a network attachment in var.project_id targeting var.networking_config.subnet. | <code>string</code> |  | <code>null</code> |
| [source_config](variables.tf#L128) | The source file configurations. | <code title="object&#40;&#123;&#10;  app_path          &#61; optional&#40;string, &#34;.&#47;apps&#47;adk&#34;&#41;&#10;  entrypoint_module &#61; optional&#40;string, &#34;agent&#34;&#41;&#10;  entrypoint_object &#61; optional&#40;string, &#34;agent&#34;&#41;&#10;  requirements_path &#61; optional&#40;string, &#34;requirements.txt&#34;&#41;&#10;&#125;&#41;">object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [subnet_self_links](variables-fast.tf#L18) | Shared VPCs subnet IDs. | <code>map&#40;map&#40;string&#41;&#41;</code> |  | <code>&#123;&#125;</code> |
| [vpc_self_links](variables-fast.tf#L26) | Shared VPC name => self link mappings. | <code>map&#40;string&#41;</code> |  | <code>&#123;&#125;</code> |

## Outputs

| name | description | sensitive |
|---|---|:---:|
| [agent_id](outputs.tf#L15) | The Agent Runtime agent id. |  |
| [agent_identity](outputs.tf#L20) | The IAM principal the agent calls other services with. Use it in the Agent Registry IAM bindings of the ge-agent-platform factory. |  |
| [commands](outputs.tf#L25) | Run the following commands when the deployment finalize the setup, deploy and test your agent. |  |
<!-- END TFDOC -->
