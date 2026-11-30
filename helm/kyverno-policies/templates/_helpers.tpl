{{- define "kyverno-policies.enabled" -}}
{{- $v := index (index . 2).Values "kyverno-policies" }}
{{- $p := default dict (index (default dict $v.policies) (index . 0)) }}
{{- $c := default dict (index (default dict $v.policyCategories) (index . 1)) }}
{{- if hasKey $p "enabled" }}
{{- if $p.enabled }}true{{ end }}
{{- else if hasKey $c "enabled" }}
{{- if $c.enabled }}true{{ end }}
{{- end }}
{{- end -}}

{{- define "kyverno-policies.settings" -}}
{{- $v := index (index . 2).Values "kyverno-policies" }}
{{- $p := default dict (index (default dict $v.policies) (index . 0)) }}
{{- $c := default dict (index (default dict $v.policyCategories) (index . 1)) }}
{{- $action := coalesce $p.validationFailureAction $c.validationFailureAction $v.validationFailureAction "Audit" }}
{{- $background := true }}
{{- if hasKey $p "background" }}
{{- $background = $p.background }}
{{- else if hasKey $c "background" }}
{{- $background = $c.background }}
{{- else if hasKey $v "background" }}
{{- $background = $v.background }}
{{- end }}
validationActions:
{{- if eq (lower $action) "enforce" }}
  - Deny
{{- else }}
  - Audit
{{- end }}
failurePolicy: {{ coalesce $p.failurePolicy $c.failurePolicy $v.failurePolicy "Ignore" }}
evaluation:
  admission:
    enabled: true
  background:
    enabled: {{ $background }}
{{- end -}}

{{- define "kyverno-policies.podAutogen" -}}
autogen:
  podControllers:
    controllers:
      - deployments
      - daemonsets
      - statefulsets
      - jobs
      - cronjobs
      - replicasets
      - replicationcontrollers
{{- end -}}

{{- define "kyverno-policies.matchPods" -}}
matchConstraints:
  resourceRules:
    - apiGroups: [""]
      apiVersions: [v1]
      operations: [CREATE, UPDATE]
      resources: [pods]
{{- end -}}
