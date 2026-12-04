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

variable "gitops_repo_url" {
  description = "Repo Argo CD syncs from (public: no credentials needed)."
  type        = string
  default     = "https://github.com/vinaysinghhata5-oss/multicluster-gitops.git"
}

variable "gitops_revision" {
  description = "Branch/tag Argo CD tracks."
  type        = string
  default     = "main"
}

variable "argocd_chart_version" {
  description = "argo-cd chart (10.20.1 = Argo CD v3.6.3)."
  type        = string
  default     = "10.20.1"
}

variable "argocd_apps_chart_version" {
  description = "argocd-apps chart (bootstraps the root app-of-apps)."
  type        = string
  default     = "2.0.9"
}

variable "argocd_admin_enabled" {
  description = "Built-in admin login. Off: use `argocd admin dashboard` (kube RBAC) or SSO."
  type        = bool
  default     = false
}

variable "slack_bot_token" {
  description = "Slack bot token (chat:write) for Argo CD notifications. Empty = notifications off."
  type        = string
  default     = ""
  sensitive   = true
}

variable "slack_channel" {
  description = "Slack channel for Argo CD notifications (the bot must be a member)."
  type        = string
  default     = "infra"
}
