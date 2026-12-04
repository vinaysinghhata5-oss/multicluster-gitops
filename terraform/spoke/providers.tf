# The spoke stack talks to TWO clusters' worth of APIs:
#   aws          (spoke region)  -> creates the spoke VPC + EKS (AWS APIs only)
#   aws.hub      (hub region)    -> looks up the hub cluster and its NAT IPs
#   kubernetes   (HUB API)       -> writes this spoke's Argo CD registration Secret
# Nothing here ever calls the spoke's Kubernetes API: Argo CD installs everything
# inside the spoke, so CI never needs network access to it.
provider "aws" {
  region = var.region

  default_tags {
    tags = local.tags
  }
}

provider "aws" {
  alias  = "hub"
  region = var.hub_region

  default_tags {
    tags = local.tags
  }
}

provider "kubernetes" {
  host                   = data.aws_eks_cluster.hub.endpoint
  cluster_ca_certificate = base64decode(data.aws_eks_cluster.hub.certificate_authority[0].data)

  exec {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "aws"
    args        = ["eks", "get-token", "--cluster-name", data.aws_eks_cluster.hub.name, "--region", var.hub_region]
  }
}
