# The Argo CD module's settings, checked on a plan with mocked AWS, Helm and Kubernetes
# providers, so the test needs no credentials or cluster (Phase 3 plan step 1.8)

mock_provider "aws" {}

mock_provider "helm" {}

mock_provider "kubernetes" {}

variables {
  values = [
    "notifications:\n  secret:\n    create: false\n",
    "global:\n  domain: localhost:8080\n",
  ]
}

run "argocd" {
  command = plan

  assert {
    condition     = kubernetes_secret_v1.notifications.metadata[0].name == "argocd-notifications-secret" && kubernetes_secret_v1.notifications.metadata[0].namespace == "argocd"
    error_message = "The token goes to argocd-notifications-secret in argocd, where the values' notifiers read $slack-token."
  }

  assert {
    condition     = kubernetes_secret_v1.notifications.data_wo == null
    error_message = "data_wo is write-only, so the plan holds no token."
  }

  assert {
    condition     = kubernetes_secret_v1.notifications.data_wo_revision == 1
    error_message = "The token's revision defaults to 1."
  }

  assert {
    condition     = helm_release.argocd.chart == "argo-cd" && helm_release.argocd.version == "10.20.12" && helm_release.argocd.repository == "https://argoproj.github.io/argo-helm"
    error_message = "The chart and version are the on-premises ones (envs/onprem's argocd_chart_version)."
  }

  assert {
    condition     = helm_release.argocd.name == "argocd" && helm_release.argocd.namespace == "argocd"
    error_message = "The release name is argocd, the release name russetleaf-gitops's Application uses, so Argo CD adopts the same objects."
  }

  assert {
    condition     = length(helm_release.argocd.values) == 2
    error_message = "The release takes the value files it is given, in order."
  }

  assert {
    condition     = yamldecode(helm_release.root.values[0]).path == "bootstrap/aws" && yamldecode(helm_release.root.values[0]).targetRevision == "main"
    error_message = "The root Application syncs bootstrap/aws on main."
  }

  assert {
    condition     = endswith(helm_release.root.chart, "charts/root-application")
    error_message = "The root Application comes from the module's local chart."
  }
}

run "empty_values_refused" {
  command = plan

  variables {
    values = []
  }

  expect_failures = [var.values]
}

run "chart_version_exact" {
  command = plan

  variables {
    chart_version = "10.20"
  }

  expect_failures = [var.chart_version]
}
