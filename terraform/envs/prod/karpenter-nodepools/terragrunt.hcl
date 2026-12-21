include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "../../..//modules/karpenter-nodepools"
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

dependency "karpenter_bootstrap" {
  config_path = "../karpenter-bootstrap"

  # Stand-ins for validate/plan before the dependency is applied; apply needs real outputs.
  mock_outputs_allowed_terraform_commands = ["validate", "plan"]
  mock_outputs_merge_strategy_with_state  = "shallow"
  mock_outputs = {
    instance_profile_name     = "${local.env.cluster_name}-karpenter-node"
    controller_association_id = "a-00000000000000000"
    interruption_queue_name   = "${local.env.cluster_name}-karpenter-interruption"
  }
}

dependency "karpenter_controller" {
  config_path = "../karpenter-controller"

  # Stand-ins for validate/plan before the dependency is applied; apply needs real outputs.
  mock_outputs_allowed_terraform_commands = ["validate", "plan"]
  mock_outputs_merge_strategy_with_state  = "shallow"
  mock_outputs = {
    controller_release = "karpenter"
  }
}

inputs = {
  cluster_name              = dependency.eks.outputs.cluster_name
  cluster_endpoint          = dependency.eks.outputs.cluster_endpoint
  cluster_ca                = dependency.eks.outputs.cluster_ca
  aws_region                = local.env.aws_region
  cluster_security_group_id = dependency.eks.outputs.cluster_security_group_id
  instance_profile_name     = dependency.karpenter_bootstrap.outputs.instance_profile_name
  controller_release        = dependency.karpenter_controller.outputs.controller_release
  ami_alias                 = get_env("${upper(local.env.environment)}_KARPENTER_AMI_ALIAS")
  nodepool_cpu_limit        = local.env.nodepool_cpu_limit
  nodepool_capacity_types   = local.env.nodepool_capacity_types
}
