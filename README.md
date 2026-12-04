# multicluster-gitops

**One Argo CD, many EKS clusters.** A hub cluster in Mumbai (`ap-south-1`) runs the
only Argo CD; it manages itself and a spoke in N. Virginia (`us-east-1`) through
label-driven ApplicationSets. Adding a cluster = one tfvars file. No new YAML.

```
                 GitHub: vinaysinghhata5-oss/multicluster-gitops (gitops/)
                                   │ poll (3 min)
                                   ▼
  ┌──────────── hub: mcgitops-hub (ap-south-1) ────────────┐
  │ Argo CD  ── in-cluster (SA token) ──► addons, ecommerce │
  │   │ Pod Identity: role mcgitops-argocd                  │
  └───┼─────────────────────────────────────────────────────┘
      │ EKS token (presigned STS), from the hub NAT IP only
      ▼
  ┌──────────── spoke: mcgitops-spoke-use1 (us-east-1) ─────┐
  │ access entry: mcgitops-argocd → cluster admin           │
  │ addons, monitoring, ecommerce   (no Argo CD here)       │
  └──────────────────────────────────────────────────────────┘
```

## How a cluster joins

1. `terraform/spoke` creates the VPC + EKS with **AWS APIs only** (CI never needs
   network access to the spoke) and an **access entry** for `mcgitops-argocd`.
2. The spoke's API endpoint allows only the **hub's NAT IP** (+ `ADMIN_CIDRS`).
3. The same stack writes an Argo CD **cluster Secret** into the hub
   (`awsAuthConfig`, CA, labels `env/region/role/workload/ecommerce/monitoring`,
   annotations `cluster_name/aws_region/vpc_id`).
4. The ApplicationSet **cluster generator** sees the new Secret and creates:
   `<cluster>-addons` (app-of-apps: CRDs → storage + metrics-server → AWS LBC →
   monitoring, by sync wave) and `<cluster>-ecommerce` (overlay for its region).

## Layout

| Path | What |
|---|---|
| `bootstrap/` | state bucket + KMS, GitHub OIDC plan/apply roles, `mcgitops-argocd` role (applied once, locally) |
| `terraform/modules/cluster` | VPC + EKS used by hub and spokes (AWS APIs only) |
| `terraform/hub-cluster` | the hub cluster (`envs/dev/hub-cluster.tfvars`) |
| `terraform/hub-argocd` | Argo CD, Pod Identity, `in-cluster` registration, root app |
| `terraform/spoke` | one spoke per tfvars (`envs/dev/spoke-use1.tfvars`) + self-registration |
| `gitops/root` | AppProjects, ApplicationSets (root app-of-apps target) |
| `gitops/addons` | per-cluster add-ons chart (child Applications with sync waves) |
| `gitops/apps/ecommerce` | the app: base + one overlay per region |
| `tests/` | pytest checks on generators, projects, waves, overlays |

## Pipelines

- **ci** (PR): fmt, validate, tflint, checkov, actionlint, pytest, kubeconform, plans for all stacks.
- **deploy** (merge to `main`, infra paths): hub-cluster → hub-argocd → spokes. `gitops/` changes need no pipeline: Argo CD syncs them.
- **destroy** (manual, type `destroy-dev`): delete workloads through Argo CD (ALBs and EBS volumes go away on every cluster) → freeze Argo CD → destroy spokes → hub-argocd → hub-cluster → leftover report.

## Operate

```bash
aws eks update-kubeconfig --region ap-south-1 --name mcgitops-hub --alias hub
argocd admin dashboard -n argocd          # UI; admin login is disabled, kube RBAC authenticates you
kubectl -n argocd get secret -l argocd.argoproj.io/secret-type=cluster   # registered clusters
kubectl -n argocd get applications                                       # every app on every cluster
```

## Production-grade here vs. what production would add

| Here | Production |
|---|---|
| Argo CD non-HA, 1 replica each (hub quota: 5 vCPU) | HA manifests, redis-ha, controller sharding past ~50 clusters |
| 1 NAT gateway per VPC | 1 NAT per AZ |
| Hub is a SPOF for *deploys* (running workloads are unaffected) | Rebuild from Terraform + Git (~20 min) or a warm standby hub |
| Spoke public endpoint, CIDR-locked to the hub NAT IP | Private endpoints over Transit Gateway / peering, self-hosted runners |
| One account | Account per environment (Organizations), cross-account IAM |
| No domain, HTTP ALBs, no SSO | Route 53 + ExternalDNS + ACM, Argo CD SSO (Okta/Entra) |
| Git is the only backup | Velero for PVs |
| Argo CD has cluster-admin on spokes | Custom ClusterRole via access-entry Kubernetes groups |

Cost while both clusters run: about **$0.85/h**. Destroy when done.
