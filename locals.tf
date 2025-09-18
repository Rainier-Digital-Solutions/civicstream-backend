locals {
  domain_name = var.domain_name
  environment = terraform.workspace
  
  common_tags = {
    Environment = terraform.workspace
    Project     = "CivicStream"
    ManagedBy   = "Terraform"
  }
}
