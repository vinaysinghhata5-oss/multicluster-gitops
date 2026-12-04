# ===================== Self-registration into the hub =====================
# A declarative Argo CD cluster: a Secret labelled secret-type=cluster in the hub's
# argocd namespace. awsAuthConfig makes Argo CD fetch a short-lived EKS token with
# its Pod Identity role (no bearer token stored). Labels drive the ApplicationSet
# cluster generator; annotations carry per-cluster Helm values.
#
# Adding a cluster = one more tfvars file for this stack. No ApplicationSet edits.
resource "kubernetes_secret_v1" "argocd_cluster" {
  metadata {
    name      = "cluster-${local.name}"
    namespace = "argocd"
    labels = merge({
      "argocd.argoproj.io/secret-type" = "cluster"
      "env"                            = var.environment
      "region"                         = var.region
      "role"                           = "spoke"
      "workload/ecommerce"             = "true"
    }, var.cluster_labels)
    annotations = {
      "cluster_name" = module.cluster.cluster_name
      "aws_region"   = var.region
      "vpc_id"       = module.cluster.vpc_id
    }
  }

  data = {
    name   = local.name
    server = module.cluster.cluster_endpoint
    config = jsonencode({
      awsAuthConfig   = { clusterName = module.cluster.cluster_name }
      tlsClientConfig = { insecure = false, caData = module.cluster.cluster_certificate_authority_data }
    })
  }
}
