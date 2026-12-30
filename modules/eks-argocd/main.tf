# Argo CD on the EKS cluster of the AWS demo stack (Phase 3 step 1.8), installed at
# every demo-up after the cluster and Cilium (modules/eks-cluster):
# 1. the namespace argocd;
# 2. the Secret argocd-notifications-secret, its Slack token written from Secrets
#    Manager through a write-only argument, so the token is in neither state nor plan;
# 3. the argo-cd chart, with the on-premises values and the AWS overlay on top;
# 4. the root Application, pointing at russetleaf-gitops's bootstrap/aws.
# Argo CD takes the chart's release over from Git in step 2.1, so later changes to its
# values and version are ignored here, as for Cilium.

resource "kubernetes_namespace_v1" "argocd" {
  metadata {
    name = "argocd"
  }
}

# The token never reaches OpenTofu's state or plan: the ephemeral resource is read
# during each plan and apply only, and data_wo is write-only ("All arguments including
# the secret data will be stored in the raw state as plain-text" otherwise: the
# Kubernetes provider's kubernetes_secret_v1 page).
# The entry's name, rl/aws/argocd/slack-bot-token (var.slack_token_secret_name), is the
# step 1.8 spec's (Approach 3). The spec's two pending decisions, decision 1 (TLS for
# Argo CD's server on AWS) and decision 2 (Renovate for the argo-cd chart pins), do not
# change it.
ephemeral "aws_secretsmanager_secret_version" "slack_token" {
  secret_id = var.slack_token_secret_name
}

resource "kubernetes_secret_v1" "notifications" {
  metadata {
    name      = "argocd-notifications-secret"
    namespace = kubernetes_namespace_v1.argocd.metadata[0].name
    labels = {
      "app.kubernetes.io/part-of" = "argocd"
    }
  }

  type = "Opaque"

  data_wo = {
    "slack-token" = ephemeral.aws_secretsmanager_secret_version.slack_token.secret_string
  }
  data_wo_revision = var.slack_token_revision
}

# The Service stays ClusterIP (the chart's default, which neither values file changes):
# the UI is reached only with kubectl port-forward, through the access entries of
# step 1.4. The values keep notifications.secret.create false, so the chart leaves the
# Secret above alone.
resource "helm_release" "argocd" {
  name       = "argocd"
  namespace  = kubernetes_namespace_v1.argocd.metadata[0].name
  repository = "https://argoproj.github.io/argo-helm"
  chart      = "argo-cd"
  version    = var.chart_version

  values = var.values

  lifecycle {
    ignore_changes = [values, version]
  }

  depends_on = [kubernetes_secret_v1.notifications]
}

# The root Application as this Helm release is the step 1.8 spec's (Approach 4). The
# spec's two pending decisions, decision 1 (TLS for Argo CD's server on AWS) and
# decision 2 (Renovate for the argo-cd chart pins), do not change it.
# The root Application comes from a local chart rather than kubernetes_manifest, which
# "requires API access during planning time" and so "cannot be created in the same
# apply operation" as the cluster (the Kubernetes provider's kubernetes_manifest page),
# while demo-up creates the cluster and Argo CD in one apply. Helm checks the
# Application kind only when it installs, after the argo-cd release has created the CRD.
resource "helm_release" "root" {
  name      = "argocd-root"
  namespace = kubernetes_namespace_v1.argocd.metadata[0].name
  chart     = "${path.module}/charts/root-application"

  values = [yamlencode({
    repoURL        = var.gitops_repo_url
    targetRevision = var.gitops_revision
    path           = var.gitops_path
  })]

  # Step 2.1's root.yaml in bootstrap/aws takes the Application over, as on premises
  lifecycle {
    ignore_changes = [values]
  }

  depends_on = [helm_release.argocd]
}
