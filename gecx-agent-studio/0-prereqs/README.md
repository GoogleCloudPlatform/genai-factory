# Gemini Enterprise for Customer Experience (GECX) - CX Agent Studio / Prerequisites stage

This stage is part of the `# Gemini Enterprise for Customer Experience (GECX) - CX Agent Studio` factory.

It performs the following tasks:

- Sets up GCP projects.
- Activates the required APIs (including Certificate Authority Service, Sensitive Data Protection, and BigQuery).
- Creates service accounts:
  - `iac-rw`: used to run the [1-apps](../1-apps/README.md) stage (Terraform) and to deploy agents and data store documents.
  - `gecx-as-0`: used by the sample Cloud Run tool backend (`roles/logging.logWriter` only).
- Grants required roles to identities (users, service agents, and service accounts).
- Enables versioning and public access prevention on the Terraform state bucket.
- Creates the required networking stack by default (this can be disabled). The stack typically includes a host project, a Shared VPC, a subnet, a proxy-only subnet, and DNS response policies.

This stage leverages the Cloud Foundation Fabric [project-factory module](https://github.com/GoogleCloudPlatform/cloud-foundation-fabric/tree/master/modules/project-factory).

The [project](data/projects/service-01.yaml) YAML file contains the definition of these resources.

## Required roles

To execute this stage, you need these roles:

- `roles/resourcemanager.projectCreator` on the organization or folder where you will create the project.
- `roles/billing.user` on the billing account you wish to use.

Alternatively, you can use the more permissive `roles/owner` on the organization or folder.

If you create the networking stack using this stage, you must also grant yourself the `roles/compute.xpnAdmin` role on the organization or folder.

## Deploy the stage

```shell
cp terraform.tfvars.sample terraform.tfvars

# Replace prefix, billing account and parent.

terraform init
terraform apply
```

> [!NOTE]
> After `terraform apply` finishes, wait ~60s for the `roles/iam.serviceAccountTokenCreator` binding on `iac-rw` to propagate before running `1-apps`.

You should now see the `providers.tf` and `terraform.auto.tfvars` files in the [1-apps folder](../1-apps/README.md). Enter the [1-apps folder](../1-apps/README.md) to proceed with the deployment.
<!-- BEGIN TFDOC -->
## Variables

| name | description | type | required | default |
|---|---|:---:|:---:|:---:|
| [prefix](variables.tf#L56) | The name prefix to use for resources with a globally unique name. | <code>string</code> | ✓ |  |
| [project_config](variables.tf#L62) | The project configuration. | <code title="object&#40;&#123;&#10;  billing_account_id &#61; optional&#40;string&#41;&#10;  parent             &#61; optional&#40;string&#41;&#10;&#125;&#41;">object&#40;&#123;&#8230;&#125;&#41;</code> | ✓ |  |
| [enable_deletion_protection](variables.tf#L15) | Whether deletion protection should be enabled. | <code>bool</code> |  | <code>true</code> |
| [enable_iac_sa_impersonation](variables.tf#L22) | Whether the user running this module should be granted serviceAccountTokenCreator on the automation service account. | <code>bool</code> |  | <code>true</code> |
| [networking_config](variables.tf#L28) | The networking configuration. | <code title="object&#40;&#123;&#10;  create              &#61; optional&#40;bool, true&#41;&#10;  host_project_id     &#61; optional&#40;string, &#34;prj-host-0&#34;&#41;&#10;  host_project_number &#61; optional&#40;number&#41;&#10;  subnet &#61; optional&#40;object&#40;&#123;&#10;    ip_cidr_range &#61; optional&#40;string, &#34;10.0.0.0&#47;24&#34;&#41;&#10;    name          &#61; optional&#40;string, &#34;sub-0&#34;&#41;&#10;  &#125;&#41;, &#123;&#125;&#41;&#10;  subnet_proxy_only &#61; optional&#40;object&#40;&#123;&#10;    ip_cidr_range &#61; optional&#40;string, &#34;10.20.0.0&#47;24&#34;&#41;&#10;    name          &#61; optional&#40;string, &#34;proxy-only-sub-0&#34;&#41;&#10;  &#125;&#41;, &#123;&#125;&#41;&#10;  vpc_name &#61; optional&#40;string, &#34;net-0&#34;&#41;&#10;&#125;&#41;">object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [region](variables.tf#L78) | The region where to create the buckets. | <code>string</code> |  | <code>&#34;europe-west1&#34;</code> |

## Outputs

| name | description | sensitive |
|---|---|:---:|
| [buckets](outputs.tf#L66) | Created buckets. |  |
| [networking_config](outputs.tf#L71) | The networking configuration. |  |
| [prefix](outputs.tf#L76) | The unique name prefix to be used for all global unique resources. |  |
| [projects](outputs.tf#L81) | Created projects. |  |
| [service_accounts](outputs.tf#L86) | Created service accounts. |  |
<!-- END TFDOC -->
