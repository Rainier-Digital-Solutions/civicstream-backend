#!/bin/bash

# Deploy the User Profiles DynamoDB table using CloudFormation
# This script assumes AWS CLI is configured with appropriate credentials

# Set variables
STACK_NAME="civic-stream-user-profiles"
TEMPLATE_FILE="cloudformation/user-profiles-table.yaml"
REGION=${AWS_REGION:-"us-west-2"}

# Check if AWS CLI is installed
if ! command -v aws &> /dev/null; then
    echo "AWS CLI is not installed. Please install it first."
    exit 1
fi

echo "Deploying User Profiles DynamoDB table..."
echo "Stack name: $STACK_NAME"
echo "Template file: $TEMPLATE_FILE"
echo "Region: $REGION"

# Deploy the CloudFormation stack
aws cloudformation deploy \
    --stack-name $STACK_NAME \
    --template-file $TEMPLATE_FILE \
    --region $REGION \
    --capabilities CAPABILITY_IAM \
    --no-fail-on-empty-changeset

# Check if deployment was successful
if [ $? -eq 0 ]; then
    echo "Deployment successful!"
    
    # Get the outputs from the CloudFormation stack
    echo "Getting stack outputs..."
    aws cloudformation describe-stacks \
        --stack-name $STACK_NAME \
        --region $REGION \
        --query "Stacks[0].Outputs" \
        --output table
else
    echo "Deployment failed."
    exit 1
fi
