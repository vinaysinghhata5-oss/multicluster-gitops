output "state_bucket" {
  description = "S3 bucket holding all Terraform state. Put it in envs/*/backend.hcl."
  value       = aws_s3_bucket.state.bucket
}

output "state_kms_key_arn" {
  description = "KMS key encrypting state."
  value       = aws_kms_key.state.arn
}

output "plan_role_arn" {
  description = "GitHub variable AWS_PLAN_ROLE_ARN."
  value       = aws_iam_role.plan.arn
}

output "apply_role_arns" {
  description = "GitHub Environment variable AWS_APPLY_ROLE_ARN, per environment."
  value       = { for env, role in aws_iam_role.apply : env => role.arn }
}

output "argocd_role_arn" {
  description = "IAM role Argo CD uses to reach managed clusters (Pod Identity on the hub, access entry on spokes)."
  value       = aws_iam_role.argocd.arn
}
