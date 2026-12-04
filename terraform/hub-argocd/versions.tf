# Separate from hub-cluster on purpose: helm/kubernetes providers need a running
# cluster to configure, and mixing them into the stack that creates it breaks
# first creates and cluster replacements ("unknown provider configuration").
terraform {
  required_version = ">= 1.10.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 3.0"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.38"
    }
  }

  backend "s3" {}
}
