variable "cluster_name" {
  type = string
}

variable "cluster_endpoint" {
  type = string
}

variable "cluster_ca" {
  type = string
}

variable "aws_region" {
  type = string
}

variable "cluster_security_group_id" {
  type = string
}

variable "instance_profile_name" {
  type = string
}

variable "controller_release" {
  type = string
}

variable "ami_alias" {
  type = string
}

variable "nodepool_cpu_limit" {
  type = number
}

variable "nodepool_capacity_types" {
  description = "EC2 capacity types Karpenter may launch. With both, it prefers spot and falls back to on-demand."
  type        = list(string)

  validation {
    condition     = length(var.nodepool_capacity_types) > 0 && alltrue([for type in var.nodepool_capacity_types : contains(["spot", "on-demand"], type)])
    error_message = "nodepool_capacity_types must contain spot, on-demand or both."
  }
}
