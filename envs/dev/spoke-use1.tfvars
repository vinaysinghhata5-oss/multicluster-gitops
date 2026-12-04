# Spoke: N. Virginia. No Argo CD here; the hub manages everything inside it.
spoke_name         = "spoke-use1"
region             = "us-east-1"
vpc_cidr           = "10.20.0.0/16"
kubernetes_version = "1.35"

node_group = {
  instance_types = ["m7i-flex.large"]
  min_size       = 2
  max_size       = 3 # 8 vCPU quota in us-east-1
  desired_size   = 2
}

# Monitoring stack runs only on spokes (label selector in gitops/root/appset-monitoring.yaml).
cluster_labels = {
  "monitoring" = "true"
}
