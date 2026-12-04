data "aws_caller_identity" "current" {}

locals {
  name           = "${var.project}-hub"
  apply_role_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/${var.project}-gha-apply-${var.environment}"
  admin_view     = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSAdminViewPolicy"
  cluster_admin  = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
}

# The hub is a normal cluster; what makes it the hub is Argo CD (hub-argocd stack).
# Its API stays public (IAM-authenticated): GitHub-hosted runners install Argo CD
# and every spoke stack writes its registration Secret here.
module "cluster" {
  source = "../modules/cluster"

  name               = local.name
  vpc_cidr           = var.vpc_cidr
  kubernetes_version = var.kubernetes_version

  node_group = merge(var.node_group, { max_unavailable = 1 })

  kms_key_administrators = [local.apply_role_arn]

  access_entries = merge(
    {
      deployer = { principal_arn = local.apply_role_arn, policy_arn = local.cluster_admin }
      ci-plan  = { principal_arn = var.plan_role_arn, policy_arn = local.admin_view }
    },
    { for i, arn in var.cluster_admin_arns : "admin-${i}" => { principal_arn = arn, policy_arn = local.cluster_admin } }
  )
}
