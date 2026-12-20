output "nodepool_names" {
  value = sort(keys(kubernetes_manifest.nodepool))
}
