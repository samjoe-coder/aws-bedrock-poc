# AWS Bedrock RBAC Chatbot POC

This repository contains a working proof of concept for an internal department-aware chatbot built on managed AWS retrieval primitives. The stack keeps Cognito-based access control, removes Lex and the custom embedding pipeline, and uses Bedrock Knowledge Bases backed by Amazon S3 Vectors.

## What gets deployed

- CloudFront plus S3 for the static frontend.
- Amazon Cognito user pool, hosted UI, and department groups.
- A post-confirmation Lambda trigger that maps the selected departments to Cognito groups.
- API Gateway HTTP API with a JWT authorizer.
- A chat Lambda that performs metadata routing, authorization checks, Bedrock Knowledge Base retrieval, and final answer generation.
- An S3 bucket that stores the source documents and their metadata sidecars.
- An Amazon Bedrock Knowledge Base with Bedrock-managed parsing and chunking.
- An Amazon S3 Vectors bucket and index used by the knowledge base.

## Architecture summary

The retrieval path is intentionally simple:

1. Cognito groups define the departments a user is allowed to search.
2. The chat Lambda inspects the question and infers optional routing hints such as department, document type, audience, and likely topic keywords.
3. The Lambda calls the Bedrock Knowledge Base `Retrieve` API with a filter that is always constrained to the user's allowed departments.
4. The best passages are sent to Bedrock Runtime for final answer generation.

Routing is not the security boundary. Metadata routing only narrows the search inside the caller's allowed department set. If the question is ambiguous, the Lambda broadens retrieval across all authorized departments instead of guessing a single one.

### Example

If an Engineering user asks, "What is the performance feedback of John Doe?":

1. The JWT says the user belongs to `engineering`.
2. The router may infer an HR-style topic.
3. The retrieval filter is still limited to `engineering` because that is the only authorized department.
4. No HR documents are retrieved.
5. The Lambda returns the restricted response instead of generating from unauthorized content.

## Knowledge base data model

The corpus is generated locally from the repository script and contains mixed-format synthetic documents across HR, Engineering, IT, and Finance.

- Content formats: Markdown, text, JSON, CSV, and HTML.
- Each source document has a sidecar file named `filename.ext.metadata.json`.
- The metadata sidecars carry the filterable attributes used by the Lambda:
  - `department`
  - `doc_type`
  - `audience`

The repository includes a generator script at [scripts/generate-seed-data.ps1](scripts/generate-seed-data.ps1). The generated `seed-data/` folder is intentionally not committed, so a fresh clone must regenerate it locally before deployment.

Example:

```powershell
.\scripts\generate-seed-data.ps1 -Variant "rich-v1"
```

## Prerequisites

- Terraform 1.6 or newer.
- AWS credentials with permission to create Cognito, Lambda, API Gateway, CloudFront, S3, IAM, Bedrock Knowledge Base resources, and Amazon S3 Vectors resources.
- Bedrock model access enabled in the target account for:
  - `amazon.nova-lite-v1:0`
  - `amazon.titan-embed-text-v2:0`
- A region that supports the Bedrock Knowledge Base and Amazon S3 Vectors resources used here.

## AWS authentication for Terraform

Terraform uses the normal AWS credential chain. For local development, a named profile in the shared credentials file is the cleanest option.

Windows locations:

- `%UserProfile%\.aws\credentials`
- `%UserProfile%\.aws\config`

Example credentials file:

```ini
[bedrock-poc-deployer]
aws_access_key_id = YOUR_ACCESS_KEY_ID
aws_secret_access_key = YOUR_SECRET_ACCESS_KEY
```

Example config file:

```ini
[profile bedrock-poc-deployer]
region = us-east-1
output = json
```

Example local tfvars file:

```hcl
aws_profile = "bedrock-poc-deployer"
aws_region  = "us-east-1"
```

If you need a non-default credentials file:

```hcl
aws_profile                 = "bedrock-poc-deployer"
aws_shared_credentials_file = "C:/Users/your-user/.aws/credentials"
aws_region                  = "us-east-1"
```

## IAM permissions for the Terraform deployer

The deployer needs create, update, tag, and delete permissions for the services in this stack. A starter policy template is included at [iam/terraform-deployer-policy.json](iam/terraform-deployer-policy.json).

Recommended flow:

1. Create a dedicated deployer identity.
2. Attach the starter policy or a broader temporary policy if you are only validating the POC.
3. Store credentials only in the local AWS profile.
4. Point Terraform at that profile through `aws_profile`.

The deployer does not need runtime permissions for chat requests. Terraform creates the execution roles used by Lambda and Bedrock.

## Deploy

From [terraform](terraform):

```powershell
..\scripts\generate-seed-data.ps1 -Variant "rich-v1"
terraform init
terraform apply
```

The first command is required on a fresh clone because `seed-data/` is generated locally and not stored in git.

After apply completes, capture these outputs:

- `website_url`
- `api_base_url`
- `health_url`
- `knowledge_base_id`
- `knowledge_base_data_source_id`

If you are migrating from the earlier custom-RAG version of this repo, Terraform will plan to remove the old Lex, DynamoDB, and ingest Lambda resources.

## Readiness after apply

`terraform apply` can finish before the knowledge base finishes ingesting the uploaded documents. Use the `health_url` output to check readiness.

Expected behavior:

- The frontend can load before retrieval is ready.
- The health payload reports knowledge base ingestion status and scan counts.
- Chat quality will improve only after the ingestion job reaches a terminal success state.

## Test plan

1. Open the `website_url` output.
2. Create an Engineering user and request only Engineering access.
3. Sign in through the Cognito hosted UI.
4. Wait until `health_url` reports a successful or complete knowledge base sync.
5. Ask: `How do we deploy the customer API?`
6. Ask: `What is the performance feedback of John Doe?`
7. Confirm the first answer cites Engineering material and the second request is denied.

## Repository layout

- [terraform](terraform) contains the infrastructure stack.
- [frontend](frontend) contains the static web application.
- [lambda](lambda) contains the chat handler, shared retrieval helpers, and Cognito trigger.
- [seed-data](seed-data) is a generated local folder containing the mixed-format synthetic corpus and metadata sidecars.
- [scripts](scripts) contains the corpus generator used to recreate `seed-data/`.
- [COST_ANALYSIS.md](COST_ANALYSIS.md) summarizes the cost model for the managed KB approach.

## Tradeoffs and limitations

- Department access in this demo is still self-selected during sign-up and then auto-granted. Production should integrate with authoritative identity data or an approval workflow.
- The router is keyword-driven and intentionally simple. Authorization is strong, but relevance quality still depends on corpus quality and metadata quality.
- Knowledge base ingestion is asynchronous, so the app is not fully ready the moment infrastructure finishes creating.
- The frontend remains intentionally lightweight and does not store multi-turn conversation history.

## Recommended next steps

1. Replace self-service department assignment with an identity-governed entitlement source.
2. Add conversation audit logging and optional feedback capture.
3. Introduce a more formal metadata authoring workflow before loading real internal documents.
