locals {
  project_slug = lower(replace(replace(var.project_name, " ", "-"), "_", "-"))
  name_prefix  = "${local.project_slug}-${var.environment}"

  frontend_bucket_name = "${local.name_prefix}-frontend-${random_string.suffix.result}"
  docs_bucket_name     = "${local.name_prefix}-docs-${random_string.suffix.result}"
  knowledge_base_name  = "${local.name_prefix}-knowledge-base"
  vector_bucket_name   = "${local.name_prefix}-vectors-${random_string.suffix.result}"
  vector_index_name    = "${local.name_prefix}-vector-index"

  base_domain_prefix = substr(replace(local.project_slug, "-", ""), 0, 16)

  tags = {
    Application = var.project_name
    Environment = var.environment
    ManagedBy   = "Terraform"
    Repo        = "AWS bedrock POC"
  }

  department_labels = {
    engineering = "Engineering"
    finance     = "Finance"
    hr          = "HR"
    it          = "IT"
  }

  sensitive_keywords = {
    engineering = ["source code", "production secret", "database password", "api key"]
    finance     = ["invoice approval", "budget owner", "payment batch", "salary expense"]
    hr          = ["performance feedback", "personnel file", "salary band", "disciplinary action", "employee relations", "compensation review"]
    it          = ["vpn credential", "device serial", "security incident", "admin access"]
  }

  department_hints = {
    engineering = ["engineering", "deploy", "deployment", "api", "release", "rollback", "runbook", "incident", "repository", "repo", "staging", "production", "postmortem", "microservice", "on-call", "service ownership", "architecture"]
    finance     = ["finance", "expense", "reimbursement", "invoice", "budget", "vendor", "procurement", "payment", "close", "journal entry", "corporate card", "forecast", "accrual"]
    hr          = ["hr", "performance", "feedback", "benefits", "leave", "employee", "compensation", "onboarding", "calibration", "personnel", "accommodation", "talent", "manager"]
    it          = ["it", "vpn", "laptop", "password", "device", "software installation", "workstation", "wifi", "account unlock", "help desk", "monitor", "identity", "mdm"]
  }

  doc_type_hints = {
    catalog  = ["catalog", "directory", "matrix", "inventory", "ownership matrix", "owner matrix"]
    faq      = ["faq", "common question", "common questions", "how do i", "what is", "where can i"]
    policy   = ["policy", "guideline", "standard", "eligibility", "rule", "rules", "requirements"]
    report   = ["report", "summary", "metrics", "dashboard", "analysis", "scorecard"]
    runbook  = ["runbook", "playbook", "procedure", "steps", "checklist", "troubleshooting"]
    template = ["template", "form", "worksheet", "sample"]
    workflow = ["workflow", "process", "approval", "submit", "request", "escalation"]
  }

  audience_hints = {
    all-employees     = ["everyone", "employee", "staff", "new hire", "company-wide"]
    engineering       = ["engineer", "developer", "service owner", "platform team"]
    finance-approvers = ["approver", "budget owner", "cost center", "finance approver"]
    it-support        = ["help desk", "it support", "desktop support", "service desk"]
    managers          = ["manager", "lead", "director", "people leader"]
  }

  frontend_files        = fileset("${path.module}/../frontend", "**")
  static_frontend_files = [for file in local.frontend_files : file if file != "config.js.tpl"]

  content_types = {
    ".csv"  = "text/csv; charset=utf-8"
    ".css"  = "text/css; charset=utf-8"
    ".html" = "text/html; charset=utf-8"
    ".js"   = "application/javascript; charset=utf-8"
    ".json" = "application/json"
    ".md"   = "text/markdown; charset=utf-8"
    ".pdf"  = "application/pdf"
    ".txt"  = "text/plain; charset=utf-8"
  }

  embedding_model_arn = "arn:${data.aws_partition.current.partition}:bedrock:${var.aws_region}::foundation-model/${var.embedding_model_id}"

  chat_lambda_environment = {
    AUDIENCE_HINTS                       = jsonencode(local.audience_hints)
    DEPARTMENTS                          = jsonencode(var.departments)
    DEPARTMENT_HINTS                     = jsonencode(local.department_hints)
    DEPARTMENT_LABELS                    = jsonencode(local.department_labels)
    DOC_TYPE_HINTS                       = jsonencode(local.doc_type_hints)
    GENERATION_MODEL_ID                  = var.generation_model_id
    KNOWLEDGE_BASE_DATA_SOURCE_ID        = aws_bedrockagent_data_source.documents.data_source_id
    KNOWLEDGE_BASE_FALLBACK_RESULT_COUNT = tostring(var.knowledge_base_fallback_result_count)
    KNOWLEDGE_BASE_ID                    = aws_bedrockagent_knowledge_base.department.id
    KNOWLEDGE_BASE_RESULT_COUNT          = tostring(var.knowledge_base_result_count)
    MIN_RELEVANCE_SCORE                  = tostring(var.min_relevance_score)
    RESPONSE_MAX_TOKENS                  = tostring(var.response_max_tokens)
    RESTRICTED_MESSAGE                   = var.restricted_message
    SAFE_UNAVAILABLE_MESSAGE             = var.safe_unavailable_message
    SENSITIVE_KEYWORDS                   = jsonencode(local.sensitive_keywords)
  }

  post_confirmation_environment = {
    ALLOWED_DEPARTMENTS = jsonencode(var.departments)
  }

  cognito_hosted_ui_prefix = "${local.base_domain_prefix}-${random_string.suffix.result}"
  cognito_hosted_ui_base   = "https://${aws_cognito_user_pool_domain.main.domain}.auth.${var.aws_region}.amazoncognito.com"

  frontend_runtime_config = templatefile("${path.module}/../frontend/config.js.tpl", {
    api_base_url         = aws_apigatewayv2_stage.default.invoke_url
    app_name             = "Department Knowledge Assistant POC"
    callback_url         = "https://${aws_cloudfront_distribution.frontend.domain_name}/callback.html"
    cognito_domain       = local.cognito_hosted_ui_base
    cognito_idp_endpoint = "https://cognito-idp.${var.aws_region}.amazonaws.com/"
    department_labels    = jsonencode(local.department_labels)
    logout_url           = "https://${aws_cloudfront_distribution.frontend.domain_name}/index.html"
    restricted_message   = jsonencode(var.restricted_message)
    safe_unavailable     = jsonencode(var.safe_unavailable_message)
    user_pool_client_id  = aws_cognito_user_pool_client.web.id
    user_pool_id         = aws_cognito_user_pool.main.id
    region               = var.aws_region
  })
}
