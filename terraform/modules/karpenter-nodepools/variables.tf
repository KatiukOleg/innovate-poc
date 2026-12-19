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
