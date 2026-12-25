# Runbook: OpenTofu state

**Note:** the commands in this runbook come from OpenTofu's and AWS's documentation, and where a page is silent from OpenTofu's source, checked on the dates in [References](#references); its first rehearsal is recorded in the [runbook index](https://docs.russetleaf.dev/runbooks/). Run them from the workstation in the root module's folder, where direnv loads its backend settings and the state passphrase, except for `envs/github`, whose state CI alone changes.

## Summary

Every root module keeps its state in the S3 bucket `rl-org-opentofu-state-967fm1k3` in russetleaf-shared-services, with a lock object next to it while a run holds it (`use_lockfile`; the object's name ends in `.tflock`), encrypted by OpenTofu with the state passphrase ([ADR 1054](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1054-opentofu-state-and-plan-encryption/)). The state keys are:

| Root module | State key |
|---|---|
| `bootstrap/` | `bootstrap/terraform.tfstate` |
| `envs/github` | `envs/github/terraform.tfstate` |
| `envs/onprem` | `envs/onprem/terraform.tfstate` |
| `envs/org` | `envs/org/terraform.tfstate` |
| `envs/security` | `envs/security/terraform.tfstate` |

The bucket is versioned, and an old version is kept 90 days. This runbook covers a lock left behind, drift, and restoring an earlier version. Rotating the passphrase is [improvement I1-32](https://docs.russetleaf.dev/phase-1-russetleaf-dev/improvements/) until its procedure is written (see Part 4).

## Symptoms

- A plan or apply stops with `Error acquiring the state lock`, followed by the lock's `ID`, `Path`, `Operation`, `Who` and `Created`.
- The weekly `opentofu-drift` run fails and posts to `#rl-security`, or a local plan shows changes nobody made in code.
- A plan shows resources being created that exist, or destroyed that are wanted: the state was damaged or replaced.

## Impact

While a lock is held, nothing can plan or apply that root module. Drift means the code no longer describes what runs. A damaged state can make the next apply destroy or duplicate resources, so nothing is applied until it is restored.

## Before starting

In a terminal, check the branch and the AWS sign-in; sign in if the second command fails:

```bash
git -C ~/GitHub/russetleaf-infra branch --show-current
aws sts get-caller-identity --profile rl-shared-admin --query Arn --output text
```

Expected: `main` (or the branch being worked on), then an ARN with `AWSReservedSSO_admin_`. To sign in, `aws sso login --sso-session russetleaf` opens the AWS access portal (its address is in the Bitwarden item `AWS Identity Center russetleaf - operator login`), as the Identity Center user in that item; the profile `rl-shared-admin` is russetleaf-shared-services with the `admin` permission set.

## Part 1: A lock left behind

A lock is left when a run was interrupted (a cancelled CI job, a closed terminal). Releasing a lock that a running plan or apply holds can corrupt the state, so first make sure nothing is running.

1. **Read the lock's details** from the error: its `ID`, and its `Path`, which must be the state key of the root module being run.
2. **Check that nothing is running:** no workflow run in progress in `russetleaf-infra` (pull-request plans take the lock too), and no `tofu` process on the workstation:

    ```bash
    gh run list -R russetleaf/russetleaf-infra --status in_progress
    pgrep -a tofu
    ```

    Expected: no runs, and no `tofu` lines. If one is running, wait for it to end; its lock goes with it.
3. **Release it,** in the root module's folder, with the ID from the error, without `-force`, so OpenTofu's confirmation stays as a check:

    ```bash
    tofu force-unlock <lock ID>
    ```

    OpenTofu asks "Do you really want to force-unlock?"; answer `yes`. Expected: a message that the state was unlocked. With a wrong ID, it refuses ("lock id … does not match existing lock"). For `envs/github`, re-run the failed CI job instead, and release the lock from the workstation only if the error repeats. Then run the plan again.

## Part 2: Drift

1. **See what differs:** the drift run's log, or a local `tofu plan -no-color` in the root module's folder.
2. **Decide which side is right:** if the change by hand was wanted, write it into the code and merge it through a pull request, whose plan then shows no change; if it was not, apply the code (for `envs/github`, a pull request whose apply puts the setting back; for the other roots, locally).
3. **Record** a change by hand that was not an emergency as an incident thread in `#rl-critical`, since changes are made in code ([ADR 1063](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1063-change-management/)).

## Part 3: Restore an earlier state version

Restore into a scratch copy first, never over the live state, and apply nothing until the restored copy plans as expected. In the commands, `<state key>` is the root module's key from the table above.

1. **List the state's versions,** without the lock object's:

    ```bash
    aws s3api list-object-versions --profile rl-shared-admin --region us-east-1 \
      --bucket rl-org-opentofu-state-967fm1k3 --prefix '<state key>' \
      --query 'Versions[?Key==`<state key>`].[VersionId,LastModified,IsLatest,Size]' --output table
    ```

    Expected: one row per version, the newest with `True`. Choose the version to restore by its time.
2. **Copy that version to a scratch key** in the same bucket (it takes the bucket's default encryption, the state key):

    ```bash
    aws s3api copy-object --profile rl-shared-admin --region us-east-1 \
      --bucket rl-org-opentofu-state-967fm1k3 \
      --copy-source 'rl-org-opentofu-state-967fm1k3/<state key>?versionId=<version ID>' \
      --key 'scratch/<state key>' --query VersionId --output text
    ```

    Expected: the new object's version ID.
3. **Plan against the scratch copy,** in a copy of the root module's folder (the copy includes `backend.hcl`, which Git ignores, and not `.terraform/`), approved for direnv:

    ```bash
    cp -r ~/GitHub/russetleaf-infra/<root> /tmp/restore-check && rm -rf /tmp/restore-check/.terraform
    cd /tmp/restore-check && direnv allow .
    ```

    Then, once direnv has loaded, with anything else the root module's README sets before a plan (for `envs/org`, `export AWS_PROFILE=rl-mgmt-admin`, which its provider uses; for `envs/security`, its `-var-file`):

    ```bash
    tofu init -reconfigure -backend-config=key='scratch/<state key>'
    tofu plan -no-color
    ```

    Expected: `OpenTofu has been successfully initialized!` with no question about migrating state (`-reconfigure` "disregards any existing configuration, preventing migration of any existing state"), then a plan showing only the changes expected since that version. OpenTofu's encryption does not tie the state to its key in the bucket, so the copy decrypts with the same passphrase.
4. **Make it live,** only then: repeat Part 1's check that nothing is running, copy the same version over the live key (step 2's command with `--key '<state key>'`), and run `tofu plan` in the real folder (for `envs/github`, in a pull request). Then remove the scratch copy and the folder:

    ```bash
    aws s3api delete-object --profile rl-shared-admin --region us-east-1 \
      --bucket rl-org-opentofu-state-967fm1k3 --key 'scratch/<state key>'
    cd ~ && rm -rf /tmp/restore-check
    ```

    On a versioned bucket the delete adds a delete marker; the scratch version expires with the other old versions after 90 days.

If the bucket itself is lost, the Backup account's copy is used ([disaster recovery plan](https://docs.russetleaf.dev/phase-1-russetleaf-dev/disaster-recovery/), from step 2.5), opened with the passphrase from the break-glass kit's vault export.

## Part 4: Rotate the state passphrase

OpenTofu changes the key with a `fallback`: each root module's encryption block gains a key provider and method for the new passphrase (`v2`) as the primary, and keeps the old ones (`v1`, never renamed) as the fallback, in `state {}` and in `plan {}`; any apply then reads the state with `v1` and writes it with `v2`. CI and `.envrc` read the passphrase from Secrets Manager, which holds one value, so a rotation needs both passphrases available to them during the change; that procedure is [improvement I1-32](https://docs.russetleaf.dev/phase-1-russetleaf-dev/improvements/), written and rehearsed before the first yearly rotation, or at once if the passphrase may have leaked.

## References

- OpenTofu: ["Command: force-unlock"](https://opentofu.org/docs/cli/commands/force-unlock/), ["State locking"](https://opentofu.org/docs/language/state/locking/), ["Command: init"](https://opentofu.org/docs/cli/commands/init/), ["Backend configuration"](https://opentofu.org/docs/language/settings/backends/configuration/), ["Backend type: s3"](https://opentofu.org/docs/language/settings/backends/s3/) and ["State and plan encryption"](https://opentofu.org/docs/language/state/encryption/) (the `fallback` block), checked 2026-12-25; where the pages are silent (the lock error's fields, the unlock prompt, the S3 lock object, encryption not tied to the key's path), OpenTofu's source on GitHub, read the same day
- AWS CLI: ["list-object-versions"](https://docs.aws.amazon.com/cli/latest/reference/s3api/list-object-versions.html) and ["copy-object"](https://docs.aws.amazon.com/cli/latest/reference/s3api/copy-object.html), checked 2026-12-25
- GitHub CLI: ["gh run list"](https://cli.github.com/manual/gh_run_list), checked 2026-12-25
