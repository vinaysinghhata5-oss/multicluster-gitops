output "cluster_name" {
  description = "Hub cluster name."
  value       = module.cluster.cluster_name
}

output "cluster_endpoint" {
  description = "Hub API endpoint."
  value       = module.cluster.cluster_endpoint
}

output "cluster_certificate_authority_data" {
  description = "Hub cluster CA."
  value       = module.cluster.cluster_certificate_authority_data
}

output "region" {
  description = "Hub region."
  value       = module.cluster.region
}

output "vpc_id" {
  description = "Hub VPC ID."
  value       = module.cluster.vpc_id
}

output "nat_public_ips" {
  description = "Hub egress IPs: spokes allow only these (plus admin IPs) on their API endpoint."
  value       = module.cluster.nat_public_ips
}

output "configure_kubectl" {
  description = "Point kubectl at the hub."
  value       = "aws eks update-kubeconfig --region ${module.cluster.region} --name ${module.cluster.cluster_name} --alias hub"
}
