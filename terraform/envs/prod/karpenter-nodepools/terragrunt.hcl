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
}

dependency "karpenter_bootstrap" {
  config_path = "../karpenter-bootstrap"
}

dependency "karpenter_controller" {
  config_path = "../karpenter-controller"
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
