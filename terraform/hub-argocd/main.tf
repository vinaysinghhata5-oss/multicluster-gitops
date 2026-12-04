locals {
  cluster_name  = "${var.project}-hub"
  namespace     = "argocd"
  slack_enabled = nonsensitive(var.slack_bot_token != "")
}

# Stacks share a naming contract, not each other's state files.
data "aws_eks_cluster" "hub" {
  name = local.cluster_name
}

data "aws_iam_role" "argocd" {
  name = "${var.project}-argocd" # created by bootstrap/
}

resource "kubernetes_namespace_v1" "argocd" {
  metadata {
    name = local.namespace
    labels = {
      "pod-security.kubernetes.io/enforce" = "baseline"
      "pod-security.kubernetes.io/warn"    = "restricted"
    }
  }
}
