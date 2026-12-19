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

dependency "karpenter_iam" {
  config_path = "../karpenter-iam"
}

inputs = {
  cluster_name = dependency.eks.outputs.cluster_name
  cluster_endpoint = dependency.eks.outputs.cluster_endpoint
  cluster_ca = dependency.eks.outputs.cluster_ca
  aws_region = local.env.aws_region
  karpenter_version = local.env.karpenter_version
  karpenter_replicas = local.env.karpenter_replicas
  controller_association_id = dependency.karpenter_iam.outputs.controller_association_id
}
