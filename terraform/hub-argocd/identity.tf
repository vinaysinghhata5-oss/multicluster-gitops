# ===================== How the hub authenticates to spokes =====================
# These Argo CD components open connections to remote clusters. Pod Identity hands
# them credentials for the shared `mcgitops-argocd` role; argocd-k8s-auth turns
# those into an EKS token (presigned sts:GetCallerIdentity), and each spoke maps
# the role to cluster access with an access entry. No long-lived tokens anywhere.
locals {
  argocd_remote_service_accounts = toset([
    "argocd-application-controller",    # reconciles apps on every cluster
    "argocd-server",                    # UI/API live views of remote resources
    "argocd-applicationset-controller", # cluster generator reads cluster secrets
  ])
}

resource "aws_eks_pod_identity_association" "argocd" {
  for_each = local.argocd_remote_service_accounts

  cluster_name    = local.cluster_name
  namespace       = local.namespace
  service_account = each.key
  role_arn        = data.aws_iam_role.argocd.arn
}
