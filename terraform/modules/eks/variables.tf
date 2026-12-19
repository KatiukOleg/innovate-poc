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
  type    = string
  default = null
}

variable "environment" {
  type = string
}

variable "node_policies" {
  description = "List of AWS-managed IAM policy names attached to the EKS system node IAM role."
  type        = list(string)
  default = [
    "AmazonEKSWorkerNodePolicy",
    "AmazonEC2ContainerRegistryPullOnly"
  ]
}

variable "addon_versions" {
  description = "Pinned EKS add-on versions. Review them together with kubernetes_version."
  type = object({
    coredns                = string
    eks-pod-identity-agent = string
    kube-proxy             = string
    vpc-cni                = string
  })

  validation {
    condition     = alltrue([for v in values(var.addon_versions) : can(regex("^v[0-9]+\\.[0-9]+\\.[0-9]+-eksbuild\\.[0-9]+$", v))])
    error_message = "Every add-on version must be pinned as vX.Y.Z-eksbuild.N."
  }
}

variable "enabled_cluster_log_types" {
  description = "List of EKS control plane log types enabled for Cloudwatch logging."
  type        = list(string)
}