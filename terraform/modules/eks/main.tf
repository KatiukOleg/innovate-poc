data "aws_partition" "current" {}

locals {
  partition = data.aws_partition.current.partition
  node_policies = toset(["AmazonEKSWorkerNodePolicy", "AmazonEC2ContainerRegistryPullOnly"])
  addons = toset(["vpc-cni", "kube-proxy", "eks-pod-identity-agent", "coredns"])
}

resource "aws_iam_role" "cluster" {
    name = "${var.cluster_name}-control-plane"
    assume_role_policy = jsonencode({
        Version = "2012-10-17",
        Statement = [
            {
                Effect = "Allow",
                Action = "sts:AssumeRole",
                Principal = {
                    Service = "eks.amazonaws.com"
                }
            }
        ]
    })
}

resource "aws_iam_role_policy_attachment" "cluster" {
    role = aws_iam_role.cluster.name
    policy_arn = "arn:${local.partition}:iam::aws:policy/AmazonEKSClusterPolicy"
}

resource "aws_cloudwatch_log_group" "cluster" {
    name = "/aws/eks/${var.cluster_name}/cluster"
    retention_in_days = var.environment == "prod" ? 7 : 3
}

resource "aws_eks_cluster" "this" {
    name = var.cluster_name
    version = var.kubernetes_version
    role_arn = aws_iam_role.cluster.arn
    bootstrap_self_managed_addons = false
    enabled_cluster_log_types = var.environment == "prod" ? ["api", "audit", "authenticator", "controllerManager", "scheduler"] : ["api", "audit"] 
    access_config {
      authentication_mode = "API"
      bootstrap_cluster_creator_admin_permissions = false
    }
    vpc_config {
      subnet_ids = var.private_subnet_ids
      endpoint_private_access = true
      endpoint_public_access = true
      public_access_cidrs = var.public_access_cidrs
    }
    depends_on = [ aws_iam_role_policy_attachment.cluster, aws_cloudwatch_log_group.cluster ]
    lifecycle {
      precondition {
        condition = length(var.public_access_cidrs) > 0 && !contains(var.public_access_cidrs, "0.0.0.0/0") && !contains(var.public_access_cidrs, "::/0")
        error_message = "Provide explicit trusted public endpoint CIDRs"
      }
    }
}

resource "aws_eks_access_entry" "admin" {
    cluster_name = aws_eks_cluster.this.name
    principal_arn = var.admin_role_arn
    type = "STANDARD"
}

resource "aws_eks_access_policy_association" "admin" {
    cluster_name = aws_eks_cluster.this.name
    principal_arn = aws_eks_access_entry.admin.principal_arn
    policy_arn = "arn:${local.partition}:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
    access_scope {
      type = "cluster"
    }
}

resource "aws_eks_access_entry" "developer" {
    count = var.developer_role_arn == null ? 0 : 1
    cluster_name = aws_eks_cluster.this.name
    principal_arn = var.developer_role_arn
    type = "STANDARD"
}

resource "aws_eks_access_policy_association" "developer" {
    count = var.developer_role_arn == null ? 0 : 1
    cluster_name = aws_eks_cluster.this.name
    principal_arn = aws_eks_cluster.this.name
    policy_arn = "arn:${local.partition}:eks::aws:cluster-access-policy/AmazonEKSEditPolicy"
    access_scope {
      type = "namespace"
      namespaces = ["demo"]
    }
}

resource "aws_iam_role" "system" {
    name = "${var.cluster_name}-system-node"
    assume_role_policy = jsonencode({
        Version = "2012-10-17",
        Statement = [{
            Effect = "Allow",
            Action = "sts:Assumerole",
            Principal = {
                Service = "ec2.amazonaws.com"
            }
        }]
    })
}

resource "aws_iam_role_policy_attachment" "system" {
    for_each = local.node_policies
    role = aws_iam_role.system.name
    policy_arn = "arn:${local.partition}:iam::aws:policy/${each.key}"
}

resource "aws_iam_role" "cni" {
    name = "${var.cluster_name}-vpc-cni"
    assume_role_policy = jsonencode({
        Version = "2012-10-17",
        Statement = [{
            Effect = "Allow",
            Action = ["sts:AssumeRole", "sts:TagSession"],
            Principal = {
                Service = "pods.eks.amazonaws.com"
            }
        }]
    })
}

resource "aws_iam_role_policy_attachment" "cni" {
    role = aws_iam_role.cni.name
    policy_arn = "arn:${local.partition}:iam::aws:policy/AmazonEKS_CNI_Policy"
}

data "aws_eks_addon_version" "this" {
    for_each = local.addons
    addon_name = each.key
    kubernetes_version = var.kubernetes_version
    most_recent = false
}

resource "aws_eks_addon" "identity" {
    cluster_name = aws_eks_cluster.this.name
    addon_name = "eks-pod-identity-agent"
    addon_version = data.aws_eks_addon_version.this["eks-pod-identity-agent"].version
}

resource "aws_eks_addon" "cni" {
    cluster_name = aws_eks_cluster.this.name
    addon_name = "vpc-cni"
    addon_version = data.aws_eks_addon_version.this["vpc-cni"].version
    pod_identity_association {
      role_arn = aws_iam_role.cni.arn
      service_account = "aws-node"
    }
    depends_on = [ aws_eks_addon.identity, aws_iam_role_policy_attachment.cni ]
}

resource "aws_eks_addon" "proxy" {
    cluster_name = aws_eks_cluster.this.name
    addon_name = "kube-proxy"
    addon_version = data.aws_eks_addon_version.this["kube-proxy"].version
}

resource "aws_eks_node_group" "system" {
    cluster_name = aws_eks_cluster.this.name
    node_group_name = "system"
    node_role_arn = aws_iam_role.system.arn
    subnet_ids = var.private_subnet_ids
    ami_type = "AL2023_x86_64_STANDARD"
    instance_types = ["m6i.small", "m7i.small"]
    capacity_type = "ON_DEMAND"
    disk_size = 30
    labels = { "node-role" = "system" }
    scaling_config {
      desired_size = var.system_node_count
      min_size = var.system_node_count
      max_size = var.system_node_count + 1
    }
    update_config {
      max_unavailable = 1
    }
    depends_on = [ aws_iam_role_policy_attachment.system, aws_eks_addon.cni, aws_eks_addon.proxy ]
}

resource "aws_eks_addon" "dns" {
    cluster_name = aws_eks_cluster.this.name
    addon_name = "coredns"
    addon_version = data.aws_eks_addon_version.this["coredns"].version
    depends_on = [ aws_eks_node_group.system ]
}