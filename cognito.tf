# Cognito User Pool
resource "aws_cognito_user_pool" "user_pool" {
  name = "${var.cognito_user_pool_name}-${terraform.workspace}"
  
  # Password policy
  password_policy {
    minimum_length                   = 8
    require_lowercase                = true
    require_uppercase                = true
    require_numbers                  = true
    require_symbols                  = true
    temporary_password_validity_days = 7
  }


  # Email configuration
  auto_verified_attributes = ["email"]
  
  # MFA configuration
  mfa_configuration = "OFF"
  
  # Verification message template
  verification_message_template {
    default_email_option = "CONFIRM_WITH_CODE"
    email_subject       = "Your verification code"
    email_message       = "Your verification code is {####}"
  }
  
  # Email settings
  email_configuration {
    email_sending_account = "COGNITO_DEFAULT"
  }
  
  # User attributes
  schema {
    name                = "email"
    attribute_data_type = "String"
    required            = true
    mutable             = true
    
    string_attribute_constraints {
      min_length = 0
      max_length = 2048
    }
  }
  
  # Account recovery settings
  account_recovery_setting {
    recovery_mechanism {
      name     = "verified_email"
      priority = 1
    }
  }
  
  # Tags
  tags = {
    Environment = terraform.workspace
    Project     = "CivicStream"
  }
}

# User Pool Client
resource "aws_cognito_user_pool_client" "user_pool_client" {
  name = "civicstream-web-client-${terraform.workspace}"
  
  user_pool_id = aws_cognito_user_pool.user_pool.id
  
  # App client settings
  generate_secret     = false
  explicit_auth_flows = ["ALLOW_USER_PASSWORD_AUTH", "ALLOW_REFRESH_TOKEN_AUTH", "ALLOW_USER_SRP_AUTH"]
  
  # Token validity
  access_token_validity  = 60   # 1 hour (in minutes)
  id_token_validity      = 60   # 1 hour (in minutes)
  refresh_token_validity = 30   # 30 days (in days)
  token_validity_units {
    access_token  = "minutes"
    id_token      = "minutes"
    refresh_token = "days"
  }
  
  # Callback URLs
  callback_urls = [
    "http://localhost:3000/",
    "https://${local.domain_name}",
    "https://${local.domain_name}/"
  ]
  
  # OAuth settings
  allowed_oauth_flows = ["code"]
  allowed_oauth_flows_user_pool_client = true
  allowed_oauth_scopes = ["email", "openid", "profile"]
  
  # Token validity is set using the *_token_validity arguments above.
}

# User Pool Domain
resource "aws_cognito_user_pool_domain" "main" {
  domain       = "${var.cognito_user_pool_domain}-${terraform.workspace}"
  user_pool_id = aws_cognito_user_pool.user_pool.id
}

# Outputs are already defined in outputs.tf
