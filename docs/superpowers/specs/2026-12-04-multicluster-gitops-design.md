# Multi-cluster GitOps (hub–spoke Argo CD) — Design

Date: 2026-12-04 · Status: approved by owner in chat

## Intent

Interview-grade mastery of multi-cluster GitOps. One Argo CD (the **hub**, EKS in
Mumbai `ap-south-1`) manages several EKS clusters, starting with itself and a
**spoke** in N. Virginia `us-east-1`. Everything is code in this new public repo
(`vinaysinghhata5-oss/multicluster-gitops`). The owner must be able to explain every
design choice and its production trade-off.

## Goals

- One Argo CD, many clusters; adding a cluster = register it + label it, no new app YAML.
- ApplicationSets with the **cluster generator** drive add-ons and workloads by labels.
- No static credentials anywhere: GitHub OIDC for CI, EKS Pod Identity + access
  entries for Argo CD → spoke.
- The spoke is "pure GitOps": its Terraform uses only AWS APIs; everything inside the
  spoke is installed by Argo CD.
- Production practices that fit the budget: AppProject fencing, Argo CD RBAC with the
  admin user disabled, sync windows, sync waves, PDBs + topology spread, self-heal and
  Slack notifications (sync failed / degraded / drift).
- Learning output: an interview-prep doc on multi-cluster GitOps.

## Non-goals

Karpenter, the cloudops agent, Prometheus→Slack alert routing, multiple AWS accounts,
domain/TLS/SSO, Velero, Argo CD HA. These are listed in the README as "production
would add" with reasons.

## Anti-goals

- Long-lived kubeconfig tokens or bearer tokens for remote clusters.
- Infra that can't be destroyed cleanly (orphaned ALBs/ENIs) or a surprise bill.
- Exceeding the Mumbai on-demand quota (5 vCPU): the hub stays at 2× 2-vCPU nodes.

## Constraints (verified)

- AWS account free plan. On-demand standard vCPU quota: ap-south-1 = 5, us-east-1 = 8.
- `m7i-flex.large` / `c7i-flex.large` available in both regions.
- Account already has the GitHub OIDC provider (create = false).
- Local admin credentials (IAM user) exist only for the one-time bootstrap.
- `gh repo create` must be run by the owner (blocked for the agent earlier).
- Cost while up ≈ $0.80–0.90/h → create, practise, destroy.

## Approaches considered

- **A. Hub manages itself + spoke; app runs on both (chosen).** Shows cluster generator,
  labels, per-cluster values; adding clusters scales without YAML.
- B. Hub is management-only; app on spoke only. Cleaner isolation, but with one target
  the ApplicationSet teaches nothing beyond a single remote cluster.
- C. Argo CD per cluster. Rejected: contradicts "one Argo CD".

Spoke connectivity: IAM (Pod Identity + access entry) over the spoke's public
endpoint, restricted by CIDR to the hub NAT IP + admin IPs. Chosen over cross-region
VPC peering/TGW + private endpoint (more networking cost, little GitOps learning);
documented as the production upgrade.

## Architecture

```
GitHub repo (main) ──webhook-less polling──► Argo CD (hub, ap-south-1)
                                             │  in-cluster (SA token)
                                             ├─► hub   : addons, ecommerce
                                             │  IAM via Pod Identity → STS token
                                             └─► spoke : addons, ecommerce, monitoring
                                                (public endpoint, CIDR = hub NAT EIP)
```

### Repo layout

```
bootstrap/            state bucket (us-east-1) + KMS, GitHub OIDC plan/apply roles,
                      global IAM role `mcgitops-argocd` (trust: pods.eks.amazonaws.com)
terraform/hub/        VPC 10.10.0.0/16 + EKS `mcgitops-hub` + Argo CD (helm) +
                      in-cluster registration secret + root app-of-apps
terraform/spoke/      VPC 10.20.0.0/16 + EKS `mcgitops-spoke-use1` (AWS APIs only) +
                      access entry for `mcgitops-argocd` + Pod Identity roles for LBC/EBS CSI
                      + self-registration: Argo CD cluster Secret written into the HUB
envs/dev/             tfvars + backend config per stack
gitops/
  root/               AppProject(s), ApplicationSets (app-of-apps target)
  addons/             values per add-on
  apps/ecommerce/     base + overlays per region (copied from ecommerce-gitops)
.github/workflows/    ci (fmt/validate/tflint/checkov/actionlint/kubeconform + plans),
                      deploy (bootstrap-less: hub → spoke), destroy (ordered)
docs/                 design, plan, interview guide
```

