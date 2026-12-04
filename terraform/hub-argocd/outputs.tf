output "argocd_dashboard" {
  description = "Open the Argo CD UI (admin login is disabled; kube RBAC authenticates you)."
  value       = "aws eks update-kubeconfig --region ${var.region} --name ${local.cluster_name} --alias hub && argocd admin dashboard -n argocd"
}
