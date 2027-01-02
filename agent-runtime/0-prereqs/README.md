# Agent Runtime / Prerequisites

This stage is part of the `Agent Runtime` factory.

It performs the following tasks:

- Sets up GCP projects.
- Activates the required APIs.
- Creates service accounts.
- Grants required roles to identities (users, service agents, and service accounts).
- Creates the required networking stack by default (this can be disabled). The stack typically includes a host project, a Shared VPC, subnets, firewall policies and rules, and DNS response policies.

This stage leverages the Cloud Foundation Fabric [project-factory module](https://github.com/GoogleCloudPlatform/cloud-foundation-fabric/tree/master/modules/project-factory).

The [host](data/projects/host.yaml) and [service](data/projects/service-01.yaml) YAML files contain the definition of these resources.

## Required roles

To execute this stage, you need these roles:

- `roles/resourcemanager.projectCreator` on the organization or folder where you will create the project.
- `roles/billing.user` on the billing account you wish to use.

Alternatively, you can grant the more permissive `roles/owner` role on the organization or folder.

If you create the networking stack using this stage, you must also grant yourself the `roles/compute.xpnAdmin` role on the organization or folder.

If you configure `iam_deny_policies` in the [service project file](data/projects/service-01.yaml), for example to [restrict direct model access](../1-apps/README.md#direct-model-access), you also need the `roles/iam.denyAdmin` role on the organization to create, update, and delete the policy. This role can't be granted at the project level.

## Deploy the stage

> [!NOTE]
> Ensure your Application Default Credentials have a quota project with `orgpolicy.googleapis.com` enabled (`gcloud auth application-default set-quota-project <existing-project>`) before running `terraform apply`, so `orgpolicy.googleapis.com` calls do not fall back to the default SDK project.

```shell
cp terraform.tfvars.sample terraform.tfvars

# Replace prefix, billing account and parent.

terraform init
terraform apply
```

> [!NOTE]
> After `terraform apply` finishes, wait ~60s for the `roles/iam.serviceAccountTokenCreator` binding on `iac-rw` to propagate before running `1-apps`.

You should now see the `providers.tf` and `terraform.auto.tfvars` files in the [1-apps folder](../1-apps/README.md). Enter the [1-apps folder](../1-apps/README.md) to proceed with the deployment.

## Manage prerequisites independently

Skip this stage if you prefer to create the prerequisites using your own workflow.

This factory integrates seamlessly with the latest version of [Fabric FAST](https://github.com/GoogleCloudPlatform/cloud-foundation-fabric/tree/master/fast). You can leverage the Shared VPCs created in your networking stage and the projects created in your project factory.

Alternatively, use your own tooling to create these resources.

In either case, extract the necessary configurations from the [host](data/projects/host.yaml) and [service](data/projects/service-01.yaml) project definition YAML files, create the resources and move to the [1-apps folder](../1-apps/README.md).

Remember, in this case you will need to input your VPC and subnet ids (and optionally the network attachment id, if you pre-create it instead of letting `1-apps` create one in the service project) in the `terraform.auto.tfvars` used by [1-apps](../1-apps/README.md).

## Create the service project only

You can create the service project only, and do not create the networking stack by using this configuration:

```hcl
networking_config = {
  create          = false
  host_project_id = "my-existing-host-project-id"
  # Optional: omit to let 1-apps create the attachment in the service project.
  network_attachment_name = "my-na"
  subnet = {
    name = "my-existing-subnet"
  }
  subnet_proxy_only = {
    name = "my-existing-proxy-only-subnet"
  }
  vpc_name = "my-existing-network"
}
```

This is useful if your networking stack (shared VPC, subnet, network attachment, proxy) are created and managed by someone else, outside the factory.
<!-- BEGIN TFDOC -->
## Variables

| name | description | type | required | default |
|---|---|:---:|:---:|:---:|
| [prefix](variables.tf#L63) | The name prefix to use for resources with a globally unique name. | <code>string</code> | ✓ |  |
| [project_config](variables.tf#L69) | The project configuration. | <code title="object&#40;&#123;&#10;  billing_account_id &#61; optional&#40;string&#41;&#10;  parent             &#61; optional&#40;string&#41;&#10;&#125;&#41;">object&#40;&#123;&#8230;&#125;&#41;</code> | ✓ |  |
| [enable_deletion_protection](variables.tf#L15) | Whether deletion protection should be enabled. | <code>bool</code> |  | <code>true</code> |
| [enable_iac_sa_impersonation](variables.tf#L22) | Whether the user running this module should be granted serviceAccountTokenCreator on the IaC service account. | <code>bool</code> |  | <code>true</code> |
| [networking_config](variables.tf#L28) | The networking configuration. | <code title="object&#40;&#123;&#10;  create                  &#61; optional&#40;bool, true&#41;&#10;  host_project_id         &#61; optional&#40;string, &#34;prj-host-0&#34;&#41;&#10;  network_attachment_name &#61; optional&#40;string&#41;&#10;  proxy_config &#61; optional&#40;object&#40;&#123;&#10;    ip_address &#61; optional&#40;string, &#34;10.0.0.100&#34;&#41;&#10;    port       &#61; optional&#40;number, 443&#41;&#10;    policy_rules &#61; optional&#40;map&#40;object&#40;&#123;&#10;      priority        &#61; number&#10;      session_matcher &#61; string&#10;      allow           &#61; optional&#40;bool, true&#41;&#10;      &#125;&#41;&#41;, &#123;&#10;      host-0 &#61; &#123;&#10;        priority        &#61; 1000&#10;        allow           &#61; true&#10;        session_matcher &#61; &#34;host&#40;&#41; &#61;&#61; &#39;api.frankfurter.dev&#39;&#34;&#10;      &#125;&#10;    &#125;&#41;&#10;  &#125;&#41;, &#123;&#125;&#41;&#10;  subnet &#61; optional&#40;object&#40;&#123;&#10;    ip_cidr_range &#61; optional&#40;string, &#34;10.0.0.0&#47;24&#34;&#41;&#10;    name          &#61; optional&#40;string, &#34;sub-0&#34;&#41;&#10;  &#125;&#41;, &#123;&#125;&#41;&#10;  subnet_proxy_only &#61; optional&#40;object&#40;&#123;&#10;    ip_cidr_range &#61; optional&#40;string, &#34;10.20.0.0&#47;24&#34;&#41;&#10;    name          &#61; optional&#40;string, &#34;proxy-only-sub-0&#34;&#41;&#10;  &#125;&#41;, &#123;&#125;&#41;&#10;  vpc_name &#61; optional&#40;string, &#34;net-0&#34;&#41;&#10;&#125;&#41;">object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [region](variables.tf#L85) | The GCP region where to deploy the resources. | <code>string</code> |  | <code>&#34;europe-west1&#34;</code> |

## Outputs

| name | description | sensitive |
|---|---|:---:|
| [buckets](outputs.tf#L87) | Created buckets. |  |
| [networking_config](outputs.tf#L92) | The networking configuration. |  |
| [projects](outputs.tf#L97) | Created projects. |  |
| [region](outputs.tf#L102) | The region where to create the resources. |  |
| [service_accounts](outputs.tf#L107) | Created service accounts. |  |
<!-- END TFDOC -->
