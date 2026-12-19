variable "cluster_name" {
    type = string
}

variable "kubernetes_version" {
    type = string
}

variable "private_subnet_ids" {
    type = list(string)
}

variable "system_node_count" {
    type = number
}

variable "public_access_cidrs" {
    type = list(string)
}

variable "admin_role_arn" {
    type = string
}

variable "developer_role_arn" {
    type = string
    default = null
}

variable "environment" {
    type = string
}

variable "node_policies" {
    description = "List of AWS-managed IAM policy names attached to the EKS system node IAM role."
    type = list(string)
    default = [ 
        "AmazonEKSWorkerNodePolicy",
        "AmazonEC2ContainerRegistryPullOnly"
    ]
}

variable "addons" {
    description = "List of EKS add-on names"
    type = list(string)
    default = [
        "vpc-cni",
        "kube-proxy",
        "eks-pod-identity-agent",
        "coredns"
    ]
}

variable "enabled_cluster_log_types" {
    description = "List of EKS control plane log types enabled for Cloudwatch logging."
    type = list(string)
}