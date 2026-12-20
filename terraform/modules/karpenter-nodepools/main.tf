data "aws_default_tags" "current" {}

provider "kubernetes" {
  host                   = var.cluster_endpoint
  cluster_ca_certificate = base64decode(var.cluster_ca)
  exec {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "aws"
    args        = ["eks", "get-token", "--cluster-name", var.cluster_name, "--region", var.aws_region]
  }
}

resource "kubernetes_namespace_v1" "demo" {
  metadata {
    name   = "demo"
    labels = { "pod-security.kubernetes.io/enforce" = "baseline" }
  }
}

resource "kubernetes_manifest" "nodeclass" {
  manifest = {
    apiVersion = "karpenter.k8s.aws/v1"
    kind       = "EC2NodeClass"
    metadata   = { name = "al2023" }
    spec = {
      amiSelectorTerms           = [{ alias = var.ami_alias }]
      instanceProfile            = var.instance_profile_name
      subnetSelectorTerms        = [{ tags = { "karpenter.sh/discovery" = var.cluster_name } }]
      securityGroupSelectorTerms = [{ id = var.cluster_security_group_id }]
      associatePublicIPAddress   = false
      metadataOptions            = { httpEndpoint = "enabled", httpTokens = "required", httpPutResponseHopLimit = 1 }
      blockDeviceMappings        = [{ deviceName = "/dev/xvda", ebs = { volumeSize = "30Gi", volumeType = "gp3", encrypted = true, deleteOnTermination = true } }]
      # Same tags as Terraform resources, but these nodes are created and removed by Karpenter.
      tags = merge(data.aws_default_tags.current.tags, { ManagedBy = "Karpenter" })
    }
  }
  lifecycle {
    precondition {
      condition     = can(regex("^al2023@v[0-9]{8}$", var.ami_alias)) && var.controller_release == "karpenter"
      error_message = "Install the controller first and supply a pinned AL2023 alias (al2023@vYYYYMMDD)."
    }
  }
}

# One NodePool per processor architecture. Developers choose one with the
# karpenter.sh/nodepool node selector (see terraform/README.md):
#   amd64: x86 instances from Intel and AMD, such as c6i, m7i or r6a.
#   arm64: AWS Graviton instances, such as c7g, m7g or r8g. Usually cheaper than
#          x86 for the same work, so this is the default choice for workloads.
# Both pools share the same rules below, and Karpenter picks the cheapest
# instance that fits the pending pods.
resource "kubernetes_manifest" "nodepool" {
  for_each = toset(["amd64", "arm64"])
  manifest = {
    apiVersion = "karpenter.sh/v1"
    kind       = "NodePool"
    metadata   = { name = each.key }
    spec = {
      template = {
        spec = {
          nodeClassRef           = { group = "karpenter.k8s.aws", kind = "EC2NodeClass", name = "al2023" }
          expireAfter            = "720h"
          terminationGracePeriod = "1h"
          requirements = [
            # "arm64" limits this pool to Graviton instances, "amd64" to x86.
            { key = "kubernetes.io/arch", operator = "In", values = [each.key] },
            { key = "kubernetes.io/os", operator = "In", values = ["linux"] },
            { key = "karpenter.sh/capacity-type", operator = "In", values = var.nodepool_capacity_types },
            { key = "karpenter.k8s.aws/instance-category", operator = "In", values = ["c", "m", "r"] },
            # Generation 6 or newer: Graviton2 (6g) and later, and current Intel and AMD types.
            { key = "karpenter.k8s.aws/instance-generation", operator = "Gt", values = ["5"] },
            { key = "karpenter.k8s.aws/instance-cpu", operator = "In", values = ["2", "4", "8", "16"] }
          ]
        }
      }
      limits     = { cpu = tostring(var.nodepool_cpu_limit) }
      disruption = { consolidationPolicy = "WhenEmptyOrUnderutilized", consolidateAfter = "2m", budgets = [{ nodes = "10%" }] }
    }
  }
  depends_on = [kubernetes_manifest.nodeclass]
}
