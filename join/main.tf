# Joinbox: a free, self-hosted "join the team" list on AWS.
# One Lambda (app.py), one DynamoDB table, an HTTP API in front, Amazon SES for email. At a small list's size this sits
# inside AWS's free allowances, and SES costs about $0.10 per 1,000 emails.

terraform {
  required_version = ">= 1.6"
  required_providers {
    aws     = { source = "hashicorp/aws", version = ">= 5.40" }
    archive = { source = "hashicorp/archive", version = ">= 2.4" }
  }
}

variable "name" {
  description = "Prefix for every resource this creates."
  default     = "joinbox"
}
variable "domain" { description = "The domain your emails come from, e.g. example.com. You add its DKIM records." }
variable "from" { description = "The From line, e.g. \"Example team <team@example.com>\"." }
variable "site_name" { description = "How emails name your team or site, e.g. \"the ShowMerit team\"." }
variable "site_origin" { description = "Your site's origin, allowed to call the API from the browser, e.g. https://example.com." }
variable "thanks_url" { description = "Where a confirm link lands." }
variable "left_url" { description = "Where a leave link lands." }
variable "error_url" { description = "Where an expired or broken link lands." }
variable "leave_page" {
  description = "Optional page the leave link opens, with the token appended, e.g. https://example.com/join/?leave= . It shows a Leave button that POSTs to /leave, so mail scanners that open links can't remove anyone. Empty leaves at once."
  default     = ""
}
variable "welcome" {
  description = "The welcome email's text, sent once a member confirms. Empty sends none."
  default     = ""
}
variable "max_per_hour" {
  description = "Most confirm emails sent in one hour, so a flood of fake sign-ups can't make you email strangers."
  default     = 60
}
variable "topics" {
  description = "Slugs of the fixes people can wait for (POST /join with \"topic\"). Empty turns that off."
  type        = list(string)
  default     = []
}
variable "topics_url" {
  description = "A JSON list of those slugs on your site, read when someone signs up, so a new one needs no deploy. 'topics' is the fallback."
  default     = ""
}
variable "fix_url" {
  description = "Where a confirm link lands for someone who only waits for a fix. Empty uses thanks_url."
  default     = ""
}
variable "resend_api_key" {
  description = "Optional Resend API key. When set, email goes through Resend's API instead of Amazon SES."
  default     = ""
  sensitive   = true
}
variable "permissions_boundary" {
  description = "Optional IAM permissions boundary ARN for the function's role."
  default     = null
}

resource "aws_dynamodb_table" "members" {
  name                        = var.name
  billing_mode                = "PAY_PER_REQUEST"
  hash_key                    = "pk"
  deletion_protection_enabled = true
  attribute {
    name = "pk"
    type = "S"
  }
  ttl {
    attribute_name = "expires"
    enabled        = true
  }
  server_side_encryption { enabled = true }
}

resource "aws_sesv2_email_identity" "domain" {
  email_identity = var.domain
}

resource "aws_iam_role" "fn" {
  name                 = "${var.name}-fn"
  permissions_boundary = var.permissions_boundary
  assume_role_policy = jsonencode({ Version = "2012-10-17", Statement = [{ Effect = "Allow",
  Principal = { Service = "lambda.amazonaws.com" }, Action = "sts:AssumeRole" }] })
}

resource "aws_iam_role_policy" "fn" {
  name = "${var.name}-fn"
  role = aws_iam_role.fn.id
  policy = jsonencode({ Version = "2012-10-17", Statement = [
    { Effect = "Allow", Resource = aws_dynamodb_table.members.arn,
    Action = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem", "dynamodb:DeleteItem", "dynamodb:Scan"] },
    { Effect = "Allow", Action = "ses:SendEmail", Resource = aws_sesv2_email_identity.domain.arn },
    { Effect = "Allow", Action = ["logs:CreateLogStream", "logs:PutLogEvents"], Resource = "${aws_cloudwatch_log_group.fn.arn}:*" }
  ] })
}

resource "aws_cloudwatch_log_group" "fn" {
  name              = "/aws/lambda/${var.name}"
  retention_in_days = 30
}

data "archive_file" "fn" {
  type        = "zip"
  source_file = "${path.module}/app.py"
  output_path = "${path.module}/.build/app.zip"
}

resource "aws_lambda_function" "fn" {
  function_name    = var.name
  role             = aws_iam_role.fn.arn
  runtime          = "python3.12"
  architectures    = ["arm64"]
  handler          = "app.handler"
  filename         = data.archive_file.fn.output_path
  source_code_hash = data.archive_file.fn.output_base64sha256
  memory_size      = 128
  timeout          = 300
  environment {
    variables = {
      TABLE        = aws_dynamodb_table.members.name
      FROM         = var.from
      SITE_NAME    = var.site_name
      THANKS_URL   = var.thanks_url
      LEFT_URL     = var.left_url
      ERROR_URL    = var.error_url
      LEAVE_PAGE   = var.leave_page
      WELCOME      = var.welcome
      MAX_PER_HOUR = tostring(var.max_per_hour)
      TOPICS       = join(",", var.topics)
      TOPICS_URL   = var.topics_url
      FIX_URL      = var.fix_url != "" ? var.fix_url : var.thanks_url
      RESEND_API_KEY = var.resend_api_key
    }
  }
  depends_on = [aws_cloudwatch_log_group.fn]
}

# The public HTTP API. Only these routes reach the function; a direct invoke (send, count) needs IAM permission.
resource "aws_apigatewayv2_api" "api" {
  name          = var.name
  protocol_type = "HTTP"
  cors_configuration {
    allow_origins = [var.site_origin]
    allow_methods = ["GET", "POST"]
    allow_headers = ["content-type"]
    max_age       = 3600
  }
}

resource "aws_apigatewayv2_integration" "fn" {
  api_id                 = aws_apigatewayv2_api.api.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.fn.invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "routes" {
  for_each  = toset(["POST /join", "GET /confirm", "GET /leave", "POST /leave", "GET /members"])
  api_id    = aws_apigatewayv2_api.api.id
  route_key = each.value
  target    = "integrations/${aws_apigatewayv2_integration.fn.id}"
}

resource "aws_apigatewayv2_stage" "default" {
  api_id      = aws_apigatewayv2_api.api.id
  name        = "$default"
  auto_deploy = true
  default_route_settings {
    throttling_burst_limit = 20
    throttling_rate_limit  = 10
  }
}

resource "aws_lambda_permission" "api" {
  statement_id  = "api"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.fn.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.api.execution_arn}/*/*"
}

output "endpoint" { value = trimsuffix(aws_apigatewayv2_stage.default.invoke_url, "/") }
output "function_name" { value = aws_lambda_function.fn.function_name }
output "table" { value = aws_dynamodb_table.members.name }
output "dkim_records" {
  description = "Add these three CNAME records to your domain's DNS so SES can sign your emails."
  value = [for t in aws_sesv2_email_identity.domain.dkim_signing_attributes[0].tokens :
  { name = "${t}._domainkey.${var.domain}", type = "CNAME", value = "${t}.dkim.amazonses.com" }]
}