### Key decisions

1. **Bootstrap owns the Argo CD IAM role** (global IAM). Breaks the hub↔spoke cycle:
   both stacks reference it by name.
2. **Order: bootstrap → hub → spoke.** The spoke reads the hub's NAT EIP and endpoint
   from remote state, restricts its public endpoint to that IP (+ admin CIDRs + none
   for CI), and writes its own Argo CD cluster Secret into the hub via the kubernetes
   provider (cluster self-registration).
3. **Cluster Secret** (`argocd.argoproj.io/secret-type: cluster`):
   `config = {awsAuthConfig: {clusterName}, tlsClientConfig: {caData}}`, labels
   `env=dev, region=<r>, role=hub|spoke, workload/ecommerce=true`, annotations
   `vpc_id`, `lbc_role` etc. used as per-cluster Helm values. The hub registers
   `in-cluster` the same way so the generator selects both.
4. **Argo CD auth to spoke:** Pod Identity associations on the hub for
   `argocd-application-controller`, `argocd-server`, `argocd-applicationset-controller`
   → role `mcgitops-argocd` (no permissions needed; STS presigned token). Spoke access
   entry maps the role to `AmazonEKSClusterAdminPolicy` (Argo CD manages CRDs and
   cluster-scoped add-ons; documented trade-off vs. namespace-scoped policies).
5. **Add-ons via ApplicationSet `addons`** (all clusters, sync-wave ordered):
   prometheus-operator CRDs (wave 0, so ServiceMonitors apply on every cluster),
   gp3 StorageClass + metrics-server (wave 1), AWS Load Balancer Controller (wave 2).
   EBS CSI stays an EKS managed add-on (Terraform, AWS API).
6. **Workloads via ApplicationSet `ecommerce`** (label `workload/ecommerce=true`),
   path `gitops/apps/ecommerce/overlays/{{region}}`; images from the existing public
   Docker Hub repos, pinned tags.
7. **ApplicationSet `monitoring`** (label `role=spoke`): kube-prometheus-stack, slimmed.
8. **AppProjects:** `platform` (add-ons; cluster-scoped kinds allow-listed) and
   `workloads` (namespaced only, destination namespaces `ecommerce-*`), sync window:
   deny automated syncs to spoke apps during a weekly freeze, manual sync allowed.
9. **Argo CD config:** non-HA but pinned (chart 10.20.1 / v3.6.3), `admin.enabled=false`
   after bootstrap (UI via `argocd admin dashboard`, authenticated by kube RBAC),
   `policy.default=role:readonly`, exec disabled, notifications to Slack `#infra`
   when the bot-token secret is set (sync failed, health degraded, out-of-sync).
10. **EKS:** 1.35 with `upgrade_policy = STANDARD` (avoid extended-support price),
    API auth mode, secrets KMS encryption, IMDSv2 hop 1, encrypted gp3, control-plane
    logs, single NAT (documented), VPC flow logs on with 7-day retention.
12. **Endpoints:** hub public (0.0.0.0/0, IAM-authenticated — GitHub-hosted runners
    install Argo CD and the spoke stack writes its registration Secret there); spoke
    public but CIDR-restricted to the hub NAT EIP + `admin_cidrs` (CI never calls the
    spoke's Kubernetes API). Argo CD polls Git (public repo, no credentials, no webhook).
13. **Builder calls:** per-cluster Pod Identity roles for LBC live in each cluster's
    stack; Slack token for notifications is an optional TF_VAR (feature off when empty);
    the owner's IP goes in a GitHub secret, never committed.
11. **Destroy order (workflow):** via hub kubectl: delete ecommerce Applications
    (cascade, waits for ALB removal) → delete remaining Applications → terraform destroy
    spoke (removes its registration + access entry) → terraform destroy hub. A sweep
    step reports any leftover `elbv2`/ENI tagged resources.

## Left to the builder

Exact Helm values sizing, kubeconform schemas, workflow job names, README wording,
Slack notification templates.
