include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "../../..//modules/karpenter-controller"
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

inputs = {
  cluster_name              = dependency.eks.outputs.cluster_name
  cluster_endpoint          = dependency.eks.outputs.cluster_endpoint
  cluster_ca                = dependency.eks.outputs.cluster_ca
  aws_region                = local.env.aws_region
  karpenter_version         = local.env.karpenter_version
  karpenter_replicas        = local.env.karpenter_replicas
  controller_association_id = dependency.karpenter_bootstrap.outputs.controller_association_id
  interruption_queue_name   = dependency.karpenter_bootstrap.outputs.interruption_queue_name
}
