#!/bin/bash

# Exit on error
set -e

# Check if AWS credentials are configured
if [ -z "$AWS_ACCESS_KEY_ID" ] || [ -z "$AWS_SECRET_ACCESS_KEY" ]; then
  echo "Error: AWS credentials not found. Please set AWS_ACCESS_KEY_ID and AWS_SECRET_ACCESS_KEY environment variables."
  exit 1
fi

# Check if Terraform is installed
if ! command -v terraform &> /dev/null; then
  echo "Error: Terraform is not installed. Please install Terraform first."
  exit 1
fi

# Check if AWS CLI is installed
if ! command -v aws &> /dev/null; then
  echo "Error: AWS CLI is not installed. Please install AWS CLI first."
  exit 1
fi

# Check if jq is installed
if ! command -v jq &> /dev/null; then
  echo "Error: jq is not installed. Please install jq first."
  exit 1
fi

# Set variables
TF_BACKEND_BUCKET="civicstream-tfstate-$(aws sts get-caller-identity --query 'Account' --output text)"
TF_BACKEND_KEY="terraform.tfstate"
TF_BACKEND_REGION="us-west-2"
TF_BACKEND_DYNAMODB_TABLE="civicstream-tfstate-lock"

# Create S3 bucket for Terraform state if it doesn't exist
echo "Checking S3 bucket for Terraform state..."
if ! aws s3api head-bucket --bucket "$TF_BACKEND_BUCKET" 2>/dev/null; then
  echo "Creating S3 bucket for Terraform state: $TF_BACKEND_BUCKET"
  aws s3api create-bucket \
    --bucket "$TF_BACKEND_BUCKET" \
    --region "$TF_BACKEND_REGION" \
    --create-bucket-configuration LocationConstraint="$TF_BACKEND_REGION"
  
  # Enable versioning
  aws s3api put-bucket-versioning \
    --bucket "$TF_BACKEND_BUCKET" \
    --versioning-configuration Status=Enabled
  
  # Enable server-side encryption
  aws s3api put-bucket-encryption \
    --bucket "$TF_BACKEND_BUCKET" \
    --server-side-encryption-configuration '{
      "Rules": [
        {
          "ApplyServerSideEncryptionByDefault": {
            "SSEAlgorithm": "AES256"
          }
        }
      ]
    }'
  
  # Block public access
  aws s3api put-public-access-block \
    --bucket "$TF_BACKEND_BUCKET" \
    --public-access-block-configuration '
      {
        "BlockPublicAcls": true,
        "IgnorePublicAcls": true,
        "BlockPublicPolicy": true,
        "RestrictPublicBuckets": true
      }'
fi

# Create DynamoDB table for state locking if it doesn't exist
echo "Checking DynamoDB table for state locking..."
if ! aws dynamodb describe-table --table-name "$TF_BACKEND_DYNAMODB_TABLE" 2>/dev/null; then
  echo "Creating DynamoDB table for state locking: $TF_BACKEND_DYNAMODB_TABLE"
  aws dynamodb create-table \
    --table-name "$TF_BACKEND_DYNAMODB_TABLE" \
    --attribute-definitions AttributeName=LockID,AttributeType=S \
    --key-schema AttributeName=LockID,KeyType=HASH \
    --billing-mode PAY_PER_REQUEST \
    --region "$TF_BACKEND_REGION"
  
  # Wait for the table to be created
  echo "Waiting for DynamoDB table to be created..."
  aws dynamodb wait table-exists \
    --table-name "$TF_BACKEND_DYNAMODB_TABLE" \
    --region "$TF_BACKEND_REGION"
fi

# Initialize Terraform with backend configuration
echo "Initializing Terraform..."
terraform init \
  -backend-config="bucket=$TF_BACKEND_BUCKET" \
  -backend-config="key=$TF_BACKEND_KEY" \
  -backend-config="region=$TF_BACKEND_REGION" \
  -backend-config="dynamodb_table=$TF_BACKEND_DYNAMODB_TABLE" \
  -backend-config="encrypt=true"

# Run Terraform plan
echo "Running Terraform plan..."
terraform plan -out=tfplan

# Ask for confirmation to apply
read -p "Do you want to apply the Terraform changes? (y/n) " -n 1 -r
echo
if [[ $REPLY =~ ^[Yy]$ ]]; then
  # Apply Terraform changes
  echo "Applying Terraform changes..."
  terraform apply "tfplan"
  
  # Get Cognito outputs
  echo "Cognito User Pool ID: $(terraform output -raw cognito_user_pool_id)"
  echo "Cognito User Pool Client ID: $(terraform output -raw cognito_user_pool_client_id)"
  echo "Cognito Domain: $(terraform output -raw cognito_domain)"
  
  # Generate .env.local file
  echo "Generating .env.local file..."
  cat > "../civic-stream/.env.local" << EOL
# AWS Cognito Configuration
NEXT_PUBLIC_COGNITO_USER_POOL_ID=$(terraform output -raw cognito_user_pool_id)
NEXT_PUBLIC_COGNITO_CLIENT_ID=$(terraform output -raw cognito_user_pool_client_id)
NEXT_PUBLIC_COGNITO_REGION=${TF_BACKEND_REGION}
NEXT_PUBLIC_COGNITO_DOMAIN=$(terraform output -raw cognito_domain)
NEXT_PUBLIC_API_URL=$(terraform output -raw api_gateway_url)
EOL
  
  echo "Setup complete! The .env.local file has been generated with the Cognito configuration."
else
  echo "Terraform apply cancelled."
fi
