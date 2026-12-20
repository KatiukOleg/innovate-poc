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
  description = "Public IPv4 ranges allowed to reach the cluster API, for example [\"<your-public-ip>/32\"] for a single address."
  type        = list(string)

  validation {
    # Stops the plan when the list is empty. Without this check, AWS would default to 0.0.0.0/0.
    condition     = length(var.public_access_cidrs) > 0
    error_message = "Provide at least one trusted CIDR for the public endpoint."
  }

  validation {
    # Allows /16 to /32, so nobody can open the API to most of the internet by mistake.
    # IPv6 is rejected because EKS does not accept it for IPv4 clusters.
    condition     = alltrue([for cidr in var.public_access_cidrs : try(cidrnetmask(cidr) != "" && tonumber(split("/", cidr)[1]) >= 16, false)])
    error_message = "Each entry must be an IPv4 range from /16 to /32. Use <your-public-ip>/32 for one address or <office-network>/24 for an office network."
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

variable "system_instance_types" {
  description = "List of instance types for system node group"
  type        = list(string)
}

variable "enabled_cluster_log_types" {
  description = "List of EKS control plane log types enabled for Cloudwatch logging."
  type        = list(string)
}

variable "deletion_protection" {
  description = "Block deletion of the EKS cluster until this is set to false and applied."
  type        = bool
}
