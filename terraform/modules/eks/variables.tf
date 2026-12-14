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