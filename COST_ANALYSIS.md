# Cost Analysis

This POC now uses a managed retrieval path: Bedrock Knowledge Bases, Bedrock-managed parsing and chunking, Amazon S3 Vectors, and Bedrock Runtime for final generation. That changes the cost shape materially compared to the earlier Lex plus custom-ingest design.

## What matters now

There are three meaningful cost buckets in this version of the stack:

1. Knowledge base ingestion when documents or metadata change.
2. Knowledge base retrieval plus generation on each chat request.
3. Ongoing storage for source files and vectorized chunks.

CloudFront, S3 static hosting, Cognito, API Gateway, and small Lambda usage should remain secondary cost factors for a POC-sized rollout.

## Pricing guidance

Exact prices vary by region and AWS continues to evolve Bedrock Knowledge Base and S3 Vectors pricing. Treat this file as a cost-shape guide, not a quote. Before approval, re-check current AWS pricing for:

- Amazon Bedrock Knowledge Bases
- Amazon Bedrock model inference
- Amazon S3 Vectors
- AWS Lambda, API Gateway, S3, and CloudFront

## Cost shape by lifecycle

### 1. Ingestion and sync cost

This cost occurs when the source corpus changes.

In the current design, a sync can trigger:

- document parsing
- chunking
- embedding generation
- vector writes into S3 Vectors
- metadata document scans

Conceptually:

```text
sync_cost ≈ parsing + chunking + embeddings + vector writes + control plane activity
```

What makes sync cost go up:

- more documents
- longer documents
- more frequent document churn
- unnecessary re-syncs of unchanged content

What keeps it contained:

- curated departmental corpora
- stable metadata sidecars
- smaller, cleaner source files instead of large unstructured dumps

### 2. Per-chat runtime cost

Each successful request now has two main paid steps:

1. Knowledge base retrieval.
2. Final answer generation with the Bedrock model.

Conceptually:

```text
per_chat_cost ≈ knowledge_base_retrieve + model_input_tokens + model_output_tokens + lambda
```

The dominant driver is still usually generation tokens, not the lightweight API plumbing around it.

### 3. Ongoing storage cost

Storage cost is now split across:

- the S3 documents bucket
- the vector representation stored in S3 Vectors

For a POC corpus, this should remain modest. It becomes more visible only when the organization loads a much larger body of documents or retains many historical versions.

## What changed from the earlier design

This migration removes some custom-operating costs and introduces managed retrieval costs.

Removed from the bill shape:

- Amazon Lex request charges
- DynamoDB read and write charges for custom chunk storage
- custom ingestion Lambda work for embeddings and chunk management

Added or emphasized in the bill shape:

- Bedrock Knowledge Base ingestion and retrieval activity
- S3 Vectors storage and vector index usage
- metadata-driven sync behavior

The tradeoff is intentional: less custom infrastructure and better managed retrieval, in exchange for more direct Bedrock-managed retrieval cost.

## Directional operating scenarios

These are directional, not contractual.

| Scenario | Corpus size | Chat volume | Main driver | Expected shape |
| --- | --- | --- | --- | --- |
| POC review | Synthetic corpus only | Hundreds of chats per month | Generation tokens | Low and easy to contain |
| Small internal pilot | A few hundred internal documents | Low thousands of chats per month | Generation plus periodic syncs | Noticeable but still manageable |
| Broader departmental rollout | Thousands of documents | Tens of thousands of chats per month | Generation dominates, sync governance matters | Requires active tuning and budget controls |

## Practical cost levers

1. Keep `knowledge_base_result_count` and fallback retrieval counts tight so prompts do not balloon.
2. Keep the generation model small until answer quality clearly requires a larger model.
3. Avoid re-uploading unchanged documents because every sync can trigger managed ingestion work.
4. Maintain useful metadata so retrieval narrows early and avoids dragging irrelevant context into generation.
5. Keep synthetic and production corpora partitioned cleanly so pilots do not accumulate unnecessary vector storage.

## Manager summary

This version is easier to explain and operate than the earlier custom-RAG implementation, but the economic center of gravity is now Bedrock-managed retrieval plus generation. For a POC, that is usually a good trade. For a wider rollout, the main governance work shifts from custom infrastructure tuning to corpus hygiene, sync discipline, and token control.
