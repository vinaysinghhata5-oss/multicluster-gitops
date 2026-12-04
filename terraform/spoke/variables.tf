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

variable "spoke_name" {
  description = "Short spoke name; the cluster is <project>-<spoke_name>. One tfvars file per spoke."
  type        = string

  validation {
    condition     = can(regex("^spoke-[a-z0-9-]{2,20}$", var.spoke_name))
    error_message = "spoke_name must look like spoke-<id>, e.g. spoke-use1."
  }
}

variable "region" {
  description = "Spoke region."
  type        = string
}

variable "hub_region" {
  description = "Region of the hub cluster running Argo CD."
  type        = string
  default     = "ap-south-1"
}

variable "vpc_cidr" {
  description = "Spoke VPC CIDR (must not overlap the hub or other spokes)."
  type        = string
}

variable "kubernetes_version" {
  description = "EKS version."
  type        = string
  default     = "1.35"
}

variable "node_group" {
  description = "Spoke node group."
  type = object({
    instance_types = list(string)
    min_size       = number
    max_size       = number
    desired_size   = number
  })
}

variable "admin_cidrs" {
  description = "Extra CIDRs (your IP) allowed on the spoke's public API endpoint. From a GitHub secret, never committed."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for c in var.admin_cidrs : can(cidrhost(c, 0))])
    error_message = "admin_cidrs must be valid CIDRs, e.g. 203.0.113.7/32."
  }
}

variable "plan_role_arn" {
  description = "CI plan role (read-only AdminView access)."
  type        = string
}

variable "cluster_admin_arns" {
  description = "Extra cluster-admin principals."
  type        = list(string)
  default     = []
}

variable "cluster_labels" {
  description = "Extra Argo CD cluster labels; ApplicationSets select clusters by these."
  type        = map(string)
  default     = {}
}
