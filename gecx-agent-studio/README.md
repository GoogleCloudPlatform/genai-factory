# Gemini Enterprise for Customer Experience (GECX) - CX Agent Studio

This factory automates the deployment of a [CX Agent Studio](https://cloud.google.com/products/gemini-enterprise-for-customer-experience/agent-studio) application connected to an unstructured [data store](https://docs.cloud.google.com/customer-engagement-ai/conversational-agents/ps/tool/data-store), backed by [Google Cloud Storage (GCS)](https://cloud.google.com/storage/docs/introduction) buckets.

![Architecture Diagram](./diagram.png)

## Core Components

The deployment includes:

- A **CX Agent Studio** application (`google_ces_app`), deployed with [CXAS SCRAPI](https://github.com/GoogleCloudPlatform/cxas-scrapi) using Terraform-published deployment kits.
- An unstructured **Discovery Engine data store** that indexes and serves content to the agent.
- Dedicated **GCS buckets** (versioned, public access prevention enforced) for deployment kits (`-build`) and knowledge base source documents (`-kb`).

**Security and data governance**
- **PII redaction** enabled by default using Sensitive Data Protection (DLP) inspect and de-identify templates in the matching location (`europe` for `eu`, `us` for `us`).
- **Conversation history export** to a BigQuery dataset and Terraform-managed tables with configurable partition retention.
- Optional **audio recordings** bucket with lifecycle retention, optional conversation **retention window**, and optional customer-managed encryption keys (**CMEK**) for buckets, BigQuery, and data stores.
- An **endpoint control policy** (`google_ces_security_settings`) restricting the origins tools can call directly.
- **Managed internal TLS** backed by a private Certificate Authority Service (CAS) CA and Certificate Manager (no private keys in code or Terraform state).
- **Least-privilege runtime identity** for the sample Cloud Run tool backend (`roles/logging.logWriter` only), Shared VPC subnet restriction org policy, and versioned state bucket.

**Cloud Run (optional)**
- A sample **Cloud Run** instance, privately accessible from CX Agent Studio through an Internal Application Load Balancer and Service Directory, with direct VPC egress. Can be disabled with `cloud_run_config.enable = false`.

**Private on-premises connectivity via Service Directory and Proxy LB**
- **Service Directory** implementing [Private Network Access](https://docs.cloud.google.com/service-directory/docs/private-network-access-overview) connected to an Internal TCP Proxy Load Balancer reaching private IPs on-premises via hybrid NEGs.
- By default, a **host project**, **Shared VPC**, subnet, proxy-only subnet, Private Google Access, and Cloud DNS response policies (or bring your own Shared VPC).
- A **service project** with required APIs, service accounts, and IAM roles.

## Apply the factory

- Navigate to [0-prereqs](0-prereqs/README.md) to provision the GCP project(s), APIs, networking, and IAM roles.
- Navigate to [1-apps](1-apps/README.md) to deploy the platform, data governance controls, and agent application.
- Run the generated deployment commands (`terraform output -raw commands | bash`).
