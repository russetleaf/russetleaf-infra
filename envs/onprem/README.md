# envs/onprem: the Talos cluster rl-onprem

The on-premises cluster `rl-onprem`: three Talos control-plane nodes behind the virtual IP `10.10.0.10`, Cilium, Argo CD and its root Application, and its Cloudflare Tunnel, DNS records and Access ([step 4.3](https://docs.russetleaf.dev/specs/phase-1/4.3-gateway-and-tunnel/); [Cloudflare](#cloudflare) below) ([Phase 1 step 2.2](https://docs.russetleaf.dev/phase-1-russetleaf-dev/plan/#step-22-talos-cluster-three-control-plane-nodes), [spec](https://docs.russetleaf.dev/specs/phase-1/2.2-talos-cluster/)). It is applied from the workstation over WireGuard, with no AWS profile, once the nodes have been prepared with the [Talos nodes setup guide](https://docs.russetleaf.dev/phase-1-russetleaf-dev/setup/talos-nodes/) and wait in maintenance mode.

## Files

- `versions.tf`: the OpenTofu and provider versions, and the state and plan encryption ([ADR 1054](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1054-opentofu-state-and-plan-encryption/)).
- `providers.tf`: the Talos, Helm and Cloudflare providers, with no settings (the Cloudflare provider reads its token from `CLOUDFLARE_API_TOKEN`), and the AWS provider for russetleaf-onprem with the profile `rl-onprem-admin`, plus an alias `staging` that tags `Env=staging`.
- `variables.tf`: the passphrase, the host firewall's default action, whether Cilium and Argo CD are inline manifests, where the kubeconfig and talosconfig are written, the Cloudflare account's ID, the operator's address for Access, and russetleaf-onprem's account ID.
- `onprem.auto.tfvars.example`: russetleaf-onprem's account ID, kept out of Git. Copy it to `onprem.auto.tfvars`, which Git ignores and OpenTofu loads by itself, and fill it in.
- `locals.tf`: the versions, the addresses and each node's interface and system disk.
- `image.tf`: the Image Factory schematic and the Secure Boot installer image.
- `manifests.tf`: the inline manifests, rendered from the charts, with Cilium's and Argo CD's values read from `russetleaf-gitops` at the commit `gitops_values_ref` in `locals.tf` names, the same files Argo CD applies (Renovate moves the commit forward): Cilium, Argo CD (with its ApplicationSet CRD replaced by one without a schema, since the chart's is about 1.5 MB, until step 3.1), the root Application, the kubelet serving-certificate approver and metrics-server.
- `talos.tf`: the machine secrets, one machine config per node, the apply, the bootstrap and the admin credentials.
- `cloudflare.tf`: the tunnel `rl-onprem` and its routes to Cilium's Gateway, with cloudflared checking the Access token on each admin hostname's route, the DNS records for the site and the admin hostnames, the Zero Trust organization (imported), the one-time PIN login, the Access policy `operator` and an Access application per admin hostname.
- `s3.tf`: the buckets (media, database backups, Loki's logs, Tempo's traces, the access-log bucket and staging's media), built by `modules/s3-bucket` ([step 2.3 spec](https://docs.russetleaf.dev/specs/phase-1/2.3-aws-and-cloudflare-resources/)).
- `kms.tf`: the database backups' key `alias/rl-onprem-db-backups`, which the account administers but only the backup, restore and staging users use.
- `iam.tf`: the cluster's scoped IAM users under `/rl-onprem-cluster/`, each in a group of its own holding its policy (the backup, restore and staging users limited to the backup bucket's `mariadb/` prefix), and the access keys of the jobs that use theirs.
- `secrets.tf`: the cluster's Secrets Manager entries, with External Secrets' key, the jobs' keys and the tunnel token written to them; four entries are set by hand from Bitwarden ([below](#the-values-set-by-hand-in-secrets-manager)).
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

Each node answers with `SECUREBOOT` `true`. Then point the Bitwarden CLI at the project's account and check whether this terminal already has an unlocked session (`bw unlock` sets `BW_SESSION`, which lasts in the terminal until Bitwarden is locked or the terminal closes):

```bash
export BITWARDENCLI_APPDATA_DIR="${HOME}/.config/Bitwarden CLI RussetLeaf"
[ "$(bw status | jq -r .status)" = unlocked ] && echo "Bitwarden unlocked" || echo "Bitwarden LOCKED"
```

Expected: `Bitwarden unlocked`, or `Bitwarden LOCKED`. Only when it prints `Bitwarden LOCKED`, unlock it with this command on its own, since it prompts: `bw unlock` asks for the **master password of the project's Bitwarden account**, which is kept from memory only, never in Bitwarden:

```bash
export BW_SESSION="$(bw unlock --raw)"
```

Expected: no output, and the status check above now prints `Bitwarden unlocked`.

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
tofu show -json onprem.tfplan > /dev/shm/onprem-plan.json
AWS_PROFILE=rl-onprem-admin python3 ../../tools/check_plan.py /dev/shm/onprem-plan.json; rm -f /dev/shm/onprem-plan.json
```

The plan is checked with `tools/check_plan.py` (every AWS resource tagged, only the allowed Regions, each policy through IAM Access Analyzer), as CI checks `envs/github`'s; its JSON holds sensitive values in clear, so it is written to memory, never shown, and deleted at once. Expected: `0 problem(s)`; any problem is fixed before the apply. A policy unknown until the apply (one that depends on a resource the same apply creates) counts as a problem unless its address is named with `--allow-unknown <address>`: it is then printed as `allowed unknown: <address> (check after apply)`, and the procedure checks the applied policy right after the apply (`get-key-policy` or `get-policy`, then Access Analyzer's `validate-policy`). Access Analyzer is called with the AWS CLI, which needs a profile of its own: the folder's `.envrc` gives one to OpenTofu only (`AWS_PROFILE=rl-onprem-admin` on the command).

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

### Access checked by cloudflared

Each admin hostname's route sets the origin parameter `access` (`required`, the team name `russetleaf`, and that hostname's Access application's audience tag, read from the application), so cloudflared refuses with 403 a request through the tunnel that carries no valid `Cf-Access-Jwt-Assertion` for that application: "Requires `cloudflared` to validate the Cloudflare Access JWT prior to proxying traffic to your origin" ([origin parameters](https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/configure-tunnels/cloudflared-parameters/origin-parameters/)). It checks only what comes through the tunnel; a pod, a host on the server network or a WireGuard client that reaches the gateway's Service or NodePort directly is not checked until step 6.3's network policies admit ingress to the gateway from cloudflared only. cloudflared fetches the keys it checks with from `russetleaf.cloudflareaccess.com` on port 443, which step 6.3's egress policy for cloudflared must allow ([tunnel with firewall](https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/configure-tunnels/tunnel-with-firewall/)).

### The tunnel token in the cluster

cloudflared reads the tunnel's token from the Secret `cloudflared-tunnel-token` in `cloudflared`. The apply also writes the token to the Secrets Manager entry `rl/onprem/cloudflared/tunnel-token` (`secrets.tf`), but nothing in the cluster reads that entry yet: the `ExternalSecret` that reads it ([`russetleaf-gitops` pull request #87](https://github.com/russetleaf/russetleaf-gitops/pull/87), improvement I1-106) is not merged. Until it is merged and synced, the operator writes the Secret by hand. After the apply, in the same terminal and before Part 6 clears the passphrase (`tofu output` reads the encrypted state), with the operator's kubeconfig, pipe it from the state into the cluster, so it never reaches a file or the screen:

```bash
kubectl create namespace cloudflared --dry-run=client -o yaml | kubectl apply -f -
tofu output -raw tunnel_token \
  | kubectl -n cloudflared create secret generic cloudflared-tunnel-token --from-file=token=/dev/stdin
kubectl -n cloudflared get secret cloudflared-tunnel-token -o jsonpath='{.data.token}' | wc -c
```

Expected: `namespace/cloudflared created` (or `configured`), `secret/cloudflared-tunnel-token created`, and a number above 100, the encoded token's length.

#### After `russetleaf-gitops` pull request #87 is applied

Once pull request #87 is merged and the `cloudflared` Application has synced, the `ExternalSecret` of the same name (`platform/cloudflared/base/externalsecret.yaml`) writes the Secret from the entry and refreshes it hourly, and it replaces the steps above: nothing is copied by hand, and a replaced tunnel reaches the cluster at the next refresh, or at once with the `force-sync` annotation, as the [credential leak runbook](https://docs.russetleaf.dev/runbooks/credential-leak/#the-tunnels-token) does. Whether the `ExternalSecret` takes over a Secret made by hand is rehearsed before that merge, under that pull request's "Before the merge". Then, with the WireGuard tunnel up and the operator's kubeconfig:

```bash
kubectl -n cloudflared get externalsecret cloudflared-tunnel-token
kubectl -n cloudflared get secret cloudflared-tunnel-token -o jsonpath='{.data.token}' | wc -c
```

Expected: `SecretSynced` and `READY` `True`, then a number above 100, the encoded token's length. The `STATUS` and `READY` columns come from the printer columns of the `ExternalSecret` resource definition that the installed External Secrets version ships, not from a documented output, so the operator's screen is the check: if the columns differ, the condition to look for is `Ready` `True` with the reason `SecretSynced`, in `kubectl -n cloudflared describe externalsecret cloudflared-tunnel-token`.

## The values set by hand in Secrets Manager

> **For the verifier:** this procedure is to be checked against the AWS CLI's and the Bitwarden CLI's documentation before it is handed to the operator ([`AGENTS.md`](https://github.com/russetleaf/russetleaf-docs/blob/main/AGENTS.md), "A script that changes a system is a procedure"). Verified once, on 2026-12-29, before "Creating the entries" was added; its findings were fixed afterwards, and neither those fixes nor "Creating the entries" have been verified again, so a second verifier run comes before the hand-off. The messages marked "seen on screen, not documented" are not in the vendors' documentation, so a screen that differs is followed and this section fixed to match.

Four entries in `secrets.tf` hold values that OpenTofu does not know, so the operator sets them from Bitwarden once the apply has created them, before the `russetleaf-gitops` change whose `ExternalSecret`s read them is merged (improvement I1-106). Each value is piped from Bitwarden into `aws secretsmanager put-secret-value --secret-string file:///dev/stdin`, so it never reaches a command line, a file or the screen. The same commands replace a value after a rotation or a leak; External Secrets brings it into the cluster within an hour.

A fifth entry set by hand, `rl/onprem/argo-rollouts/slack-bot-token` (Argo Rollouts' notifications, step 6.2), arrives with [`russetleaf-infra` pull request #169](https://github.com/russetleaf/russetleaf-infra/pull/169) and holds the same value, the item `Slack russetleaf - bot token`'s password. It is not yet in the table or the steps below: once #169 is merged, it is added to them beside `rl/onprem/argocd/slack-bot-token`, so that this section's steps check, set and test it with the other bot token entries.

| Entry | Bitwarden item and field | Read by |
|---|---|---|
| `rl/onprem/argocd/slack-bot-token` | `Slack russetleaf - bot token`, password | `argocd-notifications-secret` in `argocd` |
| `rl/onprem/monitoring/grafana-admin` | `rl-onprem - Grafana admin login`, username and password, as JSON `{"admin-user": ..., "admin-password": ...}` | `monitoring-grafana-admin` in `monitoring` |
| `rl/onprem/monitoring/heartbeat-url` | `Healthchecks.io russetleaf - rl-onprem alertmanager ping URL`, password | `monitoring-heartbeat-url` in `monitoring` |
| `rl/onprem/monitoring/slack-bot-token` | `Slack russetleaf - bot token`, password | `monitoring-slack-token` in `monitoring` |

The hand-off copies each block below on its own; a coding agent wraps every block that does not prompt in its output log when it hands it over. The Bitwarden CLI must already be signed in (`bw login`).

### Creating the entries

CI does not plan `envs/onprem`, so the change that adds the entries is planned and applied from the workstation, from `main` once it is merged. The plan reads the cluster's nodes, so the WireGuard tunnel must be up.

**Step 1. Check the state (read-only):** the clone's branch, the tunnel, the AWS session and the Bitwarden CLI:

```bash
git -C ~/GitHub/russetleaf-infra branch --show-current
git -C ~/GitHub/russetleaf-infra status --short | head -5
nmcli -t -f NAME connection show --active | grep -x rl-onprem-vpn || echo "WireGuard tunnel DOWN"
aws sts get-caller-identity --profile rl-onprem-admin --query Arn --output text 2>/dev/null || echo "AWS NOT signed in"
export BITWARDENCLI_APPDATA_DIR="${HOME}/.config/Bitwarden CLI RussetLeaf"
bw status | jq -r '"project vault: \(if ((.userEmail // "") | endswith("@russetleaf.dev")) then "yes" else "NO" end)", (if .status == "unlocked" then "Bitwarden unlocked" else "Bitwarden LOCKED" end)'
```

Expected: `main` and no changed files (if not, commit or set aside the work in that clone, then `git -C ~/GitHub/russetleaf-infra switch main` and `git -C ~/GitHub/russetleaf-infra pull`, and run this step again); `rl-onprem-vpn`, or `WireGuard tunnel DOWN` (then `nmcli connection up rl-onprem-vpn`, which prints `Connection successfully activated`); an ARN ending `:assumed-role/AWSReservedSSO_admin_<suffix>/<user>`, or `AWS NOT signed in` (then Step 2); `project vault: yes`, then `Bitwarden unlocked` or `Bitwarden LOCKED` (then Step 3). `project vault: NO`: stop, the CLI is signed in to another account.

**Step 2. Sign in to AWS** (only if Step 1 printed `AWS NOT signed in`), in a block of its own:

```bash
aws sso login --sso-session russetleaf
```

It opens the AWS access portal, `https://russetleaf.awsapps.com/start`, which asks, in the order it shows them, for the IAM Identity Center user's name and its password, both in the Bitwarden item `AWS Identity Center russetleaf - operator login`, then a touch of a YubiKey, its MFA device, and then, if it appears, an approval screen for a client whose name begins with `botocore-client-` (seen on screen, not documented), where the operator selects its allow button. The profile `rl-onprem-admin` is the account russetleaf-onprem with the permission set `admin`, which the AWS provider and the folder's `.envrc` use. Expected: `Successfully logged into Start URL: https://russetleaf.awsapps.com/start` (seen on screen, not documented).

**Step 3. Unlock Bitwarden** (only if Step 1 printed `Bitwarden LOCKED`). First set the CLI's data folder in the terminal, in a block of its own, not logged:

```bash
export BITWARDENCLI_APPDATA_DIR="${HOME}/.config/Bitwarden CLI RussetLeaf"
```

Then unlock, in a block of its own, not logged, since `bw unlock` asks `Master password:`: the Bitwarden master password of the project's account, typed from memory:

```bash
export BW_SESSION="$(bw unlock --raw)"
```

Expected: no output after the password, and the prompt returns.

**Step 4. Change to the folder,** on a line of its own, not logged, so that direnv loads its `.envrc` (the state passphrase, read from Secrets Manager with the AWS session) when the prompt returns:

```bash
cd ~/GitHub/russetleaf-infra/envs/onprem
```

Then load the variables the plan needs from Bitwarden, without showing them. The exports must last in the terminal, so this block is copied on its own and not logged; it prints only `Syncing complete.` (seen on screen, not documented):

```bash
export BITWARDENCLI_APPDATA_DIR="${HOME}/.config/Bitwarden CLI RussetLeaf"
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
```

**Step 5. Check the variables and initialize:**

```bash
for v in TF_VAR_state_passphrase CLOUDFLARE_API_TOKEN TF_VAR_cloudflare_account_id TF_VAR_cloudflare_zone_id TF_VAR_operator_email TF_VAR_google_oauth_client_id TF_VAR_google_oauth_client_secret TF_VAR_slack_onprem_alerts_webhook_url; do
  [ -n "${!v}" ] && echo "${v} set" || echo "${v} EMPTY"
done
ls onprem.auto.tfvars
tofu init
```

Expected: each of the eight names followed by `set` (`TF_VAR_state_passphrase EMPTY` means direnv did not load: the `.envrc` prints its own error, such as an expired AWS sign-in, after Step 4's `cd`; fix it and run Step 4 again); `onprem.auto.tfvars`; and `OpenTofu has been successfully initialized!`.

**Step 6. Plan,** save the plan as text for review, and check it with `tools/check_plan.py`, whose JSON input holds sensitive values in clear, so it is written to memory, never shown, and deleted at once; the AWS CLI that the tool calls for Access Analyzer needs the profile on the command, since `.envrc` gives one to OpenTofu only:

```bash
tofu plan -out=onprem.tfplan
tofu show -no-color onprem.tfplan > /dev/shm/onprem-plan.txt
tofu show -json onprem.tfplan > /dev/shm/onprem-plan.json
AWS_PROFILE=rl-onprem-admin python3 ../../tools/check_plan.py /dev/shm/onprem-plan.json; rm -f /dev/shm/onprem-plan.json
grep -E '^Plan:|will be created|will be updated|must be replaced|will be destroyed' /dev/shm/onprem-plan.txt
```

Expected: `0 problem(s)`; then `Plan: 3 to add, 0 to change, 0 to destroy.` and three `will be created` lines, each an instance of `aws_secretsmanager_secret.cluster`, with the keys `rl/onprem/monitoring/grafana-admin`, `rl/onprem/monitoring/heartbeat-url` and `rl/onprem/monitoring/slack-bot-token`, and nothing else. The reviewer reads `/dev/shm/onprem-plan.txt` before the apply, searching it for secrets first. Anything else in the plan (drift, or a change merged since): stop, and do not apply.

**Step 7. Apply the saved plan,** then delete it and the text:

```bash
tofu apply onprem.tfplan
rm -f onprem.tfplan /dev/shm/onprem-plan.txt
```

Expected: `Apply complete! Resources: 3 added, 0 changed, 0 destroyed.` The entries exist with no value yet; "Setting the values" below fills them, in the same terminal, and its last step locks Bitwarden. Then clear the plan's variables from the terminal, in a block of its own, not logged, since `unset` must act on the terminal itself:

```bash
unset TF_VAR_state_passphrase CLOUDFLARE_API_TOKEN TF_VAR_cloudflare_account_id TF_VAR_cloudflare_zone_id TF_VAR_operator_email TF_VAR_google_oauth_client_id TF_VAR_google_oauth_client_secret TF_VAR_slack_onprem_alerts_webhook_url
```

Expected: no output.

### Setting the values

No step here needs the WireGuard tunnel or the kubeconfig.

**Step 1. Check the state (read-only).** Whether the AWS session is current, the four entries exist and which already hold a value, and whether the Bitwarden CLI is unlocked:

```bash
p=(--profile rl-onprem-admin --region us-east-1)
aws sts get-caller-identity --profile rl-onprem-admin --query Arn --output text 2>/dev/null || echo "AWS NOT signed in"
for id in rl/onprem/argocd/slack-bot-token rl/onprem/monitoring/grafana-admin rl/onprem/monitoring/heartbeat-url rl/onprem/monitoring/slack-bot-token; do
  aws secretsmanager describe-secret "${p[@]}" --secret-id "${id}" \
    --query '[Name, length(keys(VersionIdsToStages || `{}`))]' --output text 2>&1 | head -1
done
export BITWARDENCLI_APPDATA_DIR="${HOME}/.config/Bitwarden CLI RussetLeaf"
bw status | jq -r '"project vault: \(if ((.userEmail // "") | endswith("@russetleaf.dev")) then "yes" else "NO" end)", (if .status == "unlocked" then "Bitwarden unlocked" else "Bitwarden LOCKED" end)'
```

Expected: an ARN ending `:assumed-role/AWSReservedSSO_admin_<suffix>/<user>` in russetleaf-onprem, or `AWS NOT signed in` (then Step 2); each of the four entries' names followed by a count of versions, `0` for an entry with no value yet and `1` or more for one that holds a value (record the count of `rl/onprem/argocd/slack-bot-token`: a value there confirms that Argo CD Notifications' entry was set before); then `project vault: yes` and `Bitwarden unlocked` or `Bitwarden LOCKED`. A `ResourceNotFoundException` for an entry means the apply that creates it has not run: stop, and run "Creating the entries" above first. `project vault: NO` means the CLI is signed in to another account: stop.

**Step 2. Sign in to AWS** (only if Step 1 printed `AWS NOT signed in`), in a block of its own:

```bash
aws sso login --sso-session russetleaf
```

It opens the AWS access portal, `https://russetleaf.awsapps.com/start`, which asks, in the order it shows them, for the IAM Identity Center user's name and its password, both in the Bitwarden item `AWS Identity Center russetleaf - operator login`, then a touch of a YubiKey, its MFA device, and then, if it appears, an approval screen for a client whose name begins with `botocore-client-` (seen on screen, not documented), where the operator selects its allow button. The profile `rl-onprem-admin` is the account russetleaf-onprem with the permission set `admin`. Expected: `Successfully logged into Start URL: https://russetleaf.awsapps.com/start` (seen on screen, not documented); then run Step 1 again, which shows the ARN.

**Step 3. Unlock Bitwarden** (only if Step 1 printed `Bitwarden LOCKED`). First set the CLI's data folder in the terminal, in a block of its own, not logged, since the variable must last for the unlock:

```bash
export BITWARDENCLI_APPDATA_DIR="${HOME}/.config/Bitwarden CLI RussetLeaf"
```

Expected: no output. Then unlock, in a block of its own, not logged, since `bw unlock` asks `Master password:`: the Bitwarden master password of the project's account, typed from memory. The session key goes straight into `BW_SESSION`, never to the screen:

```bash
export BW_SESSION="$(bw unlock --raw)"
```

Expected: the prompt `Master password:`, then no output, and the prompt returns.

**Step 4. Check the Bitwarden items (read-only),** each found once by its exact name with its fields filled, no value shown:

```bash
export BITWARDENCLI_APPDATA_DIR="${HOME}/.config/Bitwarden CLI RussetLeaf"
bw sync
for n in 'Slack russetleaf - bot token' 'Healthchecks.io russetleaf - rl-onprem alertmanager ping URL' 'rl-onprem - Grafana admin login'; do
  bw list items --search "${n}" | jq -r --arg n "${n}" '"\(length) search result(s) for \($n)", ([.[] | select(.name == $n)]
    | "\(length) item(s) named \($n): username \(if (.[0].login.username // "") == "" then "EMPTY" else "set" end), password \(if (.[0].login.password // "") == "" then "EMPTY" else "set" end)")'
done
```

Expected: `Syncing complete.` (seen on screen, not documented), then for each of the three items `1 search result(s) for` and `1 item(s) named`, each with `password set`, and `rl-onprem - Grafana admin login` with `username set` too (the bot token's and the ping URL's username may be `EMPTY`). Any other count, or `password EMPTY`: stop. A search that finds more than one item (for example a retired copy) is cleared up in Bitwarden before going on, since `bw get` in the next steps refuses a search with more than one result.

**Step 5. Set the four values,** piped from Bitwarden:

```bash
export BITWARDENCLI_APPDATA_DIR="${HOME}/.config/Bitwarden CLI RussetLeaf"
p=(--profile rl-onprem-admin --region us-east-1)
put() { aws secretsmanager put-secret-value "${p[@]}" --secret-id "$1" --secret-string file:///dev/stdin --query Name --output text; }
v="$(bw get password 'Slack russetleaf - bot token')" && [ -n "${v}" ] \
  && printf '%s' "${v}" | put rl/onprem/argocd/slack-bot-token \
  && printf '%s' "${v}" | put rl/onprem/monitoring/slack-bot-token \
  || echo "Bot token NOT saved"
v="$(bw get password 'Healthchecks.io russetleaf - rl-onprem alertmanager ping URL')" && [ -n "${v}" ] \
  && printf '%s' "${v}" | put rl/onprem/monitoring/heartbeat-url \
  || echo "Heartbeat URL NOT saved"
v="$(bw get item 'rl-onprem - Grafana admin login')" \
  && jq -e '(.login.username // "") != "" and (.login.password // "") != ""' <<<"${v}" >/dev/null \
  && jq -cj '{"admin-user": .login.username, "admin-password": .login.password}' <<<"${v}" | put rl/onprem/monitoring/grafana-admin \
  || echo "Grafana admin NOT saved"
unset v p
unset -f put
```

Expected: `rl/onprem/argocd/slack-bot-token`, `rl/onprem/monitoring/slack-bot-token`, `rl/onprem/monitoring/heartbeat-url` and `rl/onprem/monitoring/grafana-admin`, one per line, and no `NOT saved` line. Each `put-secret-value` adds a version labeled `AWSCURRENT`, and the one before becomes `AWSPREVIOUS`.

**Step 6. Check that each entry matches its Bitwarden item,** byte for byte, no value shown:

```bash
export BITWARDENCLI_APPDATA_DIR="${HOME}/.config/Bitwarden CLI RussetLeaf"
p=(--profile rl-onprem-admin --region us-east-1)
get() { aws secretsmanager get-secret-value "${p[@]}" --secret-id "$1" --query SecretString --output text; }
for id in rl/onprem/argocd/slack-bot-token rl/onprem/monitoring/slack-bot-token; do
  cmp -s <(get "${id}") <(bw get password 'Slack russetleaf - bot token'; echo) && echo "${id}: match" || echo "${id}: DIFFERENT"
done
cmp -s <(get rl/onprem/monitoring/heartbeat-url) <(bw get password 'Healthchecks.io russetleaf - rl-onprem alertmanager ping URL'; echo) \
  && echo "rl/onprem/monitoring/heartbeat-url: match" || echo "rl/onprem/monitoring/heartbeat-url: DIFFERENT"
cmp -s <(get rl/onprem/monitoring/grafana-admin | jq -cS .) \
  <(bw get item 'rl-onprem - Grafana admin login' | jq -cS '{"admin-user": .login.username, "admin-password": .login.password}') \
  && echo "rl/onprem/monitoring/grafana-admin: match" || echo "rl/onprem/monitoring/grafana-admin: DIFFERENT"
unset p
unset -f get
```

Expected: `match` for each of the four entries (`--output text` ends the value with a newline, which the `echo` after each Bitwarden value matches). The newline assumption fails safe: if a value ever came back without it, or with a different ending, the two sides would differ and the step would show `DIFFERENT`, a false alarm, never a false `match`. `DIFFERENT` for an entry: run Step 5 again for it, then this step.

**Step 7. Check that the values work,** each read from its Secrets Manager entry the way External Secrets reads it, and sent through standard input, never on a command line or the screen: the bot token to Slack's [`auth.test`](https://api.slack.com/methods/auth.test) in an `Authorization` header (`curl --header @-`), and the ping URL as a request to healthchecks.io (`curl -K -`, the URL in a curl configuration read from standard input). The request is a real success signal, not a dry run: healthchecks.io's [pinging API](https://healthchecks.io/docs/http_api/#success-uuid) documents that it "Signals to Healthchecks.io that the job has been completed successfully (or a continuously running process is still running and healthy)", so it counts as one ping of the check `rl-onprem alertmanager`, harmless since Alertmanager pings it every minute. The status code alone does not prove the URL is right: for a UUID it does not know, healthchecks.io answers `200 OK (not found)`, "Could not find a check with the specified UUID", with the body `OK (not found)`, and a rate-limited ping is also a `200`, so the step prints the body as well as the code, and only the body `OK` counts:

```bash
p=(--profile rl-onprem-admin --region us-east-1)
get() { aws secretsmanager get-secret-value "${p[@]}" --secret-id "$1" --query SecretString --output text; }
for id in rl/onprem/argocd/slack-bot-token rl/onprem/monitoring/slack-bot-token; do
  t="$(get "${id}")" && [ -n "${t}" ] \
    && printf 'Authorization: Bearer %s\n' "${t}" \
    | curl -s -X POST https://slack.com/api/auth.test --header @- | jq -c --arg id "${id}" '{entry: $id, ok, error}' \
    || echo "${id}: NOT read"
done
u="$(get rl/onprem/monitoring/heartbeat-url)" && [ -n "${u}" ] \
  && printf 'url = "%s"\n' "${u}" | curl -s -w ' (HTTP %{http_code})\n' -K - | sed 's/^/Heartbeat URL: /' \
  || echo "Heartbeat URL: NOT read"
unset p t u id
unset -f get
```

Expected: one line for each of the two bot token entries, naming the entry, with `ok` `true` and `error` `null`; then `Heartbeat URL: OK (HTTP 200)`, exactly, the body `OK` before the code. If a value fails:

- **The bot token** (`ok` `false`; Slack documents `invalid_auth` and `account_inactive` among its errors): the token in Bitwarden no longer works, so the app is installed again for a new one. At `https://api.slack.com/apps`, signed in to the workspace as the operator, select `russetleaf-bot`, reinstall it to the workspace from **Install App**, and copy the new bot token (it starts with `xoxb-`). In the Bitwarden desktop app, with the project's account active, open the item `Slack russetleaf - bot token`, select **Edit**, paste the token into **Password** and select **Save**; the old token moves to the item's **Password history**. Then add the bot to every channel again (`#rl-costs`, `#rl-critical`, `#rl-deploys`, `#rl-mlops`, `#rl-onprem-alerts`, `#rl-onprem-staging`, `#rl-security`): in each one, select the channel name in the header, open the **Agents & apps** tab, select **Add Agent or App** (or **Add more**, when the channel already has an app), then **Add** next to `russetleaf-bot` (the three buttons seen on screen, not documented). Then run Steps 4 to 7 of this section again, which put the new token in both entries and check it. Once [`russetleaf-infra` pull request #169](https://github.com/russetleaf/russetleaf-infra/pull/169) is merged, the rotation also covers its entry `rl/onprem/argo-rollouts/slack-bot-token`, which holds the same token: until the steps include it, put the new token in it and check it as Steps 5 to 7 do for `rl/onprem/argocd/slack-bot-token`, with that entry's name.
- **The ping URL** (`Heartbeat URL: OK (not found) (HTTP 200)`: no check answers to that UUID): the check was deleted, so it is made again. Sign in at `https://healthchecks.io/accounts/login/` with the Workspace address and the account password from the Bitwarden item `Healthchecks.io russetleaf - operator login`, then a YubiKey touch. Select **Add Check**; on the new check's page, next to its name select **(edit…)**, set **Name** to `rl-onprem alertmanager`, leave **Slug**, **Tags** and **Description** empty, and select **Save**; under **Schedule**, select **Change Schedule…**, keep the **Simple** schedule, set **Period** to `1` **minutes** and **Grace Time** to `5` **minutes**, and select **Save**; under **Notification Methods**, leave the Slack integration to `#rl-critical` **ON** and select **ON** next to any other method to turn it **OFF**. Copy the URL under **How To Ping** (`https://hc-ping.com/<UUID>`); in the Bitwarden desktop app, open the item `Healthchecks.io russetleaf - rl-onprem alertmanager ping URL`, select **Edit**, paste it into **Password** and select **Save**, then clear the clipboard. Then run Steps 4 to 7 of this section again; the check shows **new** until its first ping.
- **`OK (rate limited)`:** healthchecks.io ignored the ping because the check had more than five in a minute ("Please do not ping a single check more than 5 times per minute"); run this step again after a minute.
- **`NOT read`, `HTTP 400` or any other output:** the entry could not be read, it does not hold a ping URL (`400 invalid url format`), or healthchecks.io could not be reached; run Step 6 again, and once it shows `match`, run this step again after a minute.

Grafana's admin password works only once Grafana reads it, so it is checked by signing in once the `russetleaf-gitops` change has synced, as the [credential leak runbook](https://docs.russetleaf.dev/runbooks/credential-leak/#grafana-admin-password)'s Grafana admin password fix, step 3, checks it: at `https://monitoring.russetleaf.dev`, Cloudflare Access's one-time PIN, then the user name `admin` and the password from the item `rl-onprem - Grafana admin login`.

**Step 8. Lock Bitwarden:**

```bash
export BITWARDENCLI_APPDATA_DIR="${HOME}/.config/Bitwarden CLI RussetLeaf"
bw lock
```

Expected: `Your vault is locked.` (seen on screen, not documented). Then clear the session key from the terminal, in a block of its own, not logged, since `unset` must act on the terminal itself:

```bash
unset BW_SESSION
```

Expected: no output.

Once the `russetleaf-gitops` change is merged and synced, its `bootstrap/onprem/README.md` ("The secrets from Secrets Manager") checks that the five `ExternalSecret`s are `SecretSynced`.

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
