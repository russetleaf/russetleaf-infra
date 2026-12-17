# The Talos provider talks to each node's apid (port 50000) over WireGuard; it has no
# provider-level settings. The Helm provider only renders charts (helm_template) for
# Talos's inline manifests and never connects to a cluster.

provider "talos" {}

provider "helm" {}

# The Cloudflare provider reads the account API token rl-onprem-opentofu from
# CLOUDFLARE_API_TOKEN (README, Part 1), never from a file or a variable.
provider "cloudflare" {}
