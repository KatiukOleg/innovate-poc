include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "../../..//modules/networking"
}

locals {
  env = read_terragrunt_config(find_in_parent_folders("env.hcl")).locals
}

inputs = {
  cluster_name       = local.env.cluster_name
  vpc_cidr           = local.env.vpc_cidr
  az_count           = local.env.az_count
  single_nat_gateway = local.env.single_nat_gateway
}
