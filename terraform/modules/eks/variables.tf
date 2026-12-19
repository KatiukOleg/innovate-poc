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
  description = "Trusted IPv4 CIDRs allowed to reach the public cluster endpoint."
  type        = list(string)

  validation {
    # EKS opens the endpoint to 0.0.0.0/0 when no CIDRs are given.
    condition     = length(var.public_access_cidrs) > 0
    error_message = "Provide at least one trusted CIDR for the public endpoint."
  }

  validation {
    # cidrnetmask fails on IPv6, which EKS rejects for IPv4 clusters.
    condition     = alltrue([for cidr in var.public_access_cidrs : try(cidrnetmask(cidr) != "" && tonumber(split("/", cidr)[1]) >= 16, false)])
    error_message = "Every public endpoint CIDR must be valid IPv4 with a prefix of /16 or longer, for example 203.0.113.10/32."
  }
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
  
  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "environment must be dev or prod."
  }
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

variable "deletion_protection" {
  description = "Block deletion of the EKS cluster until this is set to false and applied."
  type        = bool
}
