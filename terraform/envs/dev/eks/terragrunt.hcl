include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "../../..//modules/eks"
}

locals {
  env = read_terragrunt_config(find_in_parent_folders("env.hcl")).locals
}

dependency "network" {
  config_path = "../networking"

  # Stand-ins for validate/plan before the dependency is applied; apply needs real outputs.
  mock_outputs_allowed_terraform_commands = ["validate", "plan"]
  mock_outputs_merge_strategy_with_state  = "shallow"
  mock_outputs = {
    private_subnet_ids = ["subnet-00000000000000001", "subnet-00000000000000002"]
  }
}

inputs = {
  cluster_name              = local.env.cluster_name
  kubernetes_version        = local.env.kubernetes_version
  deletion_protection       = local.env.deletion_protection
  addon_versions            = local.env.addon_versions
  private_subnet_ids        = dependency.network.outputs.private_subnet_ids
  system_node_count         = local.env.system_node_count
  environment               = local.env.environment
  public_access_cidrs       = compact([for cidr in split(",", get_env("${upper(local.env.environment)}_EKS_ACCESS_CIDRS")) : trimspace(cidr)])
  admin_role_arn            = get_env("${upper(local.env.environment)}_EKS_ADMIN_ROLE_ARN")
  developer_role_arn        = get_env("${upper(local.env.environment)}_EKS_DEVELOPER_ROLE_ARN", "") == "" ? null : get_env("${upper(local.env.environment)}_EKS_DEVELOPER_ROLE_ARN")
  system_instance_types     = local.env.system_instance_types
  enabled_cluster_log_types = local.env.enabled_cluster_log_types
}
