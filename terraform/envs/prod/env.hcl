locals {
  environment = "prod"
  aws_region = "eu-central-1"
  cluster_name = "eks-karpenter-prod"
  kubernetes_version = "1.37"
  karpenter_version = "1.15.4"
  vpc_cidr = "10.50.0.0/16"
  az_count = 3
  single_nat_gateway = false
  system_node_count = 2
  karpenter_replicas = 2
  nodepool_cpu_limit = 128
  enabled_cluster_log_types = [
    "api",
    "audit",
    "authenticator",
    "controllerManager",
    "scheduler"
  ]
}
