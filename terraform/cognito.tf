resource "aws_cognito_user_pool" "main" {
  name                     = "${local.name_prefix}-users"
  auto_verified_attributes = ["email"]
  username_attributes      = ["email"]

  admin_create_user_config {
    allow_admin_create_user_only = false
  }

  lambda_config {
    post_confirmation = aws_lambda_function.post_confirmation.arn
  }

  password_policy {
    minimum_length    = 12
    require_lowercase = true
    require_numbers   = true
    require_symbols   = true
    require_uppercase = true
  }

  schema {
    attribute_data_type = "String"
    mutable             = true
    name                = "requested_depts"
    required            = false

    string_attribute_constraints {
      max_length = 128
      min_length = 2
    }
  }

  verification_message_template {
    default_email_option = "CONFIRM_WITH_CODE"
  }
}

resource "aws_cognito_user_pool_client" "web" {
  name         = "${local.name_prefix}-web"
  user_pool_id = aws_cognito_user_pool.main.id

  access_token_validity                = 60
  allowed_oauth_flows                  = ["code"]
  allowed_oauth_flows_user_pool_client = true
  allowed_oauth_scopes                 = ["email", "openid", "profile"]
  callback_urls                        = ["https://${aws_cloudfront_distribution.frontend.domain_name}/callback.html"]
  enable_token_revocation              = true
  explicit_auth_flows                  = ["ALLOW_REFRESH_TOKEN_AUTH"]
  generate_secret                      = false
  id_token_validity                    = 60
  logout_urls                          = ["https://${aws_cloudfront_distribution.frontend.domain_name}/", "https://${aws_cloudfront_distribution.frontend.domain_name}/index.html"]
  prevent_user_existence_errors        = "ENABLED"
  read_attributes                      = ["email", "email_verified", "custom:requested_depts"]
  refresh_token_validity               = 30
  supported_identity_providers         = ["COGNITO"]
  write_attributes                     = ["email", "custom:requested_depts"]

  token_validity_units {
    access_token  = "minutes"
    id_token      = "minutes"
    refresh_token = "days"
  }
}

resource "aws_cognito_user_pool_domain" "main" {
  domain       = local.cognito_hosted_ui_prefix
  user_pool_id = aws_cognito_user_pool.main.id
}

resource "aws_cognito_user_group" "department" {
  for_each     = local.department_labels
  user_pool_id = aws_cognito_user_pool.main.id
  name         = each.key
  description  = "POC access group for ${each.value} documents."
}
