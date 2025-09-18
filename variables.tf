# API Keys
variable "anthropic_api_key" {
  description = "Anthropic API key for Claude"
  type        = string
  sensitive   = true
}

variable "perplexity_api_key" {
  description = "Perplexity API key for enhanced web search"
  type        = string
  sensitive   = true
}

# Email Configuration
variable "from_email" {
  description = "Email address to send from"
  type        = string
  default     = "routing@civicstream.io"
}

variable "email_user" {
  description = "Email username for SMTP authentication"
  type        = string
  sensitive   = true
}

variable "email_password" {
  description = "Email password for SMTP authentication"
  type        = string
  sensitive   = true
}

variable "email_host" {
  description = "SMTP server hostname"
  type        = string
  default     = "smtp.gmail.com"
}

variable "api_url" {
  description = "Base URL for the CivicStream API"
  type        = string
  default     = "https://www.civicstream.io"
}

# Domain Configuration
variable "domain_name" {
  description = "The domain name for the application (e.g., civicstream.io)"
  type        = string
  default     = "civicstream.io"
}

# Cognito Configuration
variable "cognito_user_pool_name" {
  description = "Name of the Cognito User Pool"
  type        = string
  default     = "civicstream-user-pool"
}

variable "cognito_user_pool_domain" {
  description = "Domain prefix for the Cognito User Pool"
  type        = string
  default     = "civicstream-auth"
}

variable "cognito_user_pool_client_name" {
  description = "Name of the Cognito User Pool Client"
  type        = string
  default     = "civicstream-web-client"
}

variable "cognito_callback_urls" {
  description = "List of allowed callback URLs for the Cognito User Pool Client"
  type        = list(string)
  default     = [
    "http://localhost:3000/",
    "https://civicstream.io/",
    "https://www.civicstream.io/",
    "https://test.civicstream.io/"
  ]
}

variable "cognito_logout_urls" {
  description = "List of allowed logout URLs for the Cognito User Pool Client"
  type        = list(string)
  default     = [
    "http://localhost:3000/",
    "https://civicstream.io/",
    "https://www.civicstream.io/",
    "https://test.civicstream.io/"
  ]
}