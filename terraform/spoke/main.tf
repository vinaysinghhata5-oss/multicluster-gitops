data "aws_caller_identity" "current" {}

locals {
  name           = "${var.project}-${var.spoke_name}"
  apply_role_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/${var.project}-gha-apply-${var.environment}"
  argocd_role    = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/${var.project}-argocd"
  admin_view     = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSAdminViewPolicy"
  cluster_admin  = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"

  tags = {
    Project     = var.project
    Environment = var.environment
    ManagedBy   = "terraform"
    Stack       = "spoke"
    Role        = "spoke"
    Spoke       = var.spoke_name
  }
}

# ---------------- Hub lookups (naming contract, no shared state) ----------------
data "aws_eks_cluster" "hub" {
  provider = aws.hub
  name     = "${var.project}-hub"
}

data "aws_nat_gateways" "hub" {
  provider = aws.hub
  vpc_id   = data.aws_eks_cluster.hub.vpc_config[0].vpc_id
  filter {
    name   = "state"
    values = ["available"]
  }
}

data "aws_nat_gateway" "hub" {
  for_each = toset(data.aws_nat_gateways.hub.ids)
  provider = aws.hub
  id       = each.value
}

# ---------------- The spoke cluster ----------------
module "cluster" {
  source = "../modules/cluster"

  name               = local.name
  vpc_cidr           = var.vpc_cidr
  kubernetes_version = var.kubernetes_version
  node_group         = var.node_group

  # Public endpoint, but only the hub's egress IPs (Argo CD) and admin IPs may
  # connect. CI never talks to this API, so GitHub runner ranges are not needed.
  endpoint_public_access_cidrs = concat(
    [for ng in data.aws_nat_gateway.hub : "${ng.public_ip}/32"],
    var.admin_cidrs,
  )

  kms_key_administrators = [local.apply_role_arn]

  access_entries = merge(
    {
      deployer = { principal_arn = local.apply_role_arn, policy_arn = local.cluster_admin }
      ci-plan  = { principal_arn = var.plan_role_arn, policy_arn = local.admin_view }
      # Argo CD installs CRDs and cluster-scoped add-ons, so it gets cluster-admin.
      # Tighter option: a custom ClusterRole bound to the access entry's group.
      argocd-hub = { principal_arn = local.argocd_role, policy_arn = local.cluster_admin }
    },
    { for i, arn in var.cluster_admin_arns : "admin-${i}" => { principal_arn = arn, policy_arn = local.cluster_admin } }
  )
}
