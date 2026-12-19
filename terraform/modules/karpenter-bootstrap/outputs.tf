output "instance_profile_name" {
  value = aws_iam_instance_profile.node.name
}

output "node_role_arn" {
  value = aws_iam_role.node.arn
}

output "controller_association_id" {
  value = aws_eks_pod_identity_association.controller.association_id
}

output "interruption_queue_name" {
  value = aws_sqs_queue.interruption.name
}
