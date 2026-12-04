{{/* Shared spec for every child Application. Args: dict "root" $ "wave" "N" "name" "x" "namespace" "ns" */}}
{{- define "addon.meta" -}}
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: {{ .root.Values.cluster.name }}-{{ .name }}
  namespace: argocd
  labels:
    mcgitops/cluster: {{ .root.Values.cluster.name | quote }}
    mcgitops/layer: addons
  annotations:
    argocd.argoproj.io/sync-wave: {{ .wave | quote }}
  # Deleting the Application deletes what it deployed (used by the destroy workflow).
  finalizers:
    - resources-finalizer.argocd.argoproj.io
{{- end }}

{{/* Arg: list of extra sync options (may be empty). */}}
{{- define "addon.syncPolicy" -}}
syncPolicy:
  automated:
    prune: true
    selfHeal: true
  syncOptions:
    - CreateNamespace=true
    - ServerSideApply=true
    {{- range . }}
    - {{ . }}
    {{- end }}
  retry:
    limit: 10
    backoff:
      duration: 10s
      factor: 2
      maxDuration: 5m
{{- end }}
