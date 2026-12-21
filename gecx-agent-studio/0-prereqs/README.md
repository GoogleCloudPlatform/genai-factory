# Gemini Enterprise for Customer Experience (GECX) - CX Agent Studio / Prerequisites stage

This stage is part of the `# Gemini Enterprise for Customer Experience (GECX) - CX Agent Studio` factory.

It performs the following tasks:

- Sets up GCP projects.
- Activates the required APIs (including Certificate Authority Service, Sensitive Data Protection, BigQuery, and Cloud Monitoring).
- Creates service accounts:
  - `iac-rw`: used to run the [1-apps](../1-apps/README.md) stage (Terraform) and to deploy agents and data store documents.
  - `gecx-as-0`: used by the sample Cloud Run tool backend (`roles/logging.logWriter` only).
- Grants required roles to identities (users, service agents, and service accounts).
- Enables Data Access audit logs (`ADMIN_READ`) for Sensitive Data Protection (DLP), required to detect PII redaction failures, and for CX Agent Studio (agent exports and configuration reads).
- Enables versioning and public access prevention on the Terraform state bucket.
- Optionally creates an IAM deny policy protecting the PII redaction templates and the endpoint control policy.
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

## Protect the governance controls

CX Agent Studio redaction fails open: if a DLP template referenced by an app is deleted or not readable, conversations are stored unredacted. The `1-apps` stage alerts on redaction failures and on changes made outside Terraform. To also prevent them, enable the IAM deny policy so that only `iac-rw` and the break-glass principals you list can change or delete the redaction templates and the endpoint control policy, even if other principals are project owners:

```hcl
governance_deny_policy = {
  enabled = true
  exception_principals = [
    "principalSet://goog/group/security-admins@example.com",
  ]
}
```

Creating deny policies requires `roles/iam.denyAdmin` on the organization.

## Audit logs

This stage enables the Data Access audit logs (`ADMIN_READ`) of:

- `dlp.googleapis.com`: CX Agent Studio calls DLP with the app templates for every turn. These logs are the only signal of redaction failures, used by the alert in `1-apps`.
- `ces.googleapis.com`: agent exports and configuration reads.

The `DATA_READ` logs of `ces.googleapis.com` are not enabled: they would also copy the conversations read through the API into the audit logs.
<!-- BEGIN TFDOC -->
## Variables

| name | description | type | required | default |
|---|---|:---:|:---:|:---:|
| [prefix](variables.tf#L75) | The name prefix to use for resources with a globally unique name. | <code>string</code> | ✓ |  |
| [project_config](variables.tf#L81) | The project configuration. | <code title="object&#40;&#123;&#10;  billing_account_id &#61; optional&#40;string&#41;&#10;  parent             &#61; optional&#40;string&#41;&#10;&#125;&#41;">object&#40;&#123;&#8230;&#125;&#41;</code> | ✓ |  |
| [enable_deletion_protection](variables.tf#L15) | Whether deletion protection should be enabled. | <code>bool</code> |  | <code>true</code> |
| [enable_iac_sa_impersonation](variables.tf#L22) | Whether the user running this module should be granted serviceAccountTokenCreator on the automation service account. | <code>bool</code> |  | <code>true</code> |
| [governance_deny_policy](variables.tf#L28) | IAM deny policy that prevents principals other than the iac-rw service account and the listed exceptions from changing or deleting the PII redaction templates and the tools endpoint control policy. Creating it requires roles/iam.denyAdmin on the organization. | <code title="object&#40;&#123;&#10;  enabled &#61; optional&#40;bool, false&#41;&#10;  exception_principals &#61; optional&#40;list&#40;string&#41;, &#91;&#93;&#41;&#10;&#125;&#41;">object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [networking_config](variables.tf#L47) | The networking configuration. | <code title="object&#40;&#123;&#10;  create              &#61; optional&#40;bool, true&#41;&#10;  host_project_id     &#61; optional&#40;string, &#34;prj-host-0&#34;&#41;&#10;  host_project_number &#61; optional&#40;number&#41;&#10;  subnet &#61; optional&#40;object&#40;&#123;&#10;    ip_cidr_range &#61; optional&#40;string, &#34;10.0.0.0&#47;24&#34;&#41;&#10;    name          &#61; optional&#40;string, &#34;sub-0&#34;&#41;&#10;  &#125;&#41;, &#123;&#125;&#41;&#10;  subnet_proxy_only &#61; optional&#40;object&#40;&#123;&#10;    ip_cidr_range &#61; optional&#40;string, &#34;10.20.0.0&#47;24&#34;&#41;&#10;    name          &#61; optional&#40;string, &#34;proxy-only-sub-0&#34;&#41;&#10;  &#125;&#41;, &#123;&#125;&#41;&#10;  vpc_name &#61; optional&#40;string, &#34;net-0&#34;&#41;&#10;&#125;&#41;">object&#40;&#123;&#8230;&#125;&#41;</code> |  | <code>&#123;&#125;</code> |
| [region](variables.tf#L97) | The region where to create the buckets. | <code>string</code> |  | <code>&#34;europe-west1&#34;</code> |

## Outputs

| name | description | sensitive |
|---|---|:---:|
| [buckets](outputs.tf#L66) | Created buckets. |  |
| [networking_config](outputs.tf#L71) | The networking configuration. |  |
| [prefix](outputs.tf#L76) | The unique name prefix to be used for all global unique resources. |  |
| [projects](outputs.tf#L81) | Created projects. |  |
| [service_accounts](outputs.tf#L86) | Created service accounts. |  |
<!-- END TFDOC -->
