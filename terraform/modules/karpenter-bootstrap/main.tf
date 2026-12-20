data "aws_partition" "current" {}
data "aws_region" "current" {}
data "aws_caller_identity" "current" {}

locals {
  partition        = data.aws_partition.current.partition
  region           = data.aws_region.current.region
  account          = data.aws_caller_identity.current.account_id
  ec2              = "arn:${local.partition}:ec2:${local.region}"
  owned            = "kubernetes.io/cluster/${var.cluster_name}"
  create_resources = [for r in ["fleet", "instance", "volume", "network-interface", "launch-template", "spot-instances-request"] : "${local.ec2}:*:${r}/*"]
  request_tags = {
    StringEquals = {
      "aws:RequestTag/${local.owned}"       = "owned"
      "aws:RequestTag/eks:eks-cluster-name" = var.cluster_name
    }
    StringLike = { "aws:RequestTag/karpenter.sh/nodepool" = "*" }
  }
  resource_tags = {
    StringEquals = { "aws:ResourceTag/${local.owned}" = "owned" }
    StringLike   = { "aws:ResourceTag/karpenter.sh/nodepool" = "*" }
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
  for_each   = toset(["AmazonEKSWorkerNodePolicy", "AmazonEC2ContainerRegistryPullOnly"])
  role       = aws_iam_role.node.name
  policy_arn = "arn:${local.partition}:iam::aws:policy/${each.key}"
}

resource "aws_iam_instance_profile" "node" {
  name       = "${var.cluster_name}-karpenter-node"
  role       = aws_iam_role.node.name
  depends_on = [aws_iam_role_policy_attachment.node]
}

resource "aws_eks_access_entry" "node" {
  cluster_name  = var.cluster_name
  principal_arn = aws_iam_role.node.arn
  type          = "EC2_LINUX"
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
      Condition = { StringEquals = {
        "aws:RequestTag/kubernetes-namespace"       = "kube-system",
        "aws:RequestTag/kubernetes-service-account" = "karpenter",
        "aws:RequestTag/eks-cluster-name"           = var.cluster_name
      } }
    }]
  })
}

resource "aws_iam_role_policy" "lifecycle" {
  name = "node-lifecycle"
  role = aws_iam_role.controller.name
  policy = jsonencode({ Version = "2012-10-17", Statement = [
    { Effect = "Allow", Action = ["ec2:RunInstances", "ec2:CreateFleet"], Resource = concat(["${local.ec2}::image/*", "${local.ec2}::snapshot/*"], [for r in ["security-group", "subnet", "capacity-reservation", "placement-group"] : "${local.ec2}:*:${r}/*"]) },
    { Effect = "Allow", Action = ["ec2:RunInstances", "ec2:CreateFleet"], Resource = "${local.ec2}:*:launch-template/*", Condition = local.resource_tags },
    { Effect = "Allow", Action = ["ec2:RunInstances", "ec2:CreateFleet", "ec2:CreateLaunchTemplate"], Resource = local.create_resources, Condition = local.request_tags },
    { Effect = "Allow", Action = "ec2:CreateTags", Resource = local.create_resources, Condition = merge(local.request_tags, { StringEquals = merge(local.request_tags.StringEquals, { "ec2:CreateAction" = ["RunInstances", "CreateFleet", "CreateLaunchTemplate"] }) }) },
    { Effect = "Allow", Action = "ec2:CreateTags", Resource = "${local.ec2}:*:instance/*", Condition = merge(local.resource_tags, { StringEqualsIfExists = { "aws:RequestTag/eks:eks-cluster-name" = var.cluster_name }, "ForAllValues:StringEquals" = { "aws:TagKeys" = ["eks:eks-cluster-name", "karpenter.sh/nodeclaim", "Name"] } }) },
    { Effect = "Allow", Action = ["ec2:TerminateInstances", "ec2:RebootInstances", "ec2:DeleteLaunchTemplate"], Resource = ["${local.ec2}:*:instance/*", "${local.ec2}:*:launch-template/*"], Condition = local.resource_tags }
  ] })
}
resource "aws_iam_role_policy" "discovery" {
  name = "resource-discovery"
  role = aws_iam_role.controller.name
  policy = jsonencode({ Version = "2012-10-17", Statement = [
    { Effect = "Allow", Action = [for a in ["CapacityReservations", "Images", "Instances", "InstanceStatus", "InstanceTypeOfferings", "InstanceTypes", "LaunchTemplates", "PlacementGroups", "SecurityGroups", "SpotPriceHistory", "Subnets"] : "ec2:Describe${a}"], Resource = "*", Condition = { StringEquals = { "aws:RequestedRegion" = local.region } } },
    { Effect = "Allow", Action = "ssm:GetParameter", Resource = "arn:${local.partition}:ssm:${local.region}::parameter/aws/service/*" },
    { Effect = "Allow", Action = ["pricing:GetProducts", "iam:ListInstanceProfiles"], Resource = "*" },
    { Effect = "Allow", Action = "iam:GetInstanceProfile", Resource = aws_iam_instance_profile.node.arn },
    { Effect = "Allow", Action = "eks:DescribeCluster", Resource = var.cluster_arn },
    { Effect = "Allow", Action = "iam:PassRole", Resource = aws_iam_role.node.arn, Condition = { StringEquals = { "iam:PassedToService" = "ec2.amazonaws.com" } } }
  ] })
}
resource "aws_eks_pod_identity_association" "controller" {
  cluster_name    = var.cluster_name
  namespace       = "kube-system"
  service_account = "karpenter"
  role_arn        = aws_iam_role.controller.arn
  depends_on      = [aws_iam_role_policy.lifecycle, aws_iam_role_policy.discovery, aws_iam_role_policy.interruption]
}