locals {
  environment         = "dev"
  aws_region          = "eu-central-1"
  cluster_name        = "eks-karpenter-dev"
  kubernetes_version  = "1.37"
  deletion_protection = false
  karpenter_version   = "1.15.4"
  # aws eks describe-addon-versions --kubernetes-version <version> --addon-name <name>
  addon_versions = {
    coredns                = "v1.14.7-eksbuild.35"
    eks-pod-identity-agent = "v1.4.1-eksbuild.3"
    kube-proxy             = "v1.37.0-eksbuild.51"
    vpc-cni                = "v1.23.2-eksbuild.12"
  }
  vpc_cidr                        = "10.40.0.0/16"
  az_count                        = 2
  single_nat_gateway              = true
  system_node_count               = 1
  karpenter_replicas              = 1
  nodepool_cpu_limit              = 32
  nodepool_capacity_types         = ["spot", "on-demand"]
  create_spot_service_linked_role = true
  system_instance_types = [
    "m6i.large",
    "m7i.large"
  ]
  enabled_cluster_log_types = [
    "api",
    "audit"
  ]
}
