# Description

This is a template repository for the ITGix ADP (Application development platform) for ArgoCD gitops repo that is tailored towards AI workloads. 

- Sample RAG apps

- Vector databases

- Batch and scheduling systems that run on Kubernetes that allow complex bat


# ArgoCD Installation
1. Install ArgoCD via HELM:

```
 cd helm/argo-cd
 helm upgrade --install argocd .  -n argocd -f values.yaml --create-namespace
```
2. Output initial Admin password. It is auto-generated and we need it to access the UI or via argo-cli

```
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" | base64 -d)
```

3. Register the initial GitLab repository using Kubernetes Manifest

```
cd manifests/argocd
kubectl apply -f gitlab-repo.yaml -n argocd
```

This will register the repository in ArgoCD. The username and password ( in this case GitLab Access token) need to be provided in the manifest. They are then stored in Kubernetes Secret.

4. Create initial Application that is actually ArgoCD itself

```
kubectl apply -f argocd-application.yaml
```
4.1. Deploy the `my-app` application that is used to monitor a specific path/source for changes and auto-create applicaitons or other resources from there.

This will create an Application that is actually ArgoCD, which we initially installed. The repository and values are configured in the manifest and can be further edited.

5. Auto addition of applications.
Creating CRD of kind Application inside `manifests/applications` will automatically be picked up by argocd and created.
To enable this we need to deploy the app of apps:
This is for applications that will be the same across all stages and regions
```
kubectl apply -f app-of-app.yaml
```

Then install application services for the specific stage and region:
```
kubectl apply -n argocd -f ./manifests/applications/infra-app-stages/stage/eu-west-1/infra-services.yaml
```

P.S. 

There is also a generic application.yaml that has all options for creating other applications. Can be used for reference.

# Optional infra services

## Kafka operator (Strimzi)

Set `enable_kafka_operator: true` in the environment config to deploy the Strimzi cluster
operator (`helm/kafka-operator`, a wrapper around the upstream `strimzi-kafka-operator` chart)
into the `strimzi-system` namespace. It installs the operator only, watching all namespaces
(`watchAnyNamespace: true`), so Kafka clusters are meant to be created by application repos in
their own namespace, not by this chart. A sample `Kafka` cluster manifest ships in a follow-up
PR. `kafka_operator_branch` overrides the targetRevision of the `helm/kafka-operator` path the
same way the other `<app>_branch` keys do.

## OpenCost (Kubernetes cost monitoring)

Set `opencost_enabled: true` in the environment config to deploy OpenCost (`helm/opencost`, a
wrapper around the upstream `opencost` chart) into the `opencost` namespace. It requires
`enable_prometheus_stack: true` and fails the render with a message naming that key otherwise:
OpenCost reads its cost data from the kube-prometheus-stack Prometheus
(`kube-prometheus-stack-prometheus.monitoring:9090`) and exposes its own metrics through a
ServiceMonitor. Costs are calculated from public list prices, so no cloud credentials or IAM
are needed. The OpenCost UI is disabled and there is no ingress; Grafana is the only surface,
through the upstream community dashboard "OpenCost / Cost reporter / Basic overview"
(`helm/opencost/dashboards/`, provisioned as a ConfigMap in `monitoring` with the
`grafana_dashboard` label). The cluster id comes from `eks_cluster_name` (aws, default),
`gke_cluster_name` (gcp) or `aks_cluster_name` (azure). `opencost_branch` overrides the
targetRevision of the `helm/opencost` path the same way the other `<app>_branch` keys do.

## Karpenter default NodePool disruption

The `default` NodePool rendered by `helm/karpenter` (when `enable_karpenter: true`) takes its
disruption settings from `configuration.disruption` in `helm/karpenter/values.yaml`. Every key can
be overridden per environment in `helm/karpenter/values/<env>/<region>/values.yaml` of the
destination repo. Defaults:

```yaml
configuration:
  disruption:
    consolidationPolicy: WhenEmptyOrUnderutilized   # WhenEmpty | WhenEmptyOrUnderutilized | Balanced
    consolidateAfter: 300s                          # "Never" disables consolidation
    expireAfter: 720h                               # "Never" allowed
    # terminationGracePeriod: 48h                   # optional, omitted when unset
    budgets:
      - nodes: "10%"                                # no reasons: applies to Empty, Drifted and Underutilized
      - nodes: "1"
        reasons: [Underutilized]                    # pod-moving consolidation, one node at a time
```

- `consolidationPolicy`, `consolidateAfter` and `budgets` are rendered into the NodePool's
  `spec.disruption`; `consolidateAfter` is always rendered because the CRD requires it.
- `expireAfter` and `terminationGracePeriod` are rendered under `spec.template.spec`, not under
  `disruption`. `terminationGracePeriod` is only rendered when set; once it is reached Karpenter
  drains the node regardless of PodDisruptionBudgets and `karpenter.sh/do-not-disrupt`.
