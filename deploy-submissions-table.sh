#!/bin/bash

# Set AWS region
AWS_REGION=${AWS_REGION:-"us-west-2"}

# Set stack name
STACK_NAME="civic-stream-submissions-table"

# Deploy the CloudFormation template
aws cloudformation deploy \
  --template-file ./cloudformation/submissions-table.yaml \
  --stack-name $STACK_NAME \
  --capabilities CAPABILITY_IAM \
  --region $AWS_REGION

# Check if deployment was successful
if [ $? -eq 0 ]; then
  echo "Submissions table deployed successfully!"
  
  # Get the table name and ARN from the stack outputs
  TABLE_NAME=$(aws cloudformation describe-stacks --stack-name $STACK_NAME --region $AWS_REGION --query "Stacks[0].Outputs[?OutputKey=='SubmissionsTableName'].OutputValue" --output text)
  TABLE_ARN=$(aws cloudformation describe-stacks --stack-name $STACK_NAME --region $AWS_REGION --query "Stacks[0].Outputs[?OutputKey=='SubmissionsTableArn'].OutputValue" --output text)
  
  echo "Table Name: $TABLE_NAME"
  echo "Table ARN: $TABLE_ARN"
else
  echo "Failed to deploy submissions table."
  exit 1
fi
