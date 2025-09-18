terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.1"
    }
  }
}

provider "aws" {
  region = "us-west-2"
}

# Random suffix for unique resource names
resource "random_id" "bucket_suffix" {
  byte_length = 4
}

# S3 Bucket for PDF storage
resource "aws_s3_bucket" "plan_storage" {
  bucket = "civicstream-plan-storage-${random_id.bucket_suffix.hex}"
}

# S3 Bucket CORS configuration for direct uploads
resource "aws_s3_bucket_cors_configuration" "plan_storage_cors" {
  bucket = aws_s3_bucket.plan_storage.id

  cors_rule {
    allowed_headers = ["*"]
    allowed_methods = ["GET", "PUT", "POST", "DELETE", "HEAD"]
    allowed_origins = [
      "https://www.civicstream.io",
      "https://test.civicstream.io", 
      "http://localhost:3000",
      "http://127.0.0.1:3000"
    ]
    expose_headers  = ["ETag"]
    max_age_seconds = 3000
  }
}

# S3 Bucket lifecycle configuration
resource "aws_s3_bucket_lifecycle_configuration" "plan_storage_lifecycle" {
  bucket = aws_s3_bucket.plan_storage.id
  
  # Rule for plans (delete after 24 hours)
  rule {
    id     = "delete_plans_after_24_hours"
    status = "Enabled"
    
    filter {
      prefix = "plans/"
    }
    
    expiration {
      days = 1
    }
  }
  
  # Rule for reports (keep for 90 days)
  rule {
    id     = "delete_reports_after_90_days"
    status = "Enabled"
    
    filter {
      prefix = "reports/"
    }
    
    expiration {
      days = 90
    }
  }
}

# SQS Queue for plan processing jobs
resource "aws_sqs_queue" "plan_processing_queue" {
  name                      = "civicstream-plan-processing"
  visibility_timeout_seconds = 1800  # 30 minutes (time Lambda has to process)
  message_retention_seconds  = 1209600  # 14 days
  receive_wait_time_seconds  = 20  # Long polling
  
  # Redrive policy for failed messages
  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.plan_processing_dlq.arn
    maxReceiveCount     = 3  # Retry 3 times before sending to DLQ
  })
}

# Dead Letter Queue for failed processing attempts
resource "aws_sqs_queue" "plan_processing_dlq" {
  name = "civicstream-plan-processing-dlq"
  message_retention_seconds = 1209600  # 14 days
}

# IAM Role for Lambda functions
resource "aws_iam_role" "lambda_role" {
  name = "civicstream-lambda-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "lambda.amazonaws.com"
        }
      }
    ]
  })
}

# Basic Lambda execution policy
resource "aws_iam_role_policy_attachment" "lambda_basic_execution" {
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
  role       = aws_iam_role.lambda_role.name
}

# Policy for S3 access
resource "aws_iam_role_policy" "lambda_s3_policy" {
  name = "civicstream-lambda-s3-policy"
  role = aws_iam_role.lambda_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject"
        ]
        Resource = "${aws_s3_bucket.plan_storage.arn}/*"
      }
    ]
  })
}

# Policy for SQS access
resource "aws_iam_role_policy" "lambda_sqs_policy" {
  name = "civicstream-lambda-sqs-policy"
  role = aws_iam_role.lambda_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "sqs:ReceiveMessage",
          "sqs:DeleteMessage",
          "sqs:GetQueueAttributes",
          "sqs:SendMessage"
        ]
        Resource = [
          aws_sqs_queue.plan_processing_queue.arn,
          aws_sqs_queue.plan_processing_dlq.arn
        ]
      }
    ]
  })
}

