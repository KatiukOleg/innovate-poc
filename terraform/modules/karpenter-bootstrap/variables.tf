variable "cluster_name" {
  type = string
}

variable "cluster_arn" {
  type = string
}

variable "create_spot_service_linked_role" {
  description = "Create the account-wide EC2 Spot service-linked role. Set to false if the account already has it."
  type        = bool
}
