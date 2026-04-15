resource "aws_s3_bucket" "documents" {
  bucket        = local.docs_bucket_name
  force_destroy = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "documents" {
  bucket = aws_s3_bucket.documents.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "documents" {
  bucket = aws_s3_bucket.documents.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3vectors_vector_bucket" "knowledge" {
  force_destroy      = true
  vector_bucket_name = local.vector_bucket_name
}

resource "aws_s3vectors_index" "knowledge" {
  data_type          = "float32"
  dimension          = var.embedding_dimensions
  distance_metric    = "cosine"
  index_name         = local.vector_index_name
  vector_bucket_name = aws_s3vectors_vector_bucket.knowledge.vector_bucket_name

  metadata_configuration {
    non_filterable_metadata_keys = [
      "AMAZON_BEDROCK_METADATA",
      "AMAZON_BEDROCK_TEXT",
    ]
  }
}

resource "aws_s3_object" "seed_documents" {
  for_each = fileset("${path.module}/../seed-data", "**/*")

  bucket       = aws_s3_bucket.documents.id
  key          = each.value
  source       = "${path.module}/../seed-data/${each.value}"
  etag         = filemd5("${path.module}/../seed-data/${each.value}")
  content_type = lookup(local.content_types, try(regex("\\.[^.]+$", each.value), ""), "application/octet-stream")
}

resource "aws_bedrockagent_knowledge_base" "department" {
  description = "Managed department knowledge base for the internal chatbot POC."
  name        = local.knowledge_base_name
  role_arn    = aws_iam_role.knowledge_base.arn

  knowledge_base_configuration {
    type = "VECTOR"

    vector_knowledge_base_configuration {
      embedding_model_arn = local.embedding_model_arn

      embedding_model_configuration {
        bedrock_embedding_model_configuration {
          dimensions          = var.embedding_dimensions
          embedding_data_type = "FLOAT32"
        }
      }
    }
  }

  storage_configuration {
    type = "S3_VECTORS"

    s3_vectors_configuration {
      index_arn = aws_s3vectors_index.knowledge.index_arn
    }
  }

  depends_on = [aws_iam_role_policy.knowledge_base_access]
}

resource "aws_bedrockagent_data_source" "documents" {
  data_deletion_policy = "DELETE"
  description          = "Synthetic department corpus stored in S3 for the chatbot POC."
  knowledge_base_id    = aws_bedrockagent_knowledge_base.department.id
  name                 = "${local.name_prefix}-documents"

  lifecycle {
    replace_triggered_by = [aws_bedrockagent_knowledge_base.department]
  }

  data_source_configuration {
    type = "S3"

    s3_configuration {
      bucket_arn = aws_s3_bucket.documents.arn
    }
  }

  depends_on = [aws_s3_object.seed_documents]
}
