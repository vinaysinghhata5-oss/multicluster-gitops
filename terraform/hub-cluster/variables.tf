variable "project" {
  description = "Project prefix."
  type        = string
  default     = "mcgitops"
}

variable "environment" {
  description = "Environment name."
  type        = string
  default     = "dev"
}

variable "region" {
  description = "Hub region."
  type        = string
  default     = "ap-south-1"
}

variable "vpc_cidr" {
  description = "Hub VPC CIDR."
  type        = string
}

variable "kubernetes_version" {
  description = "EKS version."
  type        = string
  default     = "1.35"
}

variable "node_group" {
  description = "Hub node group. Mumbai on-demand quota is 5 vCPU: keep max_size x vCPU <= 4."
  type = object({
    instance_types = list(string)
    min_size       = number
    max_size       = number
    desired_size   = number
  })

  validation {
    condition     = var.node_group.max_size <= 2
    error_message = "Hub max_size must be <= 2 (5 vCPU on-demand quota in ap-south-1)."
  }
}

variable "plan_role_arn" {
  description = "CI plan role (read-only AdminView access)."
  type        = string
}

variable "cluster_admin_arns" {
  description = "Extra cluster-admin principals (e.g. your IAM user)."
  type        = list(string)
  default     = []
}
