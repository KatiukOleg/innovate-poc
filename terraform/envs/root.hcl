locals {
  env          = read_terragrunt_config(find_in_parent_folders("env.hcl")).locals
  account_id   = get_env("${upper(local.env.environment)}_AWS_ACCOUNT_ID")
  state_bucket = "eks-karpenter-poc-${local.account_id}-${local.env.aws_region}-${local.env.environment}-tfstate"

  # Tags for every AWS resource. Modules read them back with the
  # aws_default_tags data source to tag resources that AWS or Karpenter create.
  default_tags = {
    Project     = "eks-karpenter-poc"
    Environment = local.env.environment
    ManagedBy   = "Terraform"
  }
}

# Refuse `terragrunt destroy` on every unit of a protected environment.
prevent_destroy = local.env.deletion_protection

remote_state {
  backend = "s3"
  generate = {
    path      = "backend.tf"
    if_exists = "overwrite_terragrunt"
  }
  config = {
    bucket              = local.state_bucket
    key                 = "${path_relative_to_include()}/terraform.tfstate"
    region              = local.env.aws_region
    encrypt             = true
    use_lockfile        = true
    allowed_account_ids = [local.account_id]
    # Applied only when Terragrunt creates the bucket.
    s3_bucket_tags = local.default_tags
  }
}

generate "aws_provider" {
  path      = "aws-provider.tf"
  if_exists = "overwrite_terragrunt"
  contents  = <<-EOF
    provider "aws" {
      region = "${local.env.aws_region}"
      allowed_account_ids = ["${local.account_id}"]
      default_tags {
        tags = ${jsonencode(local.default_tags)}
      }
    }
  EOF
}
