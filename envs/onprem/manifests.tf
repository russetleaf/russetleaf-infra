# The inline manifests Talos applies when the cluster starts (ADR 1039), rendered from
# the charts with helm_template, as Talos's Cilium guide renders them with helm template.

# Cilium's and Argo CD's values, from russetleaf-gitops at a pinned commit.
data "http" "gitops_values" {
  for_each = toset(["cilium", "argocd"])

  url = "https://raw.githubusercontent.com/russetleaf/russetleaf-gitops/${local.gitops_values_ref}/platform/${each.key}/overlays/onprem/values.yaml"

  lifecycle {
    postcondition {
      condition     = self.status_code == 200
      error_message = "Could not fetch ${each.key}'s values from russetleaf-gitops at the pinned commit."
    }
  }
}

data "helm_template" "cilium" {
  name         = "cilium"
  namespace    = "kube-system"
  repository   = "https://helm.cilium.io"
  chart        = "cilium"
  version      = local.cilium_version
  kube_version = local.kubernetes_version

  # The values file Argo CD also applies (russetleaf-gitops, step 3.1): Talos's
  # documented values, with Hubble, WireGuard and eBPF masquerading (spec 2.2).
  values = [data.http.gitops_values["cilium"].response_body]
}

data "helm_template" "argocd" {
  name         = "argocd"
  namespace    = "argocd"
  repository   = "https://argoproj.github.io/argo-helm"
  chart        = "argo-cd"
  version      = local.argocd_chart_version
  kube_version = local.kubernetes_version
  include_crds = true
  values       = [data.http.gitops_values["argocd"].response_body]
}

data "helm_template" "metrics_server" {
  name         = "metrics-server"
  namespace    = "kube-system"
  repository   = "https://kubernetes-sigs.github.io/metrics-server/"
  chart        = "metrics-server"
  version      = local.metrics_server_version
  kube_version = local.kubernetes_version
  # Default values: metrics-server verifies the kubelets' serving certificates, which
  # the approver below gets signed by the cluster's CA; no --kubelet-insecure-tls.
}

# The kubelet serving-certificate approver publishes plain manifests, not a chart; the
# release's own file is fetched, pinned by tag.
data "http" "cert_approver" {
  url = "https://raw.githubusercontent.com/alex1989hu/kubelet-serving-cert-approver/${local.cert_approver_version}/deploy/standalone-install.yaml"

  lifecycle {
    postcondition {
      condition     = self.status_code == 200
      error_message = "Could not fetch the kubelet serving-certificate approver's manifest."
    }
  }
}

locals {
  argocd_namespace = yamlencode({
    apiVersion = "v1"
    kind       = "Namespace"
    metadata   = { name = "argocd" }
  })

  # The chart's ApplicationSet CRD is about 1.5 MB, almost all of it the schema's
  # descriptions, and would make each machine config about 2.3 MB. At bootstrap it is
  # replaced by the same CRD without a schema; step 3.1 hands Argo CD to Argo CD, which
  # applies the chart's full CRD server-side.
  argocd_manifest = join("\n---\n", concat([
    for document in split("\n---\n", data.helm_template.argocd.manifest) :
    document if !strcontains(document, "name: applicationsets.argoproj.io")
    ], [yamlencode({
      apiVersion = "apiextensions.k8s.io/v1"
      kind       = "CustomResourceDefinition"
      metadata = {
        name   = "applicationsets.argoproj.io"
        labels = { "app.kubernetes.io/name" = "applicationsets.argoproj.io", "app.kubernetes.io/part-of" = "argocd" }
      }
      spec = {
        group = "argoproj.io"
        names = {
          kind       = "ApplicationSet"
          listKind   = "ApplicationSetList"
          plural     = "applicationsets"
          shortNames = ["appset", "appsets"]
          singular   = "applicationset"
        }
        scope = "Namespaced"
        versions = [{
          name         = "v1alpha1"
          served       = true
          storage      = true
          schema       = { openAPIV3Schema = { type = "object", "x-kubernetes-preserve-unknown-fields" = true } }
          subresources = { status = {} }
        }]
      }
  })]))

  # The root Application: Argo CD syncs everything else from russetleaf-gitops.
  root_application = yamlencode({
    apiVersion = "argoproj.io/v1alpha1"
    kind       = "Application"
    metadata = {
      name       = "root"
      namespace  = "argocd"
      finalizers = ["resources-finalizer.argocd.argoproj.io"]
    }
    spec = {
      project = "default"
      source = {
        repoURL        = "https://github.com/russetleaf/russetleaf-gitops.git"
        targetRevision = "main"
        path           = "bootstrap/onprem"
      }
      destination = {
        server    = "https://kubernetes.default.svc"
        namespace = "argocd"
      }
      syncPolicy = {
        automated = {
          prune    = true
          selfHeal = true
        }
      }
    }
  })

  # No pod reaches a node's apid, trustd or etcd (spec 2.2, decision 5). Cilium decides
  # by the pod's identity before any address translation, which the Talos firewall
  # cannot see; enableDefaultDeny off keeps every other traffic as it is. Step 6.3
  # takes it over with the other Cilium policies.
  pod_to_node_deny = yamlencode({
    apiVersion = "cilium.io/v2"
    kind       = "CiliumClusterwideNetworkPolicy"
    metadata   = { name = "deny-pods-to-node-control-ports" }
    spec = {
      description       = "No pod reaches a node's apid (50000), trustd (50001) or etcd (2379-2380); every other traffic is unaffected."
      endpointSelector  = {}
      enableDefaultDeny = { egress = false, ingress = false }
      egressDeny = [{
        toEntities = ["host", "remote-node"]
        toPorts = [{
          ports = [
            { port = "50000", protocol = "TCP" },
            { port = "50001", protocol = "TCP" },
            { port = "2379", endPort = 2380, protocol = "TCP" },
          ]
        }]
      }]
    }
  })

  # Cilium and Argo CD are handed over to Argo CD in step 3.1
  # (bootstrap_inline_manifests = false); the others stay with Talos.
  inline_manifests = merge(
    var.bootstrap_inline_manifests ? {
      "cilium"           = data.helm_template.cilium.manifest
      "argocd"           = "${local.argocd_namespace}---\n${local.argocd_manifest}"
      "root-application" = local.root_application
    } : {},
    {
      "deny-pods-to-node-control-ports" = local.pod_to_node_deny
      "kubelet-serving-cert-approver"   = data.http.cert_approver.response_body
      "metrics-server"                  = data.helm_template.metrics_server.manifest
    },
  )
}
