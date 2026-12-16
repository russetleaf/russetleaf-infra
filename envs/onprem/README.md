# envs/onprem: the Talos cluster rl-onprem

The on-premises cluster `rl-onprem`: three Talos control-plane nodes behind the virtual IP `10.10.0.10`, Cilium, Argo CD and its root Application ([Phase 1 step 2.2](https://docs.russetleaf.dev/phase-1-russetleaf-dev/plan/#step-22-talos-cluster-three-control-plane-nodes), [spec](https://docs.russetleaf.dev/specs/phase-1/2.2-talos-cluster/)). It is applied from the workstation over WireGuard, with no AWS profile, once the nodes have been prepared with the [Talos nodes setup guide](https://docs.russetleaf.dev/phase-1-russetleaf-dev/setup/talos-nodes/) and wait in maintenance mode.

## Files

- `versions.tf`: the OpenTofu and provider versions, and the state and plan encryption ([ADR 1054](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1054-opentofu-state-and-plan-encryption/)).
- `providers.tf`: the Talos and Helm providers, with no settings.
- `variables.tf`: the passphrase, the host firewall's default action, whether Cilium and Argo CD are inline manifests, and where the kubeconfig and talosconfig are written.
- `locals.tf`: the versions, the addresses and each node's interface and system disk.
- `image.tf`: the Image Factory schematic and the Secure Boot installer image.
- `manifests.tf`: the inline manifests, rendered from the charts, with Cilium's and Argo CD's values read from `russetleaf-gitops` at the commit `gitops_values_ref` in `locals.tf` names, the same files Argo CD applies (Renovate moves the commit forward): Cilium, Argo CD (with its ApplicationSet CRD replaced by one without a schema, since the chart's is about 1.5 MB, until step 3.1), the root Application, the kubelet serving-certificate approver and metrics-server.
- `talos.tf`: the machine secrets, one machine config per node, the apply, the bootstrap and the admin credentials.
- `outputs.tf`: the schematic, the installer image and the rendered machine configs.

## State

The state is **local** and encrypted until step 2.1 moves it to the S3 backend: `terraform.tfstate` in this folder, ignored by Git, with the same passphrase as `envs/org`. It holds the cluster's CA keys. The machine secrets are generated with `talosctl`, stored in Bitwarden as `rl-onprem - Talos secrets bundle, part <n> of <total>` (a Bitwarden note holds at most 10,000 encrypted characters, and the bundle is about 9,000 plain ones), and imported, so that Bitwarden holds the bundle itself. If the state is lost, the bundle is imported again (Part 2, from the step that reads it back).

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

Then the passphrase, without showing it:

```bash
bw sync
export TF_VAR_state_passphrase="$(bw get password 'OpenTofu russetleaf - state passphrase')"
tofu init
```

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
talosctl gen secrets --talos-version v1.14.8 -o "${bundle_dir}/secrets.yaml"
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
```

The plan creates one `talos_machine_configuration_apply` per node, the bootstrap, the kubeconfig and the two credential files, and never replaces `talos_machine_secrets`.

### Part 5: Apply

```bash
tofu apply onprem.tfplan
rm onprem.tfplan
```

Each node installs Talos on its system disk from the Secure Boot installer image, restarts from the disk, and joins; `rl-onprem-cp03` bootstraps etcd. The kubeconfig and talosconfig are written to `~/.kube/config` and `~/.talos/config` with mode 600. The apply waits up to 20 minutes for each node and 30 for the bootstrap and the kubeconfig; if one still times out, run `tofu plan` and `tofu apply` again, which picks up where it stopped. The talosconfig's endpoints are the nodes' own addresses, never the VIP, which depends on etcd and the API server (Talos's VIP guide).

### Part 6: Finish

Lock Bitwarden and clear the passphrase from the shell:

```bash
bw lock
unset BW_SESSION TF_VAR_state_passphrase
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

## The host firewall

Talos turns each `NetworkRuleConfig` into a drop of its ports from every source outside its subnets, whatever the default action, so each port is in exactly one rule, with every source allowed to reach it; a precondition refuses a port in two rules. The kubelet (10250) accepts only the nodes and pods, so its certificate is checked from the cluster (`kubectl top nodes`, with metrics-server verifying it), not from the workstation.

`firewall_default_action` is `block`. It was `accept` until every rule had been checked from the WireGuard subnet, between the nodes and from a pod, with pods' DNS lookups going to the router, `10.10.0.1` (spec 2.2). The switch was tried first in Talos's try mode, which rolls back on its own unless the config is applied again:

```bash
printf 'apiVersion: v1alpha1\nkind: NetworkDefaultActionConfig\ningress: block\n' > /dev/shm/fw-block.yaml
talosctl -n 10.10.0.11,10.10.0.12,10.10.0.13 patch machineconfig --mode=try --timeout=5m --patch @/dev/shm/fw-block.yaml
rm /dev/shm/fw-block.yaml
```

The checks are then run within the five minutes (`kubectl get nodes`, `talosctl etcd members`, a test pod's connections, DNS and the internet, `kubectl top nodes`, Hubble, `cilium-health status --probe`), and the default is changed here and applied. A new rule on a rebuilt cluster is checked the same way.
