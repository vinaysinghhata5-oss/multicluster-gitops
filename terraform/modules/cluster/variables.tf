variable "name" {
  description = "Cluster (and VPC) name."
  type        = string
}

variable "vpc_cidr" {
  description = "VPC CIDR. Non-overlapping per cluster so VPCs can be peered later."
  type        = string
}

variable "az_count" {
  description = "Number of AZs (2 minimum for EKS)."
  type        = number
  default     = 2

  validation {
    condition     = var.az_count >= 2 && var.az_count <= 3
    error_message = "az_count must be 2 or 3."
  }
}

variable "single_nat_gateway" {
  description = "One shared NAT gateway (cheap, single-AZ egress) vs one per AZ (HA)."
  type        = bool
  default     = true
}

variable "kubernetes_version" {
  description = "EKS Kubernetes version."
  type        = string
  default     = "1.35"
}

variable "endpoint_public_access_cidrs" {
  description = "CIDRs allowed to reach the public API endpoint (still IAM-authenticated)."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "node_group" {
  description = "The managed node group."
  type = object({
    instance_types  = list(string)
    min_size        = number
    max_size        = number
    desired_size    = number
    disk_size_gb    = optional(number, 30)
    max_unavailable = optional(number, 1)
  })
}

variable "access_entries" {
  description = "Extra EKS access entries: name => { principal_arn, policy_arn }."
  type = map(object({
    principal_arn = string
    policy_arn    = string
  }))
  default = {}
}

variable "kms_key_administrators" {
  description = "Principals that administer the secrets-encryption KMS key."
  type        = list(string)
}

variable "log_retention_days" {
  description = "Retention for control-plane logs and VPC flow logs."
  type        = number
  default     = 7
}
