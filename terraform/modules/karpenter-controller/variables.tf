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

variable "karpenter_version" {
  type = string
}

variable "karpenter_replicas" {
  type = number
}

variable "controller_association_id" {
  type = string
}

variable "interruption_queue_name" {
  type = string
}
