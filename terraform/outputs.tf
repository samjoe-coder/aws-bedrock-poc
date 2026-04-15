output "website_url" {
  description = "CloudFront URL for the deployed frontend."
  value       = "https://${aws_cloudfront_distribution.frontend.domain_name}"
}

output "api_base_url" {
  description = "HTTP API base URL used by the frontend."
  value       = aws_apigatewayv2_stage.default.invoke_url
}

output "health_url" {
  description = "Health endpoint for knowledge base sync checks."
  value       = "${aws_apigatewayv2_stage.default.invoke_url}/health"
}

output "cognito_user_pool_id" {
  description = "Cognito user pool identifier."
  value       = aws_cognito_user_pool.main.id
}

output "cognito_user_pool_client_id" {
  description = "Public web app client identifier."
  value       = aws_cognito_user_pool_client.web.id
}

output "cognito_hosted_ui_base" {
  description = "Hosted UI base URL for OAuth redirects."
  value       = local.cognito_hosted_ui_base
}

output "documents_bucket_name" {
  description = "S3 bucket that stores the knowledge base documents and metadata files."
  value       = aws_s3_bucket.documents.bucket
}

output "knowledge_base_id" {
  description = "Bedrock knowledge base identifier used by the chatbot."
  value       = aws_bedrockagent_knowledge_base.department.id
}

output "knowledge_base_arn" {
  description = "Bedrock knowledge base ARN."
  value       = aws_bedrockagent_knowledge_base.department.arn
}

output "knowledge_base_data_source_id" {
  description = "Bedrock knowledge base data source identifier."
  value       = aws_bedrockagent_data_source.documents.data_source_id
}

output "s3_vectors_bucket_name" {
  description = "S3 Vectors bucket backing the knowledge base."
  value       = aws_s3vectors_vector_bucket.knowledge.vector_bucket_name
}

output "s3_vectors_index_arn" {
  description = "S3 Vectors index ARN backing the knowledge base."
  value       = aws_s3vectors_index.knowledge.index_arn
}
