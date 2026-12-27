# envs/onprem: the Talos cluster rl-onprem

The on-premises cluster `rl-onprem`: three Talos control-plane nodes behind the virtual IP `10.10.0.10`, Cilium, Argo CD and its root Application, and its Cloudflare Tunnel, DNS records and Access ([step 4.3](https://docs.russetleaf.dev/specs/phase-1/4.3-gateway-and-tunnel/); [Cloudflare](#cloudflare) below) ([Phase 1 step 2.2](https://docs.russetleaf.dev/phase-1-russetleaf-dev/plan/#step-22-talos-cluster-three-control-plane-nodes), [spec](https://docs.russetleaf.dev/specs/phase-1/2.2-talos-cluster/)). It is applied from the workstation over WireGuard, with no AWS profile, once the nodes have been prepared with the [Talos nodes setup guide](https://docs.russetleaf.dev/phase-1-russetleaf-dev/setup/talos-nodes/) and wait in maintenance mode.

## Files

- `versions.tf`: the OpenTofu and provider versions, and the state and plan encryption ([ADR 1054](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1054-opentofu-state-and-plan-encryption/)).
- `providers.tf`: the Talos, Helm and Cloudflare providers, with no settings (the Cloudflare provider reads its token from `CLOUDFLARE_API_TOKEN`), and the AWS provider for russetleaf-onprem with the profile `rl-onprem-admin`, plus an alias `staging` that tags `Env=staging`.
- `variables.tf`: the passphrase, the host firewall's default action, whether Cilium and Argo CD are inline manifests, where the kubeconfig and talosconfig are written, the Cloudflare account's ID, the operator's address for Access, and russetleaf-onprem's account ID.
- `onprem.auto.tfvars.example`: russetleaf-onprem's account ID, kept out of Git. Copy it to `onprem.auto.tfvars`, which Git ignores and OpenTofu loads by itself, and fill it in.
- `locals.tf`: the versions, the addresses and each node's interface and system disk.
- `image.tf`: the Image Factory schematic, with its kernel arguments (AppArmor on, SELinux off), and the Secure Boot installer image.
- `manifests.tf`: the inline manifests, rendered from the charts, with Cilium's and Argo CD's values read from `russetleaf-gitops` at the commit `gitops_values_ref` in `locals.tf` names, the same files Argo CD applies (Renovate moves the commit forward): Cilium, Argo CD (with its ApplicationSet CRD replaced by one without a schema, since the chart's is about 1.5 MB, until step 3.1), the root Application, the kubelet serving-certificate approver and metrics-server.
- `talos.tf`: the machine secrets, one machine config per node, the apply, the bootstrap and the admin credentials.
- `cloudflare.tf`: the tunnel `rl-onprem` and its routes to Cilium's Gateway, the DNS records for the site and the admin hostnames, the Zero Trust organization (imported), the one-time PIN login, the Access policy `operator` and an Access application per admin hostname.
- `s3.tf`: the buckets (media, database backups, Loki's logs, Tempo's traces, the access-log bucket and staging's media), built by `modules/s3-bucket` ([step 2.3 spec](https://docs.russetleaf.dev/specs/phase-1/2.3-aws-and-cloudflare-resources/)).
- `kms.tf`: the database backups' key `alias/rl-onprem-db-backups`, which the account administers but only the backup, restore and staging users use.
- `iam.tf`: the cluster's scoped IAM users under `/rl-onprem-cluster/`, each in a group of its own holding its policy, and the access keys of the jobs that use theirs.
- `secrets.tf`: the cluster's Secrets Manager entries, with External Secrets' key and the tunnel token written to them.
- `cloudflare-zone.tf`: russetleaf.dev's settings (Always Use HTTPS, minimum TLS 1.2, TLS 1.3, SSL Full (strict), the security level), HSTS, the Free Managed Ruleset, the custom rule blocking `/xmlrpc.php`, the rate limit on `/wp-login.php`, the security headers, and DNSSEC (imported).
- `cloudflare-records.tf`: the records made by hand before OpenTofu (the docs site, Google Workspace's and GitHub's), imported.
- `cloudflare-access-notifications.tf`: Google as a login method for Access (Cloudflare's generic Google method; improvement I1-28), and the notifications for tunnel health, tunnel changes and HTTP DDoS attacks, through the webhook destination `rl-onprem-alerts`.
- `ses.tf`: the SES domain identity `russetleaf.dev` in `us-east-1` with Easy DKIM, and its three DKIM records at Cloudflare.
- `outputs.tf`: the schematic, the installer image, the rendered machine configs, and the tunnel's ID and token.

## State

The state is in the S3 bucket that `bootstrap/` created in russetleaf-shared-services, under the key `envs/onprem/terraform.tfstate`, encrypted with the same passphrase as `envs/org`, with the backend set up on the workstation as the [bootstrap README](../../bootstrap/README.md#state) describes (`backend.hcl` and `.envrc`, which also sets the passphrase). It holds the cluster's CA keys. The machine secrets are generated with `talosctl`, stored in Bitwarden as `rl-onprem - Talos secrets bundle, part <n> of <total>` (a Bitwarden note holds at most 10,000 encrypted characters, and the bundle is about 9,000 plain ones), and imported, so that Bitwarden holds the bundle itself. If the state is lost, the bundle is imported again (Part 2, from the step that reads it back).

## Running it

### Part 1: Prerequisites

In a terminal in this folder, on the branch being applied, with the WireGuard tunnel up and the three nodes in maintenance mode:

```bash
git branch --show-current
nmcli connection up rl-onprem-vpn
for n in 11 12 13; do talosctl get securitystate --insecure --nodes 10.10.0.$n; done
```

Each node answers with `SECUREBOOT` `true`. Then unlock the Bitwarden CLI for the project's account, on its own, since it asks for the master password:

```bash
export BITWARDENCLI_APPDATA_DIR="${HOME}/.config/Bitwarden CLI RussetLeaf"
export BW_SESSION="$(bw unlock --raw)"
```

Then the Cloudflare token, the Cloudflare account's ID and the operator's address, without showing them (direnv has set the passphrase):

```bash
bw sync
cf_item='Cloudflare russetleaf - rl-onprem-opentofu API token'
export CLOUDFLARE_API_TOKEN="$(bw get password "${cf_item}")"
export TF_VAR_cloudflare_account_id="$(bw get item "${cf_item}" | jq -r '.fields[]? | select(.name == "Account ID") | .value')"
export TF_VAR_cloudflare_zone_id="$(bw get item "${cf_item}" | jq -r '.fields[]? | select(.name == "Zone ID") | .value')"
export TF_VAR_operator_email="$(bw get username 'Google Workspace russetleaf - operator login')"
export TF_VAR_google_oauth_client_id="$(bw get username 'Google Workspace russetleaf - rl-onprem-access OAuth client')"
export TF_VAR_google_oauth_client_secret="$(bw get password 'Google Workspace russetleaf - rl-onprem-access OAuth client')"
export TF_VAR_slack_onprem_alerts_webhook_url="$(bw get notes 'Slack russetleaf #rl-onprem-alerts - incoming webhook')"
unset cf_item
for v in TF_VAR_state_passphrase CLOUDFLARE_API_TOKEN TF_VAR_cloudflare_account_id TF_VAR_cloudflare_zone_id TF_VAR_operator_email TF_VAR_google_oauth_client_id TF_VAR_google_oauth_client_secret TF_VAR_slack_onprem_alerts_webhook_url; do
  [ -n "${!v}" ] && echo "${v} set" || echo "${v} EMPTY"
done
tofu init
```

Expected: each of the eight names followed by `set`. The AWS provider uses the profile `rl-onprem-admin` of the same AWS access portal session that direnv used, and `onprem.auto.tfvars` must exist (`ls onprem.auto.tfvars`).

### Part 2: The machine secrets (once)

First check that no bundle is stored already (a second copy would break the read-back, since `bw get notes` refuses a name that matches two items) and that the state is empty:

```bash
bw list items --search 'rl-onprem - Talos secrets bundle' | jq length
tofu state list
```

Expected: `0`, and no `talos_machine_secrets.this` in the state. If items exist but the state is empty, an earlier run stopped before the import; delete them for good (they hold key material) and start again:

```bash
bw list items --search 'rl-onprem - Talos secrets bundle' | jq -r '.[].id' \
  | while read -r id; do bw delete item "${id}" --permanent; done
bw sync
```

Generate the bundle in memory (`/dev/shm`), and split it into parts of at most 6,500 bytes without breaking a line: a Bitwarden note holds at most 10,000 encrypted characters, about 7,500 plain ones, and the bundle is about 9,000. The sizes are shown, never the contents:

```bash
umask 077
bundle_dir="$(mktemp -d -p /dev/shm)"
talosctl gen secrets --talos-version v1.14.9 -o "${bundle_dir}/secrets.yaml"
split -C 6500 -d "${bundle_dir}/secrets.yaml" "${bundle_dir}/part-"
wc -c "${bundle_dir}"/part-*
```

Expected: two or three parts, none over 6,500 bytes. Store each as a **Note** item named `rl-onprem - Talos secrets bundle, part <n> of <total>`:

```bash
parts=("${bundle_dir}"/part-*)
total=${#parts[@]}
for i in $(seq 1 "${total}"); do
  bw get template item \
    | jq --rawfile notes "${parts[$((i - 1))]}" --arg name "rl-onprem - Talos secrets bundle, part ${i} of ${total}" \
      '.type = 2 | .secureNote = {type: 0} | .login = null | .name = $name | .notes = $notes' \
    | bw encode | bw create item >/dev/null && echo "Part ${i} of ${total} stored" || echo "Part ${i} of ${total} not stored"
done
bw sync
```

Expected: every part `stored`. Then read the parts back, and import the bundle only if the read-back is not empty and matches it byte for byte (the provider crashes on an empty file). The parts are picked by their exact names with `jq`, since `bw get notes <name>` searches, and "part 1 of 2" also finds "part 2 of 2"; `jq -j` prints each note exactly, adding no newline:

```bash
items="$(bw list items --search 'rl-onprem - Talos secrets bundle')"
for i in $(seq 1 "${total}"); do
  jq -j --arg n "rl-onprem - Talos secrets bundle, part ${i} of ${total}" \
    '[.[] | select(.name == $n)] | if length == 1 then .[0].notes else error("expected exactly one item named " + $n) end' <<< "${items}"
done > "${bundle_dir}/readback.yaml"
unset items
[ -s "${bundle_dir}/readback.yaml" ] && cmp "${bundle_dir}/secrets.yaml" "${bundle_dir}/readback.yaml" \
  && echo "Bitwarden copy matches" \
  && tofu import talos_machine_secrets.this "${bundle_dir}/secrets.yaml"
```

Expected: `Bitwarden copy matches`, then `Import successful!`. Then delete the files and check the state:

```bash
shred -u "${bundle_dir}"/* && rmdir "${bundle_dir}"
tofu state list
```

Expected, in full (the import also reads the data sources into the state, which hold no resources):

```text
data.helm_template.argocd
data.helm_template.cilium
data.helm_template.metrics_server
data.http.cert_approver
data.talos_client_configuration.this
talos_machine_secrets.this
```

**To restore the state after a loss,** read the parts back into a new folder in memory and import that file: `umask 077`, `bundle_dir="$(mktemp -d -p /dev/shm)"`, set `total` to the number of parts the item names show (`bw list items --search 'rl-onprem - Talos secrets bundle' | jq -r '.[].name'`), run the read-back block's first five lines, check the file is not empty (`[ -s "${bundle_dir}/readback.yaml" ]`), then `tofu import talos_machine_secrets.this "${bundle_dir}/readback.yaml"`, and shred the folder.

### Part 3: Validate the machine configs

Render the three configs without touching the nodes (the `-target` limits the run to the schematic, which Image Factory returns unchanged for the same extensions, and the config data), and check each with Talos's own validator, in memory:

```bash
tofu apply -target=talos_image_factory_schematic.this -target=data.talos_machine_configuration.node
```

Expected: a plan that creates only `talos_image_factory_schematic.this`; answer `yes`. Then:

```bash
configs_dir="$(mktemp -d -p /dev/shm)"
tofu output -json machine_configs > "${configs_dir}/all.json"
for n in rl-onprem-cp01 rl-onprem-cp02 rl-onprem-cp03; do
  jq -r --arg n "${n}" '.[$n]' "${configs_dir}/all.json" > "${configs_dir}/${n}.yaml"
  talosctl validate --config "${configs_dir}/${n}.yaml" --mode metal --strict
done
shred -u "${configs_dir}"/* && rmdir "${configs_dir}"
```

Expected: `/dev/shm/tmp.<random>/rl-onprem-cp01.yaml is valid for metal mode`, and the same for the other two.

### Part 4: Plan

```bash
tofu plan -out=onprem.tfplan
tofu show -no-color onprem.tfplan > <scratchpad>/onprem-plan.txt
tofu show -json onprem.tfplan > /dev/shm/onprem-plan.json
AWS_PROFILE=rl-onprem-admin python3 ../../tools/check_plan.py /dev/shm/onprem-plan.json; rm -f /dev/shm/onprem-plan.json
```

The plan is checked with `tools/check_plan.py` (every AWS resource tagged, only the allowed Regions, each policy through IAM Access Analyzer), as CI checks `envs/github`'s; its JSON holds sensitive values in clear, so it is written to memory, never shown, and deleted at once. Expected: `0 problem(s)`; any problem is fixed before the apply. Access Analyzer is called with the AWS CLI, which needs a profile of its own: the folder's `.envrc` gives one to OpenTofu only (`AWS_PROFILE=rl-onprem-admin` on the command).

The plan creates one `talos_machine_configuration_apply` per node, the bootstrap, the kubeconfig and the two credential files, and never replaces `talos_machine_secrets`.

### Part 5: Apply

```bash
tofu apply onprem.tfplan
rm onprem.tfplan
```

Each node installs Talos on its system disk from the Secure Boot installer image, restarts from the disk, and joins; `rl-onprem-cp03` bootstraps etcd. The kubeconfig and talosconfig are written to `~/.kube/config` and `~/.talos/config` with mode 600. The apply waits up to 20 minutes for each node and 30 for the bootstrap and the kubeconfig; if one still times out, run `tofu plan` and `tofu apply` again, which picks up where it stopped. The talosconfig's endpoints are the nodes' own addresses, never the VIP, which depends on etcd and the API server (Talos's VIP guide).

### Part 6: Finish

Lock Bitwarden and clear the secrets from the shell:

```bash
bw lock
unset BW_SESSION TF_VAR_state_passphrase CLOUDFLARE_API_TOKEN TF_VAR_cloudflare_account_id TF_VAR_cloudflare_zone_id TF_VAR_operator_email TF_VAR_google_oauth_client_id TF_VAR_google_oauth_client_secret TF_VAR_slack_onprem_alerts_webhook_url
```

## Handing Cilium and Argo CD over to Argo CD

A fresh bootstrap (a rebuild, the disaster drill) applies with `-var bootstrap_inline_manifests=true`, so Talos installs Cilium, Argo CD and the root Application. Once Argo CD manages them (`russetleaf-gitops`, step 3.1), they are handed over by Talos's documented procedure, since `talosctl upgrade-k8s` would otherwise delete every object that has left the inline manifests:

1. Plan and apply with the default, `bootstrap_inline_manifests = false`, which removes the three inline manifests from the machine configs (it deletes nothing).
2. Save a dry run's output in memory; it holds the full content of the objects it would prune, Secrets included, so it is never printed:

    ```bash
    talosctl -n 10.10.0.13 -e 10.10.0.13 upgrade-k8s --to 1.36.8 --dry-run > /dev/shm/upgrade-k8s-dry-run.txt 2>&1
    grep -c '< Pruned' /dev/shm/upgrade-k8s-dry-run.txt
    ```

3. List, then make, the changes: the objects' entries in the inventory ConfigMap `kube-system/talos-bootstrap-manifests-inventory`, and their `config.k8s.io/owning-inventory` annotations, removed (`tools/talos_handover.py` in `russetleaf-gitops`, which reads only the dry run's `< Pruned` lines):

    ```bash
    python3 ~/GitHub/russetleaf-gitops/tools/talos_handover.py /dev/shm/upgrade-k8s-dry-run.txt
    python3 ~/GitHub/russetleaf-gitops/tools/talos_handover.py /dev/shm/upgrade-k8s-dry-run.txt --apply
    ```

4. Sync the `argocd`, `cilium` and `root` Applications, then run the dry run again: `grep -c '< Pruned'` prints `0`. If it lists a hook Job Argo CD recreated (such as `argocd-redis-secret-init`), run step 3 again on the new output. Then delete the output: `shred -u /dev/shm/upgrade-k8s-dry-run.txt`.
5. Verify that Talos leaves the handed-over objects alone: note the UIDs of Cilium's DaemonSets and Argo CD's Deployments (`kubectl -n kube-system get ds -o custom-columns=NAME:.metadata.name,UID:.metadata.uid` and the same for `-n argocd get deploy`), run a real `talosctl -n 10.10.0.13 -e 10.10.0.13 upgrade-k8s --to 1.36.8`, which reports no object `Pruned`, then restart one node (`talosctl -n 10.10.0.11 -e 10.10.0.11 reboot --wait`); the UIDs are unchanged, every Application is `Synced`, `talosctl -n 10.10.0.13 etcd members` lists three members, and a last dry run prunes nothing. Carried out on `rl-onprem` on 2026-12-16 (step 3.1 spec).

## Upgrading Talos

> [!IMPORTANT]
> The corrections from the verifier check of 2026-12-27 (the `talosctl` version, the client-side drain, the image check, the rollback) are applied; the changed text is re-checked before it is followed. The upgrade runbook `docs/runbooks/upgrade-talos-kubernetes.md` in `russetleaf-docs` (planned, step 7.8) replaces it.

`talos_version` in `locals.tf` is both the installer image's tag and the version the machine configs are generated for, and `talosctl` in `.mise.toml` is pinned to the same version. Renovate raises the two, with the `siderolabs/talos` provider, in one pull request (the `Talos` group in `renovate.json`) that never merges by itself. Applying the root module changes only the machine configs and the schematic: a node runs a new Talos version, or new kernel arguments from the schematic (with Secure Boot, the only place they can go), only once `talosctl upgrade` installs the new installer image on it. Sidero Labs' upgrade guide sets the order of versions: "the recommended upgrade path is to always upgrade to the latest patch release of all intermediate minor releases", since the configuration's migration "is only tested between adjacent minor releases" ([Upgrading Talos Linux](https://docs.siderolabs.com/talos/v1.15/configure-your-talos-cluster/lifecycle-management/upgrading-talos)). A Talos upgrade does not change the Kubernetes version; `talosctl upgrade-k8s` changes it separately, and only to a version in the new Talos version's [support matrix](https://docs.siderolabs.com/talos/v1.15/getting-started/support-matrix).

In a maintenance window ([ADR 1063](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1063-change-management/)), with the WireGuard tunnel up and the operator's talosconfig and kubeconfig:

1. Check that the cluster is healthy: three nodes `Ready` (`kubectl get nodes`), three etcd members with one leader (`talosctl -n 10.10.0.11,10.10.0.12,10.10.0.13 -e 10.10.0.12 etcd status`), and every Argo CD Application `Synced` and `Healthy`.
2. Take an etcd snapshot (the upgrades row of the Phase 1 plan's [operations table](https://docs.russetleaf.dev/phase-1-russetleaf-dev/plan/#ongoing-operations-after-the-build), until step 2.5's CronJob replaces it):

    ```bash
    install -d -m 700 ~/.local/state/russetleaf/etcd
    talosctl -n 10.10.0.11 etcd snapshot ~/.local/state/russetleaf/etcd/rl-onprem-etcd-$(date -u +%Y%m%dT%H%M%SZ).snapshot
    chmod 600 ~/.local/state/russetleaf/etcd/*.snapshot
    ```

3. Run Part 1 without its maintenance-mode check, then Part 3 and Part 4, on the branch with the new version. The plan changes the three `talos_machine_configuration_apply` resources (the installer image, and anything else the branch changes) and, when the schematic changed, `talos_image_factory_schematic.this`; it never replaces `talos_machine_secrets`. Apply it (Part 5): Talos applies the new machine configs without a reboot. Then save the installer image for the upgrade: `tofu output -raw installer_image > ~/.local/state/russetleaf/talos-installer-image.txt`.
4. Upgrade one node at a time, in the order `rl-onprem-cp02` (10.10.0.12), `rl-onprem-cp01` (10.10.0.11), then `rl-onprem-cp03` (10.10.0.13), with `talosctl` at the version the cluster runs, not the branch's new pin: "We recommend using the version that matches the current running version of the cluster" ([Upgrading Talos Linux, v1.14](https://docs.siderolabs.com/talos/v1.14/configure-your-talos-cluster/lifecycle-management/upgrading-talos)). `mise exec talosctl@<running version> --` selects it without changing `.mise.toml`. Talos "will refuse to upgrade a control plane node if that upgrade would cause a loss of quorum for etcd". Sidero Labs' v1.14 guide says the node "cordons itself in Kubernetes", but the `talosctl` 1.14 source drains from the client: `talosctl` itself cordons and drains the node through a kubeconfig it fetches from Talos (the talosconfig needs the `os:admin` role), the node installs the image in its other boot slot and restarts through the firmware, since with Secure Boot it does not use `kexec`, and `talosctl` makes the node schedulable again when it exits; if `talosctl` is interrupted, the node can stay cordoned, and `kubectl uncordon <node>` makes it schedulable again. Check first that the saved image is the Secure Boot installer, since an empty `--image` installs the vanilla installer:

    ```bash
    if grep -qE '^factory\.talos\.dev/metal-installer-secureboot/[0-9a-f]{64}:v[0-9.]+$' ~/.local/state/russetleaf/talos-installer-image.txt; then
      mise exec talosctl@1.14.8 -- talosctl -n 10.10.0.12 -e 10.10.0.12 upgrade --image "$(cat ~/.local/state/russetleaf/talos-installer-image.txt)" --wait
    else
      echo "INSTALLER IMAGE MISSING: not upgraded"
    fi
    ```

    Replace `1.14.8` with the version the nodes run (`talosctl version` shows it as `Tag`).

5. Before the next node, check it: `talosctl -n 10.10.0.12 -e 10.10.0.12 version` shows the new `Tag`; the node is `Ready` and not cordoned; etcd shows three members with one leader; `talosctl -n 10.10.0.12 -e 10.10.0.12 get securitystate` still shows `SECUREBOOT` `true`; the TPM is locked (`talosctl -n 10.10.0.12 -e 10.10.0.12 get pcrlockstatus` shows one resource, from v1.14.9 on, since the container runtime and the kubelet start only after it); the node's encrypted volumes are unlocked (`talosctl -n 10.10.0.12 -e 10.10.0.12 get volumestatus`, each `ready`); the VIP answers (`kubectl --server https://10.10.0.10:6443 get --raw /readyz`); Cilium's DaemonSet has three pods ready; MariaDB's two members replicate; and the site answers (`curl -sS -o /dev/null -w '%{http_code}\n' https://russetleaf.dev/` prints `200`).
6. If a node does not come back healthy, stop: roll it back with `talosctl -n <address> -e <address> rollback`, which updates the boot reference to the previous image and reboots the node (it returns at once, so wait for the node to go `NotReady` and come back `Ready`, and run `kubectl uncordon` on it if it shows `SchedulingDisabled`), and upgrade no other node until the cause is found. If etcd loses quorum, recover from the snapshot taken in step 2 (the runbook `docs/runbooks/etcd-recovery.md` in `russetleaf-docs`, planned).
7. Once all three run the new version, run `talosctl upgrade-k8s` only if the Kubernetes version also changes, after its dry run and the checks in [Handing Cilium and Argo CD over to Argo CD](#handing-cilium-and-argo-cd-over-to-argo-cd), and note the timings in the plan's decision log. kube-bench runs on each node after the upgrade once step 7.2 has added it.

The kernel arguments in the schematic turn on containerd's default AppArmor profile and turn SELinux off ([ADR 1015](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1015-process-allow-listing/)); after each node's upgrade, `talosctl -n <address> -e <address> read /proc/cmdline` shows `security=apparmor` and `selinux=0`.

## The kubelets' serving certificates

The kubelets' serving certificates are signed by the cluster's CA (`serverTLSBootstrap` in the `KubeletConfig` document, and the approver among the inline manifests), and the API server checks them against its accepted CAs with `--kubelet-certificate-authority` (CIS Kubernetes Benchmark 1.2.5), set in the `KubeAPIServerConfig` document to `/system/secrets/kubernetes/kube-apiserver/ca.crt`, the file Talos renders into the API server's read-only secrets folder. Without it, "the API server does not verify the kubelet's serving certificate, which makes the connection subject to man-in-the-middle attacks" ([Kubernetes: Communication between Nodes and the Control Plane](https://kubernetes.io/docs/concepts/architecture/control-plane-node-communication/)). A kubelet whose serving certificate request is not approved serves a self-signed certificate, and `kubectl logs`, `exec` and `port-forward` to its pods then fail, so before the flag is applied `kubectl top nodes` must show all three nodes (metrics-server verifies the same certificates against the same CA). Applying the change restarts each node's API server; it is applied to one node first (`-target='talos_machine_configuration_apply.node["rl-onprem-cp02"]'`) and checked through that node's own API server (`kubectl --server https://10.10.0.12:6443 logs` and `exec`) before the other two.

## The host firewall

Talos turns each `NetworkRuleConfig` into a drop of its ports from every source outside its subnets, whatever the default action, so each port is in exactly one rule, with every source allowed to reach it; a precondition refuses a port in two rules. The kubelet (10250) accepts only the nodes and pods, so its certificate is checked from the cluster (`kubectl top nodes`, with metrics-server verifying it), not from the workstation.

`firewall_default_action` is `block`. It was `accept` until every rule had been checked from the WireGuard subnet, between the nodes and from a pod, with pods' DNS lookups going to the router, `10.10.0.1` (spec 2.2). The switch was tried first in Talos's try mode, which rolls back on its own unless the config is applied again:

```bash
printf 'apiVersion: v1alpha1\nkind: NetworkDefaultActionConfig\ningress: block\n' > /dev/shm/fw-block.yaml
talosctl -n 10.10.0.11,10.10.0.12,10.10.0.13 patch machineconfig --mode=try --timeout=5m --patch @/dev/shm/fw-block.yaml
rm /dev/shm/fw-block.yaml
```

The checks are then run within the five minutes (`kubectl get nodes`, `talosctl etcd members`, a test pod's connections, DNS and the internet, `kubectl top nodes`, Hubble, `cilium-health status --probe`), and the default is changed here and applied. A new rule on a rebuilt cluster is checked the same way.

## Cloudflare

The tunnel, its routes, the DNS records, the Zero Trust organization, the one-time PIN login and the Access applications ([step 4.3 spec](https://docs.russetleaf.dev/specs/phase-1/4.3-gateway-and-tunnel/)). The organization and the token `rl-onprem-opentofu` are made by hand first ([Cloudflare Zero Trust setup guide](https://docs.russetleaf.dev/phase-1-russetleaf-dev/setup/cloudflare-zero-trust/)); the organization is then imported by the `import` block in `cloudflare.tf`.

### Check the records the tunnel replaces (read-only)

A `CNAME` cannot share a name with other address records, so before the first apply, list the zone's records for the four hostnames, in the terminal of Part 1 (the token goes only into the request's header):

```bash
for host in russetleaf.dev www.russetleaf.dev deploy.russetleaf.dev network.russetleaf.dev; do
  printf 'Authorization: Bearer %s\n' "${CLOUDFLARE_API_TOKEN}" \
    | curl -s "https://api.cloudflare.com/client/v4/zones/${TF_VAR_cloudflare_zone_id}/dns_records?name=${host}" --header @- \
    | jq -r 'if .success then (.result[] | [.name, .type, .content, (.proxied | tostring), (.comment // "")] | @tsv) else "refused: \(.errors)" end'
done
```

Expected: at `russetleaf.dev`, the Google Workspace `MX` and `TXT` records, and a proxied `CNAME` to `domain-placeholder.cloudflare-ui.com`, which Cloudflare adds when it registers a domain, to show its parking page; nothing for the other three names. Any other `A`, `AAAA` or `CNAME` listed is reported before going further, since what it serves decides how it is removed.

The placeholder serves nothing the project needs, but a `CNAME` cannot share its name, so it is deleted after the plan has been read and just before the apply, in the same terminal (the API's Delete DNS Record accepts the token's DNS Write); it deletes only that record, and only if it is listed once:

```bash
api="https://api.cloudflare.com/client/v4/zones/${TF_VAR_cloudflare_zone_id}/dns_records"
rec_id="$(printf 'Authorization: Bearer %s\n' "${CLOUDFLARE_API_TOKEN}" \
  | curl -s "${api}?name=russetleaf.dev&type=CNAME" --header @- \
  | jq -r '.result[] | select(.content == "domain-placeholder.cloudflare-ui.com") | .id')"
if [ "$(printf '%s' "${rec_id}" | wc -w)" -eq 1 ]; then
  printf 'Authorization: Bearer %s\n' "${CLOUDFLARE_API_TOKEN}" \
    | curl -s -X DELETE "${api}/${rec_id}" --header @- | jq '{success}'
else
  echo "Placeholder record not found exactly once: nothing deleted"
fi
unset api rec_id
```

Expected: `{ "success": true }`. Done on 2026-12-17.

### Plan and apply

Run Part 4 and Part 5 as for any change, and read the saved plan's text before deleting the placeholder and applying. The plan creates the tunnel, its configuration, four `CNAME` records, the identity provider, the policy and two Access applications (`1 to import, 10 to add, 1 to change, 0 to destroy` on 2026-12-17); imports the organization; and changes nothing in Talos. The policy's `include` may show only as `(sensitive value)`, since it holds the operator's address.

The import may also update the organization in place: settings not in `cloudflare.tf` go back to the provider's defaults (its `false` switches, and no session duration). Read that update in the plan: a change to `name` (the display name) is expected; a change to `auth_domain` means the team domain was not renamed, so stop; any other setting the dashboard holds and should keep is added to the resource first.

After the apply, check that the Google Workspace mail records still answer beside the new `CNAME` at the apex:

```bash
dig +short MX russetleaf.dev @1.1.1.1
dig +short TXT russetleaf.dev @1.1.1.1 | grep -c spf1
```

Expected: `10 smtp.google.com.`, then `1`.

### The tunnel token in the cluster

cloudflared reads the tunnel's token from the Secret `cloudflared-tunnel-token` in `cloudflared`, which Argo CD does not manage until External Secrets has its AWS store (step 4.2). After the apply, in the same terminal and before Part 6 clears the passphrase (`tofu output` reads the encrypted state), with the operator's kubeconfig, pipe it from the state into the cluster, so it never reaches a file or the screen:

```bash
kubectl create namespace cloudflared --dry-run=client -o yaml | kubectl apply -f -
tofu output -raw tunnel_token \
  | kubectl -n cloudflared create secret generic cloudflared-tunnel-token --from-file=token=/dev/stdin
kubectl -n cloudflared get secret cloudflared-tunnel-token -o jsonpath='{.data.token}' | wc -c
```

Expected: `namespace/cloudflared created` (or `configured`), `secret/cloudflared-tunnel-token created`, and a number above 100, the encoded token's length.

## The Google login method and the notifications

The OAuth client and the webhook are made by hand first (Cloudflare Zero Trust setup guide, Part 5; Slack and monitoring setup guide, Part 9), and Part 1 reads them from Bitwarden. After the apply:

- **Test the Google login method:** **Zero Trust → Integrations → Identity providers**, **Test** next to Google, in a private window, signing in as the Workspace account. The generic Google method needs no authorization link and reads no groups; the Workspace method (`google-apps`) it replaced failed to fetch group information (improvement I1-28).
- **The destination tests itself:** creating it makes Cloudflare post "Hello World! This is a test message sent from https://cloudflare.com…" to `#rl-onprem-alerts` (seen 2026-12-24, not documented); the dashboard has no other test for it.

## SES

The identity and its DKIM records take two applies on a new account, since the records' target, the DKIM signing zone of SES, is known only once the identity exists and the provider does not expose it: first `tofu plan -target=aws_sesv2_email_identity.russetleaf -out=onprem.tfplan` and its apply, then a check that `local.ses_dkim_signing_zone` in `ses.tf` matches `aws sesv2 get-email-identity --profile rl-onprem-readonly --region us-east-1 --email-identity russetleaf.dev --query DkimAttributes.SigningHostedZone --output text`, then a full plan and apply. SES searches for the records "for up to 72 hours"; on 2026-12-23 the domain verified within minutes (`VerifiedForSendingStatus` `true`).

A new account's SES is in the sandbox in each Region. Once the identity is verified, production access is requested in `us-east-1`, with the account's root email group, which AWS's decision is sent to, read from the Organization rather than typed:

```bash
acct="$(sed -nE 's/^aws_account_id *= *"([0-9]{12})".*/\1/p' onprem.auto.tfvars)"
email="$(aws organizations describe-account --profile rl-mgmt-readonly --account-id "${acct}" --query Account.Email --output text)"
aws sesv2 put-account-details --profile rl-onprem-admin --region us-east-1 --production-access-enabled --mail-type TRANSACTIONAL --website-url https://russetleaf.dev --contact-language EN --additional-contact-email-addresses "${email}"
aws sesv2 get-account --profile rl-onprem-admin --region us-east-1 --query '[ProductionAccessEnabled,Details.ReviewDetails.Status]' --output text
unset acct email
```

Expected: `False` and `PENDING` (separated by a tab), and later `True` and `GRANTED`; "The AWS Support team provides an initial response to your request within 96 hours." The account's suppression list for bounces and complaints is on by default.

## The control plane's metrics

Prometheus (step 4.4, [spec](https://docs.russetleaf.dev/specs/phase-1/4.4-monitoring/)) reads etcd's, the controller manager's and the scheduler's metrics through a Prometheus agent on each node's host network, which scrapes them on localhost, so all three stay bound to `127.0.0.1` (CIS Kubernetes Benchmark 1.3.7 and 1.4.2); node-exporter's and Cilium's (agent, operator, Envoy, Hubble) metrics are scraped on the nodes' addresses. `talos.tf` turns on etcd's metrics address on `127.0.0.1:2381`, turns off the scheduler's profiling in its configuration file (CIS 1.4.1; the scheduler ignores `--profiling=false` when it has one), and adds the firewall rule `rl-onprem-metrics` for 9100, 9962, 9963, 9964 and 9965 from the nodes and pods.

The scheduler restarts at once with the new configuration; etcd reads its arguments only when it starts (Talos does not restart it on a configuration change), so its metrics address takes effect when each node is rebooted, one at a time, after the apply. A wrong firewall rule could cut a node off, so the change is tried first in Talos's try mode, which rolls back on its own unless the config is applied again, then applied with OpenTofu. With the WireGuard tunnel up and the operator's talosconfig and kubeconfig, first check that the cluster is healthy (`kubectl get nodes` shows three nodes `Ready`; `talosctl -n 10.10.0.11,10.10.0.12,10.10.0.13 -e 10.10.0.12 etcd status` shows three members and one leader). Then run Part 1 without its maintenance-mode check, and Part 4, and read the saved plan before the try starts its ten minutes: it changes only the three machine configs, and adds the Access application, tunnel route and DNS record of `monitoring.russetleaf.dev`. Then:

```bash
cat > /dev/shm/metrics-patch.yaml <<'PATCH'
cluster:
  etcd:
    extraArgs:
      listen-metrics-urls: http://127.0.0.1:2381
---
apiVersion: v1alpha1
kind: KubeSchedulerConfig
config:
  enableProfiling: false
---
apiVersion: v1alpha1
kind: NetworkRuleConfig
name: rl-onprem-metrics
portSelector:
  ports: [9100, 9962, 9963, 9964, 9965]
  protocol: tcp
ingress:
  - subnet: 10.10.0.11/32
  - subnet: 10.10.0.12/32
  - subnet: 10.10.0.13/32
  - subnet: 10.244.0.0/16
PATCH
talosctl -n 10.10.0.11,10.10.0.12,10.10.0.13 patch machineconfig --mode=try --timeout=10m --patch @/dev/shm/metrics-patch.yaml
rm /dev/shm/metrics-patch.yaml
```

Within the ten minutes, check that the nodes, etcd and the schedulers are healthy:

```bash
kubectl get nodes
talosctl -n 10.10.0.11,10.10.0.12,10.10.0.13 -e 10.10.0.12 etcd status
kubectl -n kube-system get pods -l k8s-app=kube-scheduler -o wide
talosctl -n 10.10.0.11,10.10.0.12,10.10.0.13 -e 10.10.0.12 get schedulerconfigs -o yaml | grep -E '^node:|bind-address|enableProfiling'
```

Expected: three nodes `Ready`; three etcd members with one leader and no errors; three `kube-scheduler` pods `Running` and `1/1`; and for each node `--bind-address=127.0.0.1` and `enableProfiling: false` (Talos keeps two scheduler resources per node, the configuration and the final one with the arguments, so `node:` and `enableProfiling` lines appear twice per node). Anything else: let the try mode roll back, and delete the saved plan. Otherwise run Part 5 within the ten minutes, applying the saved plan, which makes the configuration permanent.

Then reboot the nodes one at a time, so etcd starts with its metrics address, checking etcd after each:

```bash
talosctl -n 10.10.0.11 -e 10.10.0.11 reboot --wait
kubectl wait --for=condition=Ready node/rl-onprem-cp01 --timeout=10m
talosctl -n 10.10.0.11,10.10.0.12,10.10.0.13 -e 10.10.0.12 etcd status
```

Expected: the reboot ends with `post check passed`, `node/rl-onprem-cp01 condition met`, and three members agreeing on one leader, with no errors. Repeat for 10.10.0.12 (`rl-onprem-cp02`, with `-e 10.10.0.13` on the status line) and then 10.10.0.13 (`rl-onprem-cp03`). Then check that the three components listen on loopback only:

```bash
talosctl -n 10.10.0.11,10.10.0.12,10.10.0.13 -e 10.10.0.12 netstat -l -t | grep -E 'NODE|:2381|:10257|:10259'
```

Expected: for each node, `127.0.0.1:2381`, `127.0.0.1:10257` and `127.0.0.1:10259` in `LISTEN`, and no other address on those ports. A node rebooted a minute earlier may not list 10257 and 10259 yet, until its controller manager and scheduler have started; run the line again. Prometheus's targets confirm the metrics once the agents run (step 4.4's acceptance tests).
