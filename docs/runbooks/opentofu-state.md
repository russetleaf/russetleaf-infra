# Runbook: OpenTofu state

**Note:** the commands in this runbook come from OpenTofu's and AWS's documentation, checked on the dates in [References](#references). Run them from the workstation, in the root module's folder (direnv loads its backend settings and the state passphrase), or for `envs/github` in a pull request, since its state is changed only by CI.

## Summary

Every root module (`bootstrap/`, `envs/github`, `envs/onprem`, `envs/org`, `envs/security`) keeps its state in the S3 bucket `rl-org-opentofu-state-967fm1k3` in russetleaf-shared-services, under `<root>/terraform.tfstate`, with a lock object next to it (`<root>/terraform.tfstate.tflock`, `use_lockfile`), encrypted by OpenTofu with the state passphrase ([ADR 1054](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1054-opentofu-state-and-plan-encryption/)). The bucket is versioned: an old version is kept 90 days. This runbook covers four cases: a lock left behind, drift, restoring an earlier version, and rotating the passphrase.

## Symptoms

- A plan or apply stops with `Error acquiring the state lock`, naming the lock's ID, who took it and when.
- The weekly `opentofu-drift` run fails and posts to `#rl-security`, or a local plan shows changes nobody made in code.
- A plan shows resources being created that exist, or destroyed that are wanted: the state was damaged or replaced.
- The passphrase is due for its yearly rotation, or may have leaked.

## Impact

While a lock is held, nothing can plan or apply that root module. Drift means the code no longer describes what runs. A damaged state can make the next apply destroy or duplicate resources, so nothing is applied until it is restored.

## Part 1: A lock left behind

A lock is left when a run was interrupted (a cancelled CI job, a closed terminal). Releasing a lock that a running apply holds can corrupt the state, so first make sure nothing is running.

1. **Read the lock's details** from the error: its `ID`, `Who` and `Created`.
2. **Check nothing is running:** no `opentofu-apply` or `opentofu-drift` run in progress (`gh run list -R russetleaf/russetleaf-infra --status in_progress`), and no `tofu` process in any terminal on the workstation (`pgrep -a tofu`). If one is, wait for it to end; its lock goes with it.
3. **Release it,** in the root module's folder, with the ID from the error:

    ```bash
    tofu force-unlock <lock ID>
    ```

    OpenTofu asks to confirm; answer `yes`. Then run the plan again. In CI, re-run the failed job instead of forcing the lock from the workstation, unless the error repeats.

## Part 2: Drift

1. **See what differs:** the drift run's log (the plan's changes), or a local `tofu plan`.
2. **Decide which side is right:** if the change by hand was wanted, write it into the code and merge it through a pull request, whose plan then shows no change; if it was not, apply the code (in a pull request for `envs/github`, whose apply puts the setting back; locally for the other roots).
3. **Record** a change by hand that was not an emergency as an incident thread in `#rl-critical`, since changes are made in code ([ADR 1063](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1063-change-management/)).

## Part 3: Restore an earlier state version

Restore into a scratch copy first, never over the live state, and apply nothing until the restored copy plans cleanly.

1. **List the versions** of the root module's state (signed in with `rl-shared-admin`):

    ```bash
    aws s3api list-object-versions --profile rl-shared-admin \
      --bucket rl-org-opentofu-state-967fm1k3 --prefix envs/<root>/terraform.tfstate \
      --query 'Versions[].[VersionId,LastModified,IsLatest]' --output table
    ```

2. **Copy the chosen version to a scratch key** in the same bucket:

    ```bash
    aws s3api copy-object --profile rl-shared-admin \
      --bucket rl-org-opentofu-state-967fm1k3 \
      --copy-source 'rl-org-opentofu-state-967fm1k3/envs/<root>/terraform.tfstate?versionId=<version ID>' \
      --key scratch/<root>/terraform.tfstate \
      --server-side-encryption aws:kms --ssekms-key-id alias/rl-org-opentofu-state
    ```

3. **Plan against the scratch copy:** in a copy of the root module's folder, set the backend's key to `scratch/<root>/terraform.tfstate` (`tofu init -reconfigure -backend-config=key=scratch/<root>/terraform.tfstate`) and run `tofu plan`. It must show only the changes expected since that version.
4. **Make it live** only then: copy the same version over `envs/<root>/terraform.tfstate` (step 2 with that key), run `tofu plan` in the real folder, and delete the scratch key (`aws s3api delete-object … --key scratch/<root>/terraform.tfstate`).

If the bucket itself is lost, the Backup account's copy is used ([disaster recovery plan](https://docs.russetleaf.dev/phase-1-russetleaf-dev/disaster-recovery/), from step 2.5), opened with the passphrase from the break-glass kit's vault export.

## Part 4: Rotate the state passphrase

Yearly, and at once if it may have leaked ([ADR 1054](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1054-opentofu-state-and-plan-encryption/), [ADR 1061](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1061-credential-rotation/)):

1. **Generate the new passphrase** in Bitwarden (the account sign-in guide's table) and save it in a new version of the item `OpenTofu russetleaf - state passphrase`; check the item.
2. **In every root module,** add the new key as the primary `key_provider "pbkdf2" "v2"` with the old one, `v1`, as `fallback` (the old passphrase from a second variable), and run `tofu apply -refresh-only`: each state is read with the old key and written with the new one.
3. **Put the new passphrase in Secrets Manager** (`rl/org/opentofu/state-passphrase`), confirm every root module plans with it alone, then remove `v1` from the code.
4. **Keep the old passphrase** in the break-glass kit's vault export for 12 months, until the last state copy made with it has expired.

## References

- OpenTofu: ["Command: force-unlock"](https://opentofu.org/docs/cli/commands/force-unlock/), ["State locking"](https://opentofu.org/docs/language/state/locking/), ["Backend type: s3"](https://opentofu.org/docs/language/settings/backends/s3/) and ["State and plan encryption"](https://opentofu.org/docs/language/state/encryption/), checked 2026-12-25
- AWS CLI: ["list-object-versions"](https://docs.aws.amazon.com/cli/latest/reference/s3api/list-object-versions.html) and ["copy-object"](https://docs.aws.amazon.com/cli/latest/reference/s3api/copy-object.html), checked 2026-12-25
