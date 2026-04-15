data "archive_file" "lambda_bundle" {
  type        = "zip"
  source_dir  = "${path.module}/../lambda"
  output_path = "${path.module}/build/lambda_bundle.zip"
}

resource "aws_cloudwatch_log_group" "chat" {
  name              = "/aws/lambda/${local.name_prefix}-chat"
  retention_in_days = var.log_retention_days
}

resource "aws_cloudwatch_log_group" "post_confirmation" {
  name              = "/aws/lambda/${local.name_prefix}-post-confirmation"
  retention_in_days = var.log_retention_days
}

resource "aws_lambda_function" "chat" {
  function_name = "${local.name_prefix}-chat"
  role          = aws_iam_role.chat_lambda.arn
  runtime       = "python3.12"
  handler       = "chat_handler.app.handler"
  timeout       = 30
  memory_size   = 512

  filename         = data.archive_file.lambda_bundle.output_path
  source_code_hash = data.archive_file.lambda_bundle.output_base64sha256

  environment {
    variables = local.chat_lambda_environment
  }

  depends_on = [
    aws_cloudwatch_log_group.chat,
    aws_iam_role_policy.chat_lambda_access,
    aws_iam_role_policy_attachment.lambda_basic_chat
  ]
}

resource "aws_lambda_function" "post_confirmation" {
  function_name = "${local.name_prefix}-post-confirmation"
  role          = aws_iam_role.post_confirmation_lambda.arn
  runtime       = "python3.12"
  handler       = "post_confirmation.app.handler"
  timeout       = 30
  memory_size   = 256

  filename         = data.archive_file.lambda_bundle.output_path
  source_code_hash = data.archive_file.lambda_bundle.output_base64sha256

  environment {
    variables = local.post_confirmation_environment
  }

  depends_on = [
    aws_cloudwatch_log_group.post_confirmation,
    aws_iam_role_policy.post_confirmation_access,
    aws_iam_role_policy_attachment.lambda_basic_post_confirmation
  ]
}

resource "aws_lambda_permission" "chat_from_api" {
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.chat.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.http.execution_arn}/*/*"
}

resource "aws_lambda_permission" "post_confirmation_from_cognito" {
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.post_confirmation.function_name
  principal     = "cognito-idp.amazonaws.com"
  source_arn    = aws_cognito_user_pool.main.arn
}
