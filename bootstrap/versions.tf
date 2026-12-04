# Bootstrap is the only stack applied by a human (once, with admin credentials).
# It creates what every other stack depends on: remote state + CI identities.
# Its own state stays local on purpose (chicken-and-egg); it can be migrated into
# the bucket afterwards with `terraform init -migrate-state`.
terraform {
  required_version = ">= 1.10.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = var.project
      ManagedBy = "terraform"
      Stack     = "bootstrap"
    }
  }
}
