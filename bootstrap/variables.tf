variable "project" {
  description = "Short project name, used as a prefix for every resource."
  type        = string
  default     = "mcgitops"
}

variable "region" {
  description = "AWS region for the state bucket and all environments."
  type        = string
  default     = "us-east-1"
}

variable "github_org" {
  description = "GitHub owner (user or org) of the repository."
  type        = string
}

variable "github_repo" {
  description = "GitHub repository name."
  type        = string
}

variable "github_owner_id" {
  description = "Numeric GitHub owner ID. Set together with github_repo_id when the repo uses immutable OIDC subjects (check: gh api repos/OWNER/REPO/actions/oidc/customization/sub)."
  type        = string
  default     = null
}

variable "github_repo_id" {
  description = "Numeric GitHub repository ID (see github_owner_id)."
  type        = string
  default     = null
}

variable "create_github_oidc_provider" {
  description = "Create the GitHub OIDC provider. Set false when the account already has one (only one per URL is allowed)."
  type        = bool
  default     = true
}

variable "environments" {
  description = "Environments that get their own apply role. Each maps to a GitHub Environment of the same name."
  type        = list(string)
  default     = ["dev"]
}
