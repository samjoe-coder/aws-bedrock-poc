variable "aws_region" {
  description = "AWS region for the POC deployment."
  type        = string
  default     = "us-east-1"
}

variable "aws_profile" {
  description = "Named AWS CLI profile that Terraform should use for authentication."
  type        = string
  default     = null
}

variable "aws_shared_credentials_file" {
  description = "Optional absolute path to a local AWS shared credentials file. Leave null to use the default AWS credentials location."
  type        = string
  default     = null
}

variable "project_name" {
  description = "Project name used for resource naming and tagging."
  type        = string
  default     = "bedrock-rbac-chatbot"
}

variable "environment" {
  description = "Environment label appended to resource names."
  type        = string
  default     = "poc"
}

variable "departments" {
  description = "Departments represented in the demo chatbot."
  type        = list(string)
  default     = ["hr", "engineering", "it", "finance"]
}

variable "generation_model_id" {
  description = "Bedrock model used to generate final chat answers."
  type        = string
  default     = "amazon.nova-lite-v1:0"
}

variable "embedding_model_id" {
  description = "Bedrock embedding model used by the managed knowledge base."
  type        = string
  default     = "amazon.titan-embed-text-v2:0"
}

variable "embedding_dimensions" {
  description = "Embedding vector dimension requested for the knowledge base vector store."
  type        = number
  default     = 256
}

variable "knowledge_base_result_count" {
  description = "Primary number of knowledge base chunks to request before generation."
  type        = number
  default     = 6
}

variable "knowledge_base_fallback_result_count" {
  description = "Fallback number of knowledge base chunks to request when routed filters are too narrow."
  type        = number
  default     = 10
}

variable "min_relevance_score" {
  description = "Minimum Bedrock knowledge base retrieval score required before generation is allowed."
  type        = number
  default     = 0.28
}

variable "response_max_tokens" {
  description = "Maximum output tokens requested from the generation model."
  type        = number
  default     = 500
}

variable "frontend_price_class" {
  description = "CloudFront price class for the frontend."
  type        = string
  default     = "PriceClass_100"
}

variable "log_retention_days" {
  description = "CloudWatch log retention for Lambda log groups."
  type        = number
  default     = 14
}

variable "restricted_message" {
  description = "Default response shown when a user asks for data outside their authorization boundary."
  type        = string
  default     = "The information you requested is restricted to another department."
}

variable "safe_unavailable_message" {
  description = "Default response shown when no authorized, relevant knowledge is available."
  type        = string
  default     = "I could not find accessible information for that request."
}
