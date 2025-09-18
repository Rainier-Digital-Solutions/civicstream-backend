terraform {
  backend "s3" {
    # This will be configured when initializing the backend with the -backend-config flag
    # Example: terraform init -backend-config="bucket=your-bucket-name" -backend-config="key=path/to/terraform.tfstate" -backend-config="region=us-west-2"
    # The following variables need to be provided during initialization:
    # - bucket: The name of the S3 bucket to store the state file
    # - key: The path to the state file within the bucket
    # - region: The AWS region where the S3 bucket is located
    # - dynamodb_table: (Optional) The name of the DynamoDB table to use for state locking
    # - encrypt: (Optional) Whether to enable server-side encryption of the state file
  }
}
