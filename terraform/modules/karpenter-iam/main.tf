data "aws_partition" "current" {}
data "aws_region" "current" {}
data "aws_caller_identity" "current" {}

locals {
  partition = data.aws_partition.current.partition
  region = data.aws_region.current.region
  account = data.aws_caller_identity.current.account_id
  ec2 = "arn:${local.partition}:ec2:${local.region}"
  owned = "kubernetes.io/cluster/${var.cluster_name}"
  create_resources = [for r in ["fleet", "instance", "volume", "network-interface", "launch-template", "spot-instances-request"] : "${local.ec2}:*:${r}/*"]
  request_tags = {
    StringEquals = {
        "aws:RequestTag/${local.owned}" = "owned"
        "aws:RequestTag/eks:eks-cluster-name" = var.cluster_name
    }
    StringLike = { "aws:RequestTag/karpenter.sh/nodepool" = "*" }
  }
  resource_tags = {
    StringEquals = { "aws:ResourceTag/${local.owned}" = "owned" }
    StringLike = { "aws:ResourceTag/karpenter.sh/nodepool" = "*" }
  }
}

resource "aws_iam_role" "node" {
    name = "${var.cluster_name}-karpenter-node"
    assume_role_policy = jsonencode({
        Version = "2012-10-17",
        Statement = [{
            Effect = "Allow",
            Action = "sts:AssumeRole",
            Principal = {
                Service = "ec2.amazonaws.com"
            }
        }]
    })
}

resource "aws_iam_role_policy_attachment" "node" {
    for_each = toset(["AmazonEKSWorkerNodePolicy", "AmazonEC2ContainerRegistryPullOnly"])
    role = aws_iam_role.node.name
    policy_arn = "arn:${local.partition}:iam::aws:policy/${each.key}"
}

resource "aws_iam_instance_profile" "node" {
    name = "${var.cluster_name}-karpenter-node"
    role = aws_iam_role.node.name
    depends_on = [ aws_iam_role_policy_attachment.node ]
}

resource "aws_eks_access_entry" "node" {
    cluster_name = var.cluster_name
    principal_arn = aws_iam_role.node.arn
    type = "EC2-LINUX"
}

resource "aws_iam_role" "controller" {
    name = "${var.cluster_name}-karpenter-controller"
    assume_role_policy = jsonencode({
        Version = "2012-10-17", Statement = [{
            Effect = "Allow",
            Action = ["sts:AssumeRole", "sts:TagSession"],
            Principal = {
                Service = "pods.eks.amazonaws.com"
            },
            Condition = {StringEquals = {
                "aws:RequestTag/kubernetes-namespace" = "kube-system",
                "aws:RequestTag/kubernetes-service-account" = "karpenter",
                "aws:RequestTag/eks-cluster-name" = var.cluster_name
            }}
        }]
    })
}