# Lambda function for upload handling (S3 presigned URLs)
resource "aws_lambda_function" "upload_handler" {
  filename         = "lambda-functions/upload-handler.zip"
  function_name    = "civicstream-upload-handler"
  role            = aws_iam_role.lambda_role.arn
  handler         = "index.handler"
  runtime         = "nodejs20.x"
  timeout         = 30    # Simple operations, no file processing
  memory_size     = 512   # Minimal memory needed
  source_code_hash = filebase64sha256("lambda-functions/upload-handler.zip")

  environment {
    variables = {
      S3_BUCKET_NAME = aws_s3_bucket.plan_storage.bucket
      SQS_QUEUE_URL  = aws_sqs_queue.plan_processing_queue.url
    }
  }

  depends_on = [
    aws_iam_role_policy_attachment.lambda_basic_execution,
    aws_iam_role_policy.lambda_s3_policy,
    aws_iam_role_policy.lambda_sqs_policy,
  ]
}

# Lambda function for API handling (legacy, can be removed later)
resource "aws_lambda_function" "api_handler" {
  filename         = "lambda-functions/api-handler.zip"
  function_name    = "civicstream-api-handler"
  role            = aws_iam_role.lambda_role.arn
  handler         = "index.handler"
  runtime         = "nodejs20.x"
  timeout         = 60    # Increased for larger file processing
  memory_size     = 1024  # Increased for larger file handling

  environment {
    variables = {
      S3_BUCKET_NAME = aws_s3_bucket.plan_storage.bucket
      SQS_QUEUE_URL  = aws_sqs_queue.plan_processing_queue.url
    }
  }

  depends_on = [
    aws_iam_role_policy_attachment.lambda_basic_execution,
    aws_iam_role_policy.lambda_s3_policy,
    aws_iam_role_policy.lambda_sqs_policy,
  ]
}

# CloudWatch Log Group for Upload Handler
resource "aws_cloudwatch_log_group" "upload_handler_logs" {
  name              = "/aws/lambda/civicstream-upload-handler"
  retention_in_days = 14
}

# CloudWatch Log Group for API Handler
resource "aws_cloudwatch_log_group" "api_handler_logs" {
  name              = "/aws/lambda/civicstream-api-handler"
  retention_in_days = 14
}

# Lambda function for plan processing
 resource "aws_lambda_function" "plan_processor" {
    filename         = "lambda-functions/plan-processor.zip"
    function_name    = "civicstream-plan-processor"
    role            = aws_iam_role.lambda_role.arn
    handler         = "index.handler"
    runtime         = "nodejs20.x"
    timeout         = 900  # 15 minutes
    memory_size     = 3008  # Maximum memory for complex processing
    source_code_hash = filebase64sha256("lambda-functions/plan-processor.zip")

    environment {
      variables = {
        S3_BUCKET_NAME    = aws_s3_bucket.plan_storage.bucket
        ANTHROPIC_API_KEY = var.anthropic_api_key
        PERPLEXITY_API_KEY = var.perplexity_api_key
        EMAIL_FROM        = "CivicStream Smart Routing <${var.from_email}>"
        EMAIL_HOST        = var.email_host
        EMAIL_PASSWORD    = var.email_password
        EMAIL_SECURE      = "true"
        EMAIL_USER        = var.email_user
        API_URL           = var.api_url
      }
    }

    depends_on = [
      aws_iam_role_policy_attachment.lambda_basic_execution,
      aws_iam_role_policy.lambda_s3_policy,
      aws_iam_role_policy.lambda_sqs_policy,
    ]
  }

# CloudWatch Log Group for Plan Processor
resource "aws_cloudwatch_log_group" "plan_processor_logs" {
  name              = "/aws/lambda/civicstream-plan-processor"
  retention_in_days = 14
}

# SQS trigger for plan processor
resource "aws_lambda_event_source_mapping" "sqs_trigger" {
  event_source_arn = aws_sqs_queue.plan_processing_queue.arn
  function_name    = aws_lambda_function.plan_processor.arn
  batch_size       = 1
}

# Outputs for reference
output "s3_bucket_name" {
  value = aws_s3_bucket.plan_storage.bucket
}

output "sqs_queue_url" {
  value = aws_sqs_queue.plan_processing_queue.url
}

output "sqs_dlq_url" {
  value = aws_sqs_queue.plan_processing_dlq.url
}

output "api_handler_function_name" {
  value = aws_lambda_function.api_handler.function_name
}

output "api_handler_function_arn" {
  value = aws_lambda_function.api_handler.arn
}

