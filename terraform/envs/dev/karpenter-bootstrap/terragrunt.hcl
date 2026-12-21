include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "../../..//modules/karpenter-bootstrap"
}

locals {
  env = read_terragrunt_config(find_in_parent_folders("env.hcl")).locals
}

dependency "eks" {
  config_path = "../eks"

  # Stand-ins for validate/plan before the dependency is applied; apply needs real outputs.
  mock_outputs_allowed_terraform_commands = ["validate", "plan"]
  mock_outputs_merge_strategy_with_state  = "shallow"
  mock_outputs = {
    cluster_name              = local.env.cluster_name
    cluster_arn               = "arn:aws:eks:${local.env.aws_region}:111122223333:cluster/${local.env.cluster_name}"
    cluster_endpoint          = "https://mock-cluster-endpoint.invalid"
    cluster_ca                = "bW9jaw==" # base64 of "mock"
    cluster_security_group_id = "sg-00000000000000000"
  }
}

inputs = {
  cluster_name                    = dependency.eks.outputs.cluster_name
  cluster_arn                     = dependency.eks.outputs.cluster_arn
  create_spot_service_linked_role = local.env.create_spot_service_linked_role
}
