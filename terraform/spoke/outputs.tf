output "cluster_name" {
  description = "Spoke cluster name."
  value       = module.cluster.cluster_name
}

output "cluster_endpoint" {
  description = "Spoke API endpoint (reachable only from the hub NAT IPs and admin_cidrs)."
  value       = module.cluster.cluster_endpoint
}

output "api_allowed_cidrs" {
  description = "Who can reach the spoke API."
  value       = concat([for ng in data.aws_nat_gateway.hub : "${ng.public_ip}/32"], var.admin_cidrs)
  sensitive   = true # includes the owner's IP
}

output "configure_kubectl" {
  description = "Point kubectl at this spoke (works only from an admin_cidrs IP)."
  value       = "aws eks update-kubeconfig --region ${var.region} --name ${module.cluster.cluster_name} --alias ${var.spoke_name}"
}