# HTTP API Gateway v2 for public endpoint (supports larger payloads than REST API)
resource "aws_apigatewayv2_api" "civicstream_api" {
  name          = "civicstream-plan-submission-api"
  description   = "HTTP API for CivicStream plan submissions with large file support"
  protocol_type = "HTTP"

  cors_configuration {
    allow_credentials = false
    allow_headers = [
      "content-type",
      "x-amz-date",
      "authorization",
      "x-api-key",
      "x-amz-security-token",
      "x-amz-user-agent"
    ]
    allow_methods = ["POST", "OPTIONS"]
    allow_origins = [
      "https://www.civicstream.io",
      "https://test.civicstream.io",
      "http://localhost:3000",
      "http://127.0.0.1:3000"
    ]
    expose_headers = ["date", "keep-alive"]
    max_age        = 86400
  }
}

# Lambda integration for upload handler (S3 presigned URLs)
resource "aws_apigatewayv2_integration" "upload_handler_integration" {
  api_id = aws_apigatewayv2_api.civicstream_api.id

  integration_uri    = aws_lambda_function.upload_handler.invoke_arn
  integration_type   = "AWS_PROXY"
  integration_method = "POST"
}

# Lambda integration for legacy submit plan (keeping for backward compatibility)
resource "aws_apigatewayv2_integration" "submit_plan_integration" {
  api_id = aws_apigatewayv2_api.civicstream_api.id

  integration_uri    = aws_lambda_function.api_handler.invoke_arn
  integration_type   = "AWS_PROXY"
  integration_method = "POST"
}

# Route for upload handler (S3 presigned URLs)
resource "aws_apigatewayv2_route" "upload_handler_post" {
  api_id = aws_apigatewayv2_api.civicstream_api.id

  route_key = "POST /upload-handler"
  target    = "integrations/${aws_apigatewayv2_integration.upload_handler_integration.id}"
}

# Route for legacy plan submissions (keeping for backward compatibility)
resource "aws_apigatewayv2_route" "submit_plan_post" {
  api_id = aws_apigatewayv2_api.civicstream_api.id

  route_key = "POST /submit-plan"
  target    = "integrations/${aws_apigatewayv2_integration.submit_plan_integration.id}"
}

# Lambda permission for upload handler
resource "aws_lambda_permission" "upload_handler_invoke" {
  statement_id  = "AllowExecutionFromHTTPAPIGateway"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.upload_handler.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.civicstream_api.execution_arn}/*/*"
}

# Lambda permission for legacy API handler
resource "aws_lambda_permission" "api_gateway_invoke" {
  statement_id  = "AllowExecutionFromHTTPAPIGatewayLegacy"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.api_handler.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.civicstream_api.execution_arn}/*/*"
}

# HTTP API Gateway stage
resource "aws_apigatewayv2_stage" "civicstream_api_stage" {
  api_id = aws_apigatewayv2_api.civicstream_api.id

  name        = "prod"
  auto_deploy = true

  access_log_settings {
    destination_arn = aws_cloudwatch_log_group.api_gateway_logs.arn

    format = jsonencode({
      requestId      = "$context.requestId"
      sourceIp       = "$context.identity.sourceIp"
      requestTime    = "$context.requestTime"
      protocol       = "$context.protocol"
      httpMethod     = "$context.httpMethod"
      resourcePath   = "$context.resourcePath"
      routeKey       = "$context.routeKey"
      status         = "$context.status"
      responseLength = "$context.responseLength"
      integrationErrorMessage = "$context.integrationErrorMessage"
    })
  }
}

# CloudWatch Log Group for API Gateway logs
resource "aws_cloudwatch_log_group" "api_gateway_logs" {
  name              = "/aws/apigateway/civicstream-http-api"
  retention_in_days = 14
}

# Output the HTTP API Gateway URL
output "api_gateway_url" {
  value = "https://${aws_apigatewayv2_api.civicstream_api.id}.execute-api.${data.aws_region.current.name}.amazonaws.com/${aws_apigatewayv2_stage.civicstream_api_stage.name}/submit-plan"
}

# Data source for current AWS region
data "aws_region" "current" {}
