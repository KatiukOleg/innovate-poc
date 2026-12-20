locals {
  environment         = "prod"
  aws_region          = "eu-central-1"
  cluster_name        = "eks-karpenter-prod"
  kubernetes_version  = "1.37"
  deletion_protection = true
  karpenter_version   = "1.15.4"
  # aws eks describe-addon-versions --kubernetes-version <version> --addon-name <name>
  addon_versions = {
    coredns                = "v1.14.7-eksbuild.35"
    eks-pod-identity-agent = "v1.4.1-eksbuild.3"
    kube-proxy             = "v1.37.0-eksbuild.51"
    vpc-cni                = "v1.23.2-eksbuild.12"
  }
  vpc_cidr                        = "10.50.0.0/16"
  az_count                        = 3
  single_nat_gateway              = false
  system_node_count               = 2
  karpenter_replicas              = 2
  nodepool_cpu_limit              = 128
  nodepool_capacity_types         = ["on-demand"]
  create_spot_service_linked_role = false
  system_instance_types = [
    "m6i.large",
    "m7i.large"
  ]
  enabled_cluster_log_types = [
    "api",
    "audit",
    "authenticator",
    "controllerManager",
    "scheduler"
  ]
}
