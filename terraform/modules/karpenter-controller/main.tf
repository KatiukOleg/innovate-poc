provider "helm" {
  kubernetes = {
    host                   = var.cluster_endpoint
    cluster_ca_certificate = base64decode(var.cluster_ca)
    exec = {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "aws"
      args        = ["eks", "get-token", "--cluster-name", var.cluster_name, "--region", var.aws_region]
    }
  }
}
resource "helm_release" "crds" {
  name       = "karpenter-crd"
  namespace  = "kube-system"
  repository = "oci://public.ecr.aws/karpenter"
  chart      = "karpenter-crd"
  version    = var.karpenter_version
  wait       = true
  timeout    = 600
}
resource "helm_release" "controller" {
  name       = "karpenter"
  namespace  = "kube-system"
  repository = "oci://public.ecr.aws/karpenter"
  chart      = "karpenter"
  version    = var.karpenter_version
  skip_crds  = true
  wait       = true
  atomic     = true
  timeout    = 600
  values = [yamlencode({
    replicas       = var.karpenter_replicas
    serviceAccount = { create = true, name = "karpenter" }
    nodeSelector   = { "node-role" = "system", "kubernetes.io/os" = "linux" }
    settings       = { clusterName = var.cluster_name, clusterEndpoint = var.cluster_endpoint, interruptionQueue = var.interruption_queue_name }
    controller     = { resources = { requests = { cpu = "500m", memory = "512Mi" }, limits = { memory = "1Gi" } } }
  })]
  depends_on = [helm_release.crds]
  lifecycle {
    precondition {
      condition     = length(var.controller_association_id) > 0
      error_message = "Deploy Karpenter Pod Identity association first."
    }
  }
}
