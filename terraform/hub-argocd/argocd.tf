# ================================ Argo CD ================================
# Installed by Terraform once (pinned chart). Everything after this, on every
# cluster, comes from gitops/ through the root app-of-apps.

locals {
  # Extra values file, appended only when a Slack token is configured.
  notifications_values = yamlencode({ notifications = {
    secret = {
      create = true
      items  = { "slack-token" = var.slack_bot_token }
    }
    notifiers = {
      "service.slack" = yamlencode({ token = "$slack-token" })
    }
    subscriptions = [{
      recipients = ["slack:${var.slack_channel}"]
      triggers   = ["on-sync-failed", "on-health-degraded", "on-out-of-sync"]
    }]
    templates = {
      "template.app-sync-failed" = yamlencode({ message = ":x: *{{.app.metadata.name}}* sync failed on `{{.app.spec.destination.name}}`: {{.app.status.operationState.message}}" })
      "template.app-degraded"    = yamlencode({ message = ":warning: *{{.app.metadata.name}}* is Degraded on `{{.app.spec.destination.name}}`." })
      "template.app-out-of-sync" = yamlencode({ message = ":mag: *{{.app.metadata.name}}* drifted from Git on `{{.app.spec.destination.name}}` (self-heal will revert)." })
    }
    # A trigger fires once when its condition turns true, then waits until it is false again.
    triggers = {
      "trigger.on-sync-failed"     = yamlencode([{ when = "app.status.operationState != nil and app.status.operationState.phase in ['Error', 'Failed']", send = ["app-sync-failed"] }])
      "trigger.on-health-degraded" = yamlencode([{ when = "app.status.health.status == 'Degraded'", send = ["app-degraded"] }])
      "trigger.on-out-of-sync"     = yamlencode([{ when = "app.status.sync.status == 'OutOfSync'", send = ["app-out-of-sync"] }])
    }
  } })
}

resource "helm_release" "argocd" {
  name       = "argocd"
  namespace  = kubernetes_namespace_v1.argocd.metadata[0].name
  repository = "https://argoproj.github.io/argo-helm"
  chart      = "argo-cd"
  version    = var.argocd_chart_version

  atomic          = true
  cleanup_on_fail = true
  wait            = true
  timeout         = 900

  values = concat([yamlencode({
    crds = {
      install = true
      keep    = true # a helm uninstall must never delete Applications (and with them, workloads)
    }

    configs = {
      cm = {
        # No webhook (public repo, no ingress for Argo CD): poll Git every 3 min.
        "timeout.reconciliation"        = "180s"
        "timeout.reconciliation.jitter" = "30s"
        "admin.enabled"                 = var.argocd_admin_enabled
        "exec.enabled"                  = false
        # Give Application objects a health status, so sync waves in the per-cluster
        # add-on app-of-apps wait for each child app to be Healthy (CRDs before LBC...).
        "resource.customizations.health.argoproj.io_Application" = <<-LUA
          hs = { status = "Progressing", message = "" }
          if obj.status ~= nil and obj.status.health ~= nil then
            hs.status = obj.status.health.status
            if obj.status.health.message ~= nil then hs.message = obj.status.health.message end
          end
          return hs
        LUA
      }
      params = {
        "server.insecure" = true # UI only via port-forward / `argocd admin dashboard`
      }
      rbac = {
        # Anyone who authenticates is read-only unless explicitly granted more.
        "policy.default" = "role:readonly"
        "scopes"         = "[groups, email]"
      }
    }

    dex = { enabled = false } # no IdP yet; production = SSO (Okta/Entra) via Dex or OIDC

    # Non-HA on purpose (hub has 4 vCPU). Production: ha values, redis-ha, controller sharding.
    controller = {
      replicas = 1
      resources = {
        requests = { cpu = "100m", memory = "384Mi" }
        limits   = { memory = "1Gi" }
      }
    }
    server = {
      replicas = 1
      resources = {
        requests = { cpu = "50m", memory = "128Mi" }
        limits   = { memory = "256Mi" }
      }
    }
    repoServer = {
      replicas = 1
      resources = {
        requests = { cpu = "50m", memory = "128Mi" }
        limits   = { memory = "512Mi" }
      }
    }
    applicationSet = {
      replicas = 1
      resources = {
        requests = { cpu = "25m", memory = "64Mi" }
        limits   = { memory = "128Mi" }
      }
    }
    redis = {
      resources = {
        requests = { cpu = "25m", memory = "64Mi" }
        limits   = { memory = "128Mi" }
      }
    }
    notifications = {
      enabled = true
      resources = {
        requests = { cpu = "10m", memory = "32Mi" }
        limits   = { memory = "128Mi" }
      }
    }
  })], local.slack_enabled ? [local.notifications_values] : [])

  # Credentials must be associated before the pods start.
  depends_on = [aws_eks_pod_identity_association.argocd]
}

# ===================== Register the hub itself as a cluster =====================
# Argo CD knows its own cluster as `in-cluster` implicitly, but implicit clusters
# carry no labels. Declaring it lets the ApplicationSet cluster generator select
# the hub exactly like any spoke (labels + annotations below).
resource "kubernetes_secret_v1" "in_cluster" {
  metadata {
    name      = "cluster-in-cluster"
    namespace = local.namespace
    labels = {
      "argocd.argoproj.io/secret-type" = "cluster"
      "env"                            = var.environment
      "region"                         = var.region
      "role"                           = "hub"
      "workload/ecommerce"             = "true"
    }
    annotations = {
      "cluster_name" = local.cluster_name
      "aws_region"   = var.region
      "vpc_id"       = data.aws_eks_cluster.hub.vpc_config[0].vpc_id
    }
  }

  data = {
    name   = "in-cluster"
    server = "https://kubernetes.default.svc"
    config = jsonencode({ tlsClientConfig = { insecure = false } })
  }

  depends_on = [helm_release.argocd]
}

# ===================== Root app-of-apps =====================
resource "helm_release" "argocd_apps" {
  name       = "argocd-apps"
  namespace  = kubernetes_namespace_v1.argocd.metadata[0].name
  repository = "https://argoproj.github.io/argo-helm"
  chart      = "argocd-apps"
  version    = var.argocd_apps_chart_version

  values = [yamlencode({
    applications = {
      root = {
        namespace = local.namespace
        project   = "default"
        source = {
          repoURL        = var.gitops_repo_url
          targetRevision = var.gitops_revision
          path           = "gitops/root"
        }
        destination = {
          name      = "in-cluster"
          namespace = local.namespace
        }
        syncPolicy = {
          automated = {
            prune    = false # never auto-delete an ApplicationSet (that would delete workloads)
            selfHeal = true
          }
        }
      }
    }
  })]

  depends_on = [kubernetes_secret_v1.in_cluster]
}
