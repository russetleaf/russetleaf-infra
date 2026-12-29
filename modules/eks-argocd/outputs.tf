output "namespace" {
  description = "The namespace Argo CD runs in."
  value       = kubernetes_namespace_v1.argocd.metadata[0].name
}

output "chart_version" {
  description = "The argo-cd chart version installed at this demo-up."
  value       = helm_release.argocd.version
}