- `budgets` is passed through as given. When several budgets are active Karpenter applies the most
  restrictive one. Karpenter has no utilization threshold: "underutilized" is its own decision that
  the pods fit on other nodes or on a cheaper replacement, and budgets are the way to pace it.
- **A `budgets` override replaces the default list, it does not merge with it** (Helm replaces
  lists). Repeat the default rules you want to keep.
- **A budget `schedule` is cron in UTC only** (the CRD does not support time zones) and must be
  set together with `duration` (minutes or hours), and the reverse.

Example environment override with a weekday freeze of pod-moving consolidation from 07:00 to
18:00 UTC:

```yaml
# helm/karpenter/values/<env>/<region>/values.yaml
configuration:
  disruption:
    consolidateAfter: 15m
    budgets:                       # replaces the default list: the first two rules are repeated
      - nodes: "10%"
      - nodes: "1"
        reasons: [Underutilized]
      - nodes: "0"
        schedule: "0 7 * * mon-fri"
        duration: 11h
        reasons: [Underutilized]
```

**Upgrade note.** Until this change the NodePool hardcoded `consolidateAfter: 60s` and rendered no
budgets. An environment that takes a template tag with this change gets `consolidateAfter: 300s`,
an explicit `expireAfter: 720h` (the same as Karpenter's implicit default before) and the two
default budgets, so `Underutilized` consolidation now removes at most one node at a time.
Consolidation is slower and paced by default; idle capacity can live a few minutes longer. Set
`configuration.disruption.consolidateAfter: 60s` in the environment values to keep the old timing.

## DevLake (deprecated here)

DevLake is no longer part of this template as of the next tag. It is installed as an optional
platform tool from the Backstage software catalog (`itgix/adp-backstage-scaffold`, template
"Apache DevLake") into the environment's applications GitOps repo. `enable_devlake`,
`devlake_ingress_annotations`, `devlake_ingress_host` and `devlake_branch` are no longer read.
Existing `helm/devlake/` and `application-devlake.yaml` files in a destination repo are not
removed by installer updates and keep working until deleted by hand.

## Backstage software catalog

`catalog.locations` in `helm/backstage/values.yaml` registers two kinds of entries from
`itgix/adp-backstage-scaffold`: the scaffolder forms (new application on GitHub, new application
on GitLab) one by one, and the optional platform applications (DevLake, ...) through the single
`Location` file `catalog-info.yaml`. A new optional application is added to that file in the
scaffold repo, not in this template; a new scaffolder form gets its own entry here.

# Dependency updates (Renovate)

A self-hosted Renovate run (scheduled pipeline) opens pull requests against this template
repository for Helm chart and container image updates. The repository-specific rules live in
`.github/renovate.json5`; the schedule, PR limit, dependency dashboard and labels come from the
runner's global configuration. Renovate PRs are never auto-merged: each one is reviewed, merged
and released with a tag like any other change. The installer does not copy `.github/` into
customer GitOps repositories, so Renovate only ever runs against this template.

Tracked:

- Chart dependencies in every `helm/*/Chart.yaml`, one PR per chart directory named after the
  chart. Major updates get the extra label `major`.
- Image tags in the values files we write ourselves: `helm/aws-load-balancer-controller/values.yaml`
  and `helm/fluent-bit/values.yaml`.
- Image strings that the values parser cannot see, through regex managers:
  `configCli.image` in `helm/keycloak/values.yaml` (only tags for the same Keycloak version are
  proposed), `adpagent.image` in `helm/adp-agent/values.yaml` (private ECR) and the plugin image
  in `helm/barman-cloud-plugin/templates/manifest.yaml`. That manifest is a copied upstream
  release manifest: a version bump means re-copying the whole manifest from the new release and
  updating `appVersion` in its `Chart.yaml`, as the PR description says.

Deliberately not tracked:

- `helm/argo-cd/`, a vendored copy of the upstream chart that is upgraded by hand (issue #283),
  and every `charts/` subdirectory.
- The other values files. Most are full copies of upstream defaults (kube-prometheus-stack, loki,
  tempo, falco, trivy-operator, ...), whose image tags follow the chart version; the rest are
  short overrides without image pins.
- `latest` tags.

To track a new image: if it sits in a hand-written values file under the usual
`image.repository`/`image.tag` keys, add that file to the `helm-values` allow-list rule in
`.github/renovate.json5`. If it is a single `image: <name>:<tag>` string or lives in a template,
add a `customManagers` entry with a `managerFilePatterns` entry for the file and a `matchStrings`
regex that captures `depName` and `currentValue` (JavaScript regex syntax, no lookbehind). Never
point Renovate at a full upstream copy of a values file or manifest.
