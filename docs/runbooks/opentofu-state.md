# Runbook: OpenTofu state

> [!NOTE]
> The commands in this runbook come from OpenTofu's and AWS's documentation, and where a page is silent from OpenTofu's source, checked on the dates in [References](#references); its first rehearsal is recorded in the [runbook index](https://docs.russetleaf.dev/runbooks/). Run them from the workstation in the root module's folder, where direnv loads its backend settings and the state passphrase, except for `envs/github`, whose state CI alone changes.

## Summary

Every root module keeps its state in the S3 bucket `rl-org-opentofu-state-967fm1k3` in russetleaf-shared-services, with a lock object next to it while a run holds it (`use_lockfile`; the object's name ends in `.tflock`), encrypted by OpenTofu with the state passphrase ([ADR 1054](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1054-opentofu-state-and-plan-encryption/)). The state keys are:

| Root module | State key |
|---|---|
| `bootstrap/` | `bootstrap/terraform.tfstate` |
| `envs/github` | `envs/github/terraform.tfstate` |
| `envs/onprem` | `envs/onprem/terraform.tfstate` |
| `envs/org` | `envs/org/terraform.tfstate` |
| `envs/security` | `envs/security/terraform.tfstate` |

The bucket is versioned, and an old version is kept 90 days. This runbook covers a lock left behind, drift, and restoring an earlier version. Part 4 rotates the passphrase.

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

Expected: `main` (or the branch being worked on), then an ARN with `AWSReservedSSO_admin_`. To sign in, `aws sso login --sso-session russetleaf` opens the AWS access portal (its address is in the Bitwarden item `AWS Identity Center russetleaf - operator login`), where the AWS access portal asks, in the order it shows them, for the Identity Center user's name and then its password, both from the Bitwarden item `AWS Identity Center russetleaf - operator login`, then a YubiKey touch (no PIN), then approval on a screen for the client whose name begins with `botocore-client-` (select its allow button); the profile `rl-shared-admin` is russetleaf-shared-services with the `admin` permission set.

## Part 1: A lock left behind

A lock is left when a run was interrupted (a canceled CI job, a closed terminal). Releasing a lock that a running plan or apply holds can corrupt the state, so first make sure nothing is running.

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

    OpenTofu asks for confirmation; answer `yes`. OpenTofu's [force-unlock page](https://opentofu.org/docs/cli/commands/force-unlock/) documents neither the prompt nor the output (only that `-force` means "Don't ask for input for unlock confirmation"), so the wording here is from OpenTofu's source and the screen is the check. Expected: a question close to "Do you really want to force-unlock?", then a message that the state was unlocked; with a wrong ID, a refusal naming the lock ID that does not match. Whatever the wording, the plan run again next no longer stops with `Error acquiring the state lock`, which is the test that the lock is gone. For `envs/github`, re-run the failed CI job instead, and release the lock from the workstation only if the error repeats. Then run the plan again.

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

    Expected: `OpenTofu has been successfully initialized!` with no question about migrating state (`-reconfigure` "disregards any existing configuration, preventing migration of any existing state"), then a plan showing only the changes expected since that version. OpenTofu's encryption does not tie the state to its key in the bucket, so the copy decrypts with the same passphrase (OpenTofu's [encryption page](https://opentofu.org/docs/language/state/encryption/) does not say this; it is read from OpenTofu's source, as [References](#references) notes). A restored version decrypts only with the passphrase that wrote it, which its `meta` names; check it right after step 2, before the `tofu init` above:

    ```bash
    aws s3 cp --profile rl-shared-admin --region us-east-1 's3://rl-org-opentofu-state-967fm1k3/scratch/<state key>' - | jq -c '.meta | keys'
    ```

    Expected: `["key_provider.pbkdf2.v<n>"]`, where `v<n>` is the current key provider's name in `versions.tf`. A version written before the last passphrase rotation shows the previous name instead, and needs the previous passphrase, from the Bitwarden item `OpenTofu russetleaf (retired v<old>) - state passphrase` (kept 12 months, longer than the bucket keeps old versions): give it a temporary fallback as in Part 4, step 5. Without it, the plan stops with a decryption error and changes nothing.
4. **Make it live,** only then: repeat Part 1's check that nothing is running, copy the same version over the live key (step 2's command with `--key '<state key>'`), and run `tofu plan` in the real folder (for `envs/github`, in a pull request). Then remove the scratch copy and the folder:

    ```bash
    aws s3api delete-object --profile rl-shared-admin --region us-east-1 \
      --bucket rl-org-opentofu-state-967fm1k3 --key 'scratch/<state key>'
    cd ~ && rm -rf /tmp/restore-check
    ```

    On a versioned bucket the delete adds a delete marker; the scratch version expires with the other old versions after 90 days.

If the bucket itself is lost, the Backup account's copy is used ([disaster recovery plan](https://docs.russetleaf.dev/phase-1-russetleaf-dev/disaster-recovery/), from step 2.5), opened with the passphrase from the break-glass kit's vault export.

## Part 4: Rotate the state passphrase

Yearly, and at once if the passphrase may have leaked ([ADR 1054](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1054-opentofu-state-and-plan-encryption/), [ADR 1061](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1061-credential-rotation/)). OpenTofu changes the key with a `fallback`: "If OpenTofu fails to read your state or plan file with the new method, it will automatically try the fallback method", and "When OpenTofu saves your state or plan file, it will always use the new method". Key providers and methods are never renamed ("The encrypted data stored in the backend contains metadata related to their specific names"), so the old passphrase keeps the current name, `v<old>` (`v1` at the first rotation), and the new one takes the next, `v<new>` (`v2`). During the rotation the old passphrase is in the secret `rl/org/opentofu/state-passphrase-previous`, which CI and every `.envrc` read, when it holds a value other than `-`, as `TF_VAR_state_passphrase_previous`; in Bitwarden it is `OpenTofu russetleaf (retired v<old>) - state passphrase` ([naming standard](https://docs.russetleaf.dev/standards/naming/#bitwarden)).

The steps read the passphrases with the Bitwarden CLI, for the project's account, in one terminal used for the whole rotation. Point the CLI at the project's account's data folder:

```bash
export BITWARDENCLI_APPDATA_DIR="${HOME}/.config/Bitwarden CLI RussetLeaf"
```

Then check whether this terminal already has an unlocked session (`bw unlock` sets `BW_SESSION`, which lasts in the terminal until Bitwarden is locked or the terminal closes):

```bash
[ "$(bw status | jq -r .status)" = unlocked ] && echo "Bitwarden unlocked" || echo "Bitwarden LOCKED"
```

Expected: `Bitwarden unlocked`, or `Bitwarden LOCKED`. Only when it prints `Bitwarden LOCKED`, unlock it with this command on its own, since it prompts: `bw unlock` asks for the **master password of the project's Bitwarden account**, which is kept from memory only, never in Bitwarden:

```bash
export BW_SESSION="$(bw unlock --raw)"
```

Expected: no output, and the status check above now prints `Bitwarden unlocked`. If `bw status` shows `unauthenticated`, the CLI is not signed in: sign in as the [break-glass kit setup guide](https://docs.russetleaf.dev/phase-1-russetleaf-dev/setup/break-glass-kit/) describes (`bw login --apikey`), then unlock.

The current item's name is part of the retired one's, so `bw get password '<name>'`, which searches, finds both and returns nothing. Every command here reads an item by its exact name with this function, defined once in the terminal:

```bash
pw() { bw list items --search "$1" | jq -r --arg n "$1" '[.[] | select(.name == $n)] | if length == 1 then .[0].login.password else error("not exactly one item") end'; }
```

**Do steps 4 and 5 in one sitting, with no other pull request open and not across a Monday 01:00 New York time:** from step 4 until step 5 is merged, the configuration on `main` reads the state with the new passphrase only, so every plan, the drift check included, fails.

1. **Check the starting state** (read-only): the AWS sign-ins (`rl-shared-admin`, and `rl-mgmt-admin` for `envs/org`), nothing running and no pull request open, every state written by the current key, and the previous secret empty:

    ```bash
    gh run list -R russetleaf/russetleaf-infra --status in_progress
    gh pr list -R russetleaf/russetleaf-infra
    for k in bootstrap envs/github envs/onprem envs/org envs/security; do printf '%s: ' "$k"; aws s3 cp --profile rl-shared-admin --region us-east-1 "s3://rl-org-opentofu-state-967fm1k3/${k}/terraform.tfstate" - | jq -c '.meta | keys'; done
    aws secretsmanager get-secret-value --profile rl-shared-admin --region us-east-1 --secret-id rl/org/opentofu/state-passphrase-previous --query SecretString --output text 2>&1 | sed -e '/ResourceNotFoundException/{s/.*/(ResourceNotFoundException: no value yet)/;b' -e '}' -e '/^-$/b' -e 's/.*/(another value or error)/'
    ```

    Expected: no runs, no pull requests, `["key_provider.pbkdf2.v<old>"]` for all five (any other key means an earlier rotation is unfinished: stop), and then `-` (emptied after the last rotation) or `(ResourceNotFoundException: no value yet)` (the secret has never held a value; AWS: "Secrets Manager can't find the resource that you asked for"). `(another value or error)` means the previous secret holds a passphrase, so an earlier rotation is unfinished, or the call failed for another reason (an expired sign-in, for example): stop, check the sign-in with the commands of [Before starting](#before-starting), and run this step again.
2. **In Bitwarden** (the desktop app, unlocked): copy the old passphrase into a new **Login** item (**+ Add** → **Login**), `OpenTofu russetleaf (retired v<old>) - state passphrase` (its password, copied from the current item with the copy button; its notes `Retired <date>. Delete after <date a year and a day later>.`); then generate the new passphrase in the item `OpenTofu russetleaf - state passphrase` ([generated passwords and passphrases](https://docs.russetleaf.dev/phase-1-russetleaf-dev/setup/account-sign-in/#generated-passwords-and-passphrases): **Password**, length 64, `A-Z`, `a-z` and `0-9`, no special characters) and save it. Check both items ([check of a new Bitwarden item](https://docs.russetleaf.dev/phase-1-russetleaf-dev/setup/account-sign-in/#checking-a-new-bitwarden-item)): each found once by its exact name with its password `set`; the two values different and each 64 characters (`[ "$(pw '<item 1>')" != "$(pw '<item 2>')" ] && echo different`, and `pw '<item>' | tr -d '\n' | wc -c`, Expected `64`, since `jq -r` ends its output with a newline that `wc -c` would count); and the retired item **works**: `direnv exec bootstrap env TF_VAR_state_passphrase="$(pw 'OpenTofu russetleaf (retired v<old>) - state passphrase')" tofu -chdir=bootstrap plan -no-color -lock=false -var-file=bootstrap.tfvars` shows `No changes.`
3. **Make a vault export** (break-glass kit guide, Part 4, written out in full in the hand-off), so a copy outside Bitwarden holds both passphrases before any state is written with the new one.
4. **Put both in Secrets Manager,** each read from its item and passed on standard input, then check each matches its item:

    ```bash
    pw 'OpenTofu russetleaf (retired v<old>) - state passphrase' | tr -d '\n' | aws secretsmanager put-secret-value --profile rl-shared-admin --region us-east-1 --secret-id rl/org/opentofu/state-passphrase-previous --secret-string file:///dev/stdin --query VersionStages --output text
    pw 'OpenTofu russetleaf - state passphrase' | tr -d '\n' | aws secretsmanager put-secret-value --profile rl-shared-admin --region us-east-1 --secret-id rl/org/opentofu/state-passphrase --secret-string file:///dev/stdin --query VersionStages --output text
    for pair in 'OpenTofu russetleaf (retired v<old>) - state passphrase|rl/org/opentofu/state-passphrase-previous' 'OpenTofu russetleaf - state passphrase|rl/org/opentofu/state-passphrase'; do
      [ "$(pw "${pair%%|*}")" = "$(aws secretsmanager get-secret-value --profile rl-shared-admin --region us-east-1 --secret-id "${pair##*|}" --query SecretString --output text)" ] && echo "${pair##*|}: match" || echo "${pair##*|}: DIFFERS"
    done
    ```

    Expected: `AWSCURRENT` twice, then `match` twice. Each `.envrc` reads both on its next load (`direnv exec` loads it afresh). From here on every plan of `main` fails until step 5 is merged.
5. **Add the fallback** to every root module (`bootstrap/`, `envs/github`, `envs/onprem`, `envs/org`, `envs/security`) in one pull request: a variable with no default, so a passphrase that failed to load stops the run instead of producing a wrong key,

    ```hcl
    variable "state_passphrase_previous" {
      description = "The previous state passphrase, during a rotation only (the OpenTofu state runbook, Part 4)."
      type        = string
      sensitive   = true
      validation {
        condition     = length(var.state_passphrase_previous) >= 64
        error_message = "state_passphrase_previous must be the previous 64-character passphrase."
      }
    }
    ```

    and in `versions.tf` (here for the first rotation, `v1` to `v2`):

    ```hcl
    key_provider "pbkdf2" "v1" { passphrase = var.state_passphrase_previous }
    key_provider "pbkdf2" "v2" { passphrase = var.state_passphrase }
    method "aes_gcm" "v1" { keys = key_provider.pbkdf2.v1 }
    method "aes_gcm" "v2" { keys = key_provider.pbkdf2.v2 }
    state {
      method   = method.aes_gcm.v2
      enforced = true
      fallback { method = method.aes_gcm.v1 }
    }
    plan {
      method   = method.aes_gcm.v2
      enforced = true
      fallback { method = method.aes_gcm.v1 }
    }
    ```

    Expected: every root's state reads with the fallback (locally, `direnv exec <root> tofu -chdir=<root> state list` lists its resources with no error), and the pull request's plan for `envs/github` shows `No changes.` Merge it; its `opentofu-apply` run finds no plan to apply.
6. **Re-encrypt every state** with an apply that changes nothing ("Run tofu apply", the encryption docs' migration step; a state read through a fallback is written again even when nothing changed). Locally, in `bootstrap/` (`-var-file=bootstrap.tfvars`), `envs/org` (with `AWS_PROFILE=rl-mgmt-admin` and `-var-file=org.tfvars`), `envs/security` (`-var-file=security.tfvars`) and `envs/onprem` (the WireGuard tunnel up, and the Cloudflare and Google values its README lists): first `tofu plan -refresh-only -detailed-exitcode`, and read every object it lists as changed outside OpenTofu. Expected changes, which are safe to record: in `bootstrap/`, the passphrase secret version's `version_stages` (moved by step 4); and, in any root, an attribute that another resource of the same configuration manages, which the refresh copies into its owner's record (an `aws_iam_role`'s `inline_policy`, set by `aws_iam_role_policy`; a secret's or bucket's `policy`, set by its own policy resource; a bucket's `logging`). Anything else is drift: stop and use Part 2. Then `tofu apply -refresh-only` and answer `yes`. For `envs/github`: **Actions** → `opentofu-apply` → **Run workflow**, **Branch:** `main`, **Run workflow** (a run started by hand is always the refresh-only apply); then the run's **Review deployments** → `apply` → **Approve and deploy**. That run stops without applying if GitHub's settings have drifted; a ruleset's `etag`, which GitHub recomputes by itself, is not drift. Then check every state was written with the new key:

    ```bash
    for k in bootstrap envs/github envs/onprem envs/org envs/security; do printf '%s: ' "$k"; aws s3 cp --profile rl-shared-admin --region us-east-1 "s3://rl-org-opentofu-state-967fm1k3/${k}/terraform.tfstate" - | jq -c '.meta | keys'; done
    ```

    Expected: `["key_provider.pbkdf2.v<new>"]` for all five. If any still shows `v<old>`, apply it again before going on.
7. **Remove the fallback** in a second pull request: `v<new>` alone in `versions.tf`, and the variable removed. Expected: every root plans with the new passphrase alone, `No changes.`, which shows the new item **works**. Before merging, check each local state reads with the new passphrase alone (`direnv exec <root> tofu -chdir=<root> state list`, no error), and that the old passphrase is refused: `direnv exec bootstrap env TF_VAR_state_passphrase="$(pw 'OpenTofu russetleaf (retired v<old>) - state passphrase')" tofu -chdir=bootstrap state list 2>&1 | grep -c 'decryption failed'`, Expected a count above `0`.
8. **Empty the previous secret,** since a secret's value cannot be removed: `printf -- - | aws secretsmanager put-secret-value --profile rl-shared-admin --region us-east-1 --secret-id rl/org/opentofu/state-passphrase-previous --secret-string file:///dev/stdin --query VersionStages --output text`, Expected `AWSCURRENT`; each `.envrc` then sets no `TF_VAR_state_passphrase_previous`. The vault export from step 3 already holds both items, so none is needed now. Keep the item `OpenTofu russetleaf (retired v<old>) - state passphrase` until the date in its notes, 12 months after the rotation, when the last monthly state copy written with it has expired ([ADR 1054](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1054-opentofu-state-and-plan-encryption/)); set a reminder for that date (`rl-reminder-retired-state-passphrase`), then delete the item and make a new vault export.
9. **Move the reminders** in `russetleaf-docs` (`scripts/workstation/reminders/`), as the Phase 1 plan's [moving a dated reminder](https://docs.russetleaf.dev/phase-1-russetleaf-dev/plan/#moving-a-dated-reminder) sets out: `rl-reminder-rotate-state-passphrase` to two weeks before the next rotation, a year from today, and `rl-reminder-retired-state-passphrase` to the retired item's deletion date, 12 months from today, with the retired version `v<old>` in its message; then run `scripts/workstation/setup-ubuntu.sh` again. Expected: `systemctl --user list-timers 'rl-reminder-*state-passphrase.timer' --all --no-pager` shows both new dates in its **NEXT** column.

After a suspected leak, the old versions in the state bucket (90 days) and the Backup account's copies stay readable with the leaked passphrase; whether to delete them is decided when it happens.

## References

- OpenTofu: ["Command: force-unlock"](https://opentofu.org/docs/cli/commands/force-unlock/), ["State locking"](https://opentofu.org/docs/language/state/locking/), ["Command: init"](https://opentofu.org/docs/cli/commands/init/), ["Backend configuration"](https://opentofu.org/docs/language/settings/backends/configuration/), ["Backend type: s3"](https://opentofu.org/docs/language/settings/backends/s3/) and ["State and plan encryption"](https://opentofu.org/docs/language/state/encryption/) (the `fallback` block), checked 2026-12-25, and the force-unlock and encryption pages again on 2026-12-29; where the pages are silent (the lock error's fields, the unlock prompt, the S3 lock object, encryption not tied to the key's path), OpenTofu's source on GitHub, read the same day
- AWS CLI: ["list-object-versions"](https://docs.aws.amazon.com/cli/latest/reference/s3api/list-object-versions.html) and ["copy-object"](https://docs.aws.amazon.com/cli/latest/reference/s3api/copy-object.html), checked 2026-12-25
- AWS Secrets Manager: ["GetSecretValue"](https://docs.aws.amazon.com/secretsmanager/latest/apireference/API_GetSecretValue.html) (the `ResourceNotFoundException` error), checked 2026-12-29
- Bitwarden: ["Password Manager CLI"](https://bitwarden.com/help/cli/) (`bw status`, `bw unlock`), checked 2026-12-29
- GitHub CLI: ["gh run list"](https://cli.github.com/manual/gh_run_list), checked 2026-12-25
