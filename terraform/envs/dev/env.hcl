locals {
  environment = "dev"
  aws_region = "eu-central-1"
  cluster_name = "eks-karpenter-dev"
  kubernetes_version = "1.37"
  karpenter_version = "1.15.4"
  vpc_cidr = "10.40.0.0/16"
  az_count = 2
  single_nat_gateway = true
  system_node_count = 1
  karpenter_replicas = 1
  nodepool_cpu_limit = 32
  enabled_cluster_log_types = [
    "api",
    "audit"
  ]
}
