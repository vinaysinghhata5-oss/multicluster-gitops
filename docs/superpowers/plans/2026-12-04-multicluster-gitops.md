# Multi-cluster GitOps (hub–spoke Argo CD) Implementation Plan

> **Changes made during build (2026-12-04):**
> - Hub split into `hub-cluster` + `hub-argocd` (helm/kubernetes providers can't target a cluster created in the same stack); shared VPC+EKS code in `terraform/modules/cluster`; the spoke stack is reusable, one tfvars per spoke (`spoke-use1`).
> - Add-ons: one ApplicationSet `cluster-addons` renders a per-cluster app-of-apps chart (`gitops/addons`) whose child Applications use sync waves (waves don't order apps an ApplicationSet creates directly). Monitoring is a wave in that chart, gated by the cluster label `monitoring=true` (spoke only), instead of a third ApplicationSet.
> - Freeze window: nightly 02:00–04:00 IST on spokes (manual sync allowed) instead of a weekend freeze, so weekend practice isn't blocked.
> - Tests are pytest (`tests/test_gitops.py`) rather than a shell script.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** One Argo CD on an EKS hub in ap-south-1 that manages itself and an EKS spoke in us-east-1 through label-driven ApplicationSets, all from the public repo `vinaysinghhata5-oss/multicluster-gitops`.

**Architecture:** Three Terraform stacks (bootstrap → hub → spoke). The spoke stack uses only AWS APIs on the spoke and self-registers into the hub's Argo CD with an `awsAuthConfig` cluster Secret; Argo CD authenticates with EKS Pod Identity. Everything inside the clusters after Argo CD is installed comes from `gitops/`.

**Tech Stack:** Terraform 1.17 (aws ~> 6.0, kubernetes, helm), terraform-aws-modules vpc 6.9.0 / eks 21.30.2 / eks-pod-identity 2.11.0, Argo CD chart 10.20.1 (v3.6.3), argocd-apps 2.0.9, AWS LBC chart 3.7.0, metrics-server 3.14.0, kube-prometheus-stack 94.2.2, GitHub Actions.

**Spec:** `docs/superpowers/specs/2026-12-04-multicluster-gitops-design.md`

## Global Constraints

- Project prefix `mcgitops`; clusters `mcgitops-hub` (ap-south-1), `mcgitops-spoke-use1` (us-east-1).
- VPC CIDRs: hub `10.10.0.0/16`, spoke `10.20.0.0/16`; 2 AZs; single NAT each.
- Nodes: 2× `m7i-flex.large` per cluster, hub node group `max_size = 2` (Mumbai quota 5 vCPU).
- EKS `1.35`, `upgrade_policy = { support_type = "STANDARD" }`, auth mode `API`, IMDSv2 hop limit 1, encrypted gp3, secrets KMS.
- State: bucket `mcgitops-tfstate-<account>-us-east-1` (KMS, versioned), keys `hub/dev.tfstate`, `spoke/dev.tfstate`, `use_lockfile = true`.
- IAM role `mcgitops-argocd` (bootstrap, trust `pods.eks.amazonaws.com`, actions `sts:AssumeRole`,`sts:TagSession`).
- Cluster Secret labels: `env=dev`, `region=<region>`, `role=hub|spoke`, `workload/ecommerce="true"`; annotations `vpc_id`, `cluster_name`, `aws_region`.
- Argo CD: `admin.enabled=false` after bootstrap, `policy.default=role:readonly`, `exec.enabled=false`; one replica per component.
- No secrets or the owner's IP committed; `admin_cidrs` and `slack_bot_token` come from GitHub secrets as `TF_VAR_*`.
- Spoke API public endpoint CIDRs = `[<hub NAT EIP>/32] + admin_cidrs`.

## Review Focus

1. **Destroy with live apps** → orphaned ALBs/ENIs block VPC deletion. Destroy workflow deletes ecommerce Applications first and waits; Task 7 asserts zero `elbv2` load balancers tagged `elbv2.k8s.aws/cluster` in both regions afterwards.
2. **Hub can't reach spoke** (wrong CIDR, Pod Identity not picked up by `argocd-k8s-auth`) shows as cluster `Unknown`, not an error. Task 6 asserts the spoke Secret's connection state is `Successful` and a spoke Application is `Synced/Healthy`.
3. **CRD ordering**: ecommerce `ServiceMonitor`/`PrometheusRule` on the hub (no monitoring stack) fail without CRDs. The addons ApplicationSet installs prometheus-operator CRDs at sync-wave 0; Task 6 asserts ecommerce is Healthy on the hub.
4. **Sync window locks you out**: freeze must keep `manualSync: true`. Task 4 test asserts the window has `manualSync: true` and only targets `role=spoke` apps.
5. **Quota overrun on hub** by scaling or rollout surge: Task 2 asserts the plan's hub node group `max_size == 2` and `max_unavailable` rollout (no surge node).

---

### Task 1: Repo scaffold + bootstrap stack

**Files:**
- Create: `.gitignore`, `.tflint.hcl`, `.pre-commit-config.yaml` (copy from `../eks-production-platform`), `README.md` (stub)
- Create: `bootstrap/{versions,variables,main,outputs}.tf`, `bootstrap/terraform.tfvars.example`
- Create: `envs/dev/{hub,spoke}.backend.hcl`

**Interfaces:**
- Produces outputs: `state_bucket`, `state_kms_key_arn`, `plan_role_arn`, `apply_role_arn` (env `dev`), `argocd_role_arn`, `argocd_role_name`.

- [ ] **Step 1:** Port `eks-production-platform/bootstrap/main.tf` with `project="mcgitops"`, `environments=["dev"]`, `create_github_oidc_provider=false`, immutable OIDC subject using the new repo's IDs (`gh api repos/vinaysinghhata5-oss/multicluster-gitops --jq .id`).
- [ ] **Step 2:** Add `aws_iam_role.argocd` named `mcgitops-argocd` with the Pod Identity trust from Global Constraints and no permission policies.
- [ ] **Step 3:** Verify: `terraform -chdir=bootstrap init -backend=false && terraform -chdir=bootstrap validate` → `Success!`; `checkov -d bootstrap --quiet` → 0 failed.
- [ ] **Step 4 (owner, once):** owner runs `gh repo create vinaysinghhata5-oss/multicluster-gitops --public`; agent then `terraform -chdir=bootstrap apply` with local admin creds. Expected outputs printed; `gh variable set AWS_ACCOUNT_ID`.
- [ ] **Step 5:** Commit `feat: bootstrap state, CI roles and Argo CD identity`.

### Task 2: Hub stack (VPC, EKS, Argo CD)

**Files:**
- Create: `terraform/hub/{versions,providers,variables,main,vpc,eks,argocd,outputs}.tf`, `envs/dev/hub.tfvars`

**Interfaces:**
- Consumes: bootstrap `argocd_role_arn`, apply/plan role names (by convention `mcgitops-gha-apply-dev`, `mcgitops-gha-plan`).
- Produces outputs: `cluster_name`, `cluster_endpoint`, `cluster_ca`, `region`, `nat_public_ips` (list), `vpc_id`, `argocd_namespace = "argocd"`.

- [ ] **Step 1:** `vpc.tf`/`eks.tf` ported from `eks-production-platform/terraform/cluster` with Global Constraints values, flow-log retention 7, `upgrade_policy` STANDARD, node group `max_size=2, desired=2, min=2`, `update_config.max_unavailable=1`. Access entries: apply role = cluster admin, plan role = AdminView.
- [ ] **Step 2:** `argocd.tf`: namespace; Pod Identity associations (`argocd-application-controller`, `argocd-server`, `argocd-applicationset-controller` → `mcgitops-argocd`); LBC Pod Identity role (`attach_aws_lb_controller_policy = true`, SA `kube-system/aws-load-balancer-controller`); `helm_release.argocd` with values from Global Constraints + `notifications` Slack service enabled only when `var.slack_bot_token != ""` (secret `argocd-notifications-secret` key `slack-token`, triggers `on-sync-failed`, `on-health-degraded`, `on-out-of-sync`, channel `infra`); in-cluster cluster Secret `in-cluster` (server `https://kubernetes.default.svc`) with hub labels/annotations; `helm_release.argocd_apps` root app → path `gitops/root`, repo `https://github.com/vinaysinghhata5-oss/multicluster-gitops.git`, automated selfHeal, prune false.
- [ ] **Step 3:** Verify: `terraform -chdir=terraform/hub init -backend=false && validate` → Success; `tflint --chdir terraform/hub` → no issues; `checkov -d terraform/hub --quiet` → 0 failed (skips documented inline).
- [ ] **Step 4 (Review Focus 5):** after CI plan exists, `terraform show -json plan | jq '..|.max_size?|numbers'` → only `2`.
- [ ] **Step 5:** Commit `feat(hub): VPC, EKS and Argo CD in ap-south-1`.

### Task 3: Spoke stack (AWS-only + self-registration)

**Files:**
- Create: `terraform/spoke/{versions,providers,variables,main,vpc,eks,register,outputs}.tf`, `envs/dev/spoke.tfvars`

**Interfaces:**
- Consumes: hub remote state outputs from Task 2 (`terraform_remote_state` on `hub/dev.tfstate`).
- Produces: Secret `argocd/cluster-mcgitops-spoke-use1` on the hub with type label `cluster`, Global Constraints labels/annotations (`role=spoke`, `region=us-east-1`).

- [ ] **Step 1:** VPC/EKS like hub (CIDR `10.20.0.0/16`), `endpoint_public_access_cidrs = concat([for ip in hub.nat_public_ips : "${ip}/32"], var.admin_cidrs)`; validation: `admin_cidrs` each `can(cidrhost(x,0))`.
- [ ] **Step 2:** Access entries: apply role admin, plan role view, `mcgitops-argocd` → `AmazonEKSClusterAdminPolicy`. EKS add-on `aws-ebs-csi-driver` with Pod Identity; LBC Pod Identity role for this cluster.
- [ ] **Step 3:** `providers.tf`: aws (us-east-1) + aws alias `hub` (ap-south-1); kubernetes provider pointed at the HUB (`exec aws eks get-token --cluster-name mcgitops-hub --region ap-south-1`). No provider targets the spoke API.
- [ ] **Step 4:** `register.tf`: `kubernetes_secret_v1` with `config = jsonencode({awsAuthConfig={clusterName=module.eks.cluster_name}, tlsClientConfig={caData=module.eks.cluster_certificate_authority_data}})`, `name`, `server = module.eks.cluster_endpoint`.
- [ ] **Step 5:** Verify validate/tflint/checkov as in Task 2; `grep -n 'provider "kubernetes"' -A6 terraform/spoke/providers.tf` shows only the hub cluster name.
- [ ] **Step 6:** Commit `feat(spoke): us-east-1 cluster that self-registers into the hub`.

### Task 4: GitOps tree (projects, ApplicationSets, add-ons, app)

**Files:**
- Create: `gitops/root/{projects.yaml,appset-addons.yaml,appset-ecommerce.yaml,appset-monitoring.yaml}`
- Create: `gitops/addons/storageclass/gp3.yaml`, `gitops/addons/values/{lbc,metrics-server,kube-prometheus-stack}.yaml`
- Create: `gitops/apps/ecommerce/base/*` (copied from `../ecommerce-gitops/apps/ecommerce/base`), `gitops/apps/ecommerce/overlays/{ap-south-1,us-east-1}/{kustomization,namespace}.yaml`
- Create: `tests/gitops_test.sh`

**Interfaces:**
- Consumes: cluster Secret labels/annotations (Global Constraints).
- Produces: AppProjects `platform`, `workloads`; ApplicationSets `addons` (one app per cluster × add-on, names `{{name}}-<addon>`), `ecommerce` (names `{{name}}-ecommerce`, namespace `ecommerce-dev`), `monitoring` (`role=spoke`).

- [ ] **Step 1: Write the failing test** `tests/gitops_test.sh`: `kustomize build` each overlay; `kubeconform -strict -ignore-missing-schemas -summary` over `gitops/`; `yq` asserts: every ApplicationSet uses `goTemplate: true` and a `clusters` generator; `workloads` project has no `clusterResourceWhitelist`; `syncWindows[0].manualSync == true` and `applications` matches spoke apps only (Review Focus 4); addons CRD app carries `argocd.argoproj.io/sync-wave: "0"`, LBC `"2"`; overlay images pinned `sha-d6762bd`.
- [ ] **Step 2:** Run `bash tests/gitops_test.sh` → FAIL (files missing).
- [ ] **Step 3:** Write the manifests. Addons via Helm multi-source: `prometheus-operator-crds` (wave 0, `ServerSideApply=true`), gp3 StorageClass + metrics-server (wave 1), LBC with `clusterName`/`region`/`vpcId` from annotations (wave 2). Ecommerce path `gitops/apps/ecommerce/overlays/{{index .metadata.labels "region"}}`, `CreateNamespace=true`, finalizer `resources-finalizer.argocd.argoproj.io`. Weekly freeze window: `kind: deny, schedule: "0 18 * * 5", duration: 62h`.
- [ ] **Step 4:** Run `bash tests/gitops_test.sh` → `PASS`.
- [ ] **Step 5:** Commit `feat(gitops): label-driven ApplicationSets for add-ons, ecommerce, monitoring`.

### Task 5: CI/CD workflows

**Files:**
- Create: `.github/workflows/{_terraform.yml,ci.yml,deploy.yml,destroy.yml}`

**Interfaces:**
- Consumes: repo variable `AWS_ACCOUNT_ID`; secrets `ADMIN_CIDRS` (JSON list), `SLACK_BOT_TOKEN` (optional); environment `dev`.
- Produces: `deploy` (workflow_dispatch: plan+apply hub → spoke, saved plans), `destroy` (workflow_dispatch with `confirm == "destroy-dev"`), `ci` (PR: fmt, validate, tflint, checkov, actionlint, `tests/gitops_test.sh`, read-only plans).

- [ ] **Step 1:** Port `_terraform.yml` from `eks-production-platform` with input `stack` (`hub|spoke`) and backend file `envs/dev/<stack>.backend.hcl`.
- [ ] **Step 2:** `destroy.yml` order: (1) `kubectl -n argocd delete applicationset ecommerce` then wait until no Application labelled for ecommerce exists and `aws elbv2 describe-load-balancers` in both regions shows none tagged `elbv2.k8s.aws/cluster` (timeout 10m); (2) delete `monitoring`, `addons` appsets and `root` app, wait; (3) destroy spoke; (4) destroy hub; (5) sweep report.
- [ ] **Step 3:** Verify `actionlint` → no output; push branch, open PR, `ci` green.
- [ ] **Step 4:** Commit `ci: plan/apply/destroy for hub and spoke`.

### Task 6: Deploy and prove multi-cluster GitOps end to end

- [ ] **Step 1:** Merge PR (owner), run `deploy` workflow → success.
- [ ] **Step 2 (Review Focus 2):** `kubectl -n argocd get secret -l argocd.argoproj.io/secret-type=cluster` → 2; `argocd admin cluster stats` / Application `status` shows spoke connection `Successful`.
- [ ] **Step 3 (Review Focus 3):** all Applications `Synced/Healthy` (`kubectl -n argocd get applications`), including `in-cluster-ecommerce` and `mcgitops-spoke-use1-ecommerce`.
- [ ] **Step 4:** `curl` each region's ALB `/api/health` → 200.
- [ ] **Step 5:** Drift test: `kubectl scale deploy/api --replicas=5` on the spoke → reverted to 2 within 3 min (self-heal); Slack `#infra` out-of-sync message if token set.
- [ ] **Step 6:** Commit any fixes; update README with run-book and "production would add".

### Task 7: Interview doc + destroy

- [ ] **Step 1:** Create Claude Doc "Interview Prep · Multi-cluster GitOps & Argo CD" (basic → advanced Q&A, scenarios, quick-fire) from what was built.
- [ ] **Step 2:** Run `destroy` workflow (confirm `destroy-dev`) → success.
- [ ] **Step 3 (Review Focus 1):** AWS check both regions: no EKS clusters, no `mcgitops` VPCs, zero load balancers, zero NAT gateways/EIPs.
