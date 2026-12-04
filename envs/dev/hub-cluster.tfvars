# Hub: Mumbai. Runs Argo CD (the only one) plus a copy of the app.
vpc_cidr           = "10.10.0.0/16"
kubernetes_version = "1.35"

node_group = {
  instance_types = ["m7i-flex.large"] # 2 vCPU / 8 GiB
  min_size       = 2
  max_size       = 2 # 4 vCPU of the 5 vCPU ap-south-1 quota
  desired_size   = 2
}
