output "cluster_name" {
  description = "EKS cluster name."
  value       = module.eks.cluster_name
}

output "cluster_endpoint" {
  description = "Kubernetes API endpoint."
  value       = module.eks.cluster_endpoint
}

output "cluster_certificate_authority_data" {
  description = "Base64 cluster CA."
  value       = module.eks.cluster_certificate_authority_data
}

output "region" {
  description = "Region the cluster runs in."
  value       = data.aws_region.current.region
}

output "vpc_id" {
  description = "VPC ID (the load balancer controller needs it)."
  value       = module.vpc.vpc_id
}

output "nat_public_ips" {
  description = "Egress IPs of the cluster (allow-list these on remote API endpoints)."
  value       = module.vpc.nat_public_ips
}
