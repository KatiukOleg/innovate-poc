locals {
  env          = read_terragrunt_config(find_in_parent_folders("env.hcl")).locals
  account_id   = get_env("${upper(local.env.environment)}_AWS_ACCOUNT_ID")
  state_bucket = "eks-karpenter-poc-${local.account_id}-${local.env.aws_region}-${local.env.environment}-tfstate"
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
        tags = {
          Project = "eks-karpenter-poc"
          Environment = "${local.env.environment}"
          ManagedBy = "Terraform"
        }
      }
    }
  EOF
}
