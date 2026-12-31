# Runbook: AWS end-to-end check

> [!WARNING]
> **Draft: not yet rehearsed.** Written ahead of [Phase 3 step 5.2](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/plan/#step-52-full-rehearsal-and-end-to-end-verification), before the demo stack, its workflows and its in-cluster services exist. The rehearsal waits for a demo started by `demo-up`. Service names, ports, policy names and messages in the checks are those the earlier Phase 3 steps plan; the rehearsal confirms each against the running stack and fixes this runbook wherever it differed, and the [runbook index](https://docs.russetleaf.dev/runbooks/) records its date. Until then, read each command's output before relying on it.

- **Alert:** none: a runbook for a check, not an alert
- **Severity:** warning
- **Components:** the always-on edge (`envs/aws-edge`), the demo stack (`envs/aws`), the `demo-up` and `demo-down` workflows, Argo CD, Tempo, Argo Rollouts, Kyverno, Falco, OpenCost
- **Related decisions:** [ADR 3006](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/adr/3006-on-demand-demo-stack/) (the on-demand demo stack), [ADR 1012](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1012-opencost-and-aws-billing/) (OpenCost and AWS billing), [ADR 1046](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1046-incident-response-and-runbook-index/) (runbooks)

## Summary

An ordered list of eight checks across the whole AWS stack, each with its command and expected result, from the offline page through `demo-up`, tracing, progressive delivery, admission policy, runtime security and cost, to `demo-down` and the offline page again. Run after bringing the stack up for verification, and after significant changes to it. The clock starts when `demo-up` starts (check 2) and stops when `demo-down` ends (check 8); the budget is under an hour of stack time, which at about $0.70 an hour keeps a full run near $1. Each run is filed as a dated verification record.

## Symptoms

Not an alert. Run it when step 5.2's rehearsal or verification is due, or after a significant change to `envs/aws`, `envs/aws-edge` or the AWS overlays in `russetleaf-gitops`.

## Impact

A failed check means the AWS demo does not show what the project claims for it. The check itself costs stack time: if it stops partway, `demo-down` (check 8) still runs, so the stack is never left up; a stuck teardown goes to the [demo teardown runbook](demo-teardown-stuck.md). Check 4's broken release answers `500` on the home page to part of the demo's traffic until its canary aborts.

## Checks

**Before starting: the session, changing nothing.** A terminal with the clones of `russetleaf-infra` and `russetleaf-gitops` on `main`, the Git signing key loaded, `kubectl` with the Argo Rollouts plugin, a browser signed in on `https://github.com` as the operator's personal GitHub account, and Slack open on `#rl-aws-alerts`, `#rl-security` and `#rl-costs`. The profile `rl-aws-admin` is russetleaf-aws with the `admin` permission set. The operator keeps no GitHub CLI (`gh`) sign-in for routine work ([agent merge gate spec](https://github.com/russetleaf/russetleaf-docs/blob/main/docs/specs/phase-1/agent-merge-gate.md#decisions), decisions 2 and 11, answered A and D), so this runbook's GitHub steps (workflow runs, pull requests, merges) are made in the browser, and its Git steps over SSH.

```bash
git -C ~/GitHub/russetleaf-infra branch --show-current
git -C ~/GitHub/russetleaf-gitops branch --show-current
aws sts get-caller-identity --profile rl-aws-admin --query Arn --output text | sed -E 's/::[0-9]{12}:/::<account>:/'
ssh-add -l | grep -c 'russetleaf git signing'
kubectl argo rollouts version --short
```

**Expected:** `main` twice; an ARN with `AWSReservedSSO_admin_`; `1` (the signing key loaded); the plugin's version. If a clone is on another branch, stop: another session may be working in it. If the count is `0`, load the signing key with this command in a block of its own, since it prompts; it asks `Enter passphrase for /home/<user>/.ssh/id_ed25519_russetleaf_git_signing:`, the passphrase being the **Password** of the Bitwarden item `rl-onprem-ws01 - RussetLeaf Git signing key`:

```bash
ssh-add ~/.ssh/id_ed25519_russetleaf_git_signing
```

**Expected:** `Identity added: /home/<user>/.ssh/id_ed25519_russetleaf_git_signing (<host> russetleaf git signing)`. Commits are then signed with no prompt; a `git pull` or `git push` asks for a touch of the YubiKey plugged in (the SSH key, no PIN).

Then check the browser's GitHub sign-in: open [https://github.com/russetleaf/russetleaf-infra/actions/workflows/demo-up.yml](https://github.com/russetleaf/russetleaf-infra/actions/workflows/demo-up.yml). If GitHub asks to sign in, it asks for the account's password, from the Bitwarden item `GitHub personal - operator login`, then a touch of the YubiKey (no PIN). **Expected:** the `demo-up` workflow's list of runs, with the **Run workflow** button above it (GitHub shows the button only to an account with write access to the repository: [manually running a workflow](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/manually-run-a-workflow)), and the operator's personal account in the profile picture's menu.

If the AWS command fails with an expired or missing token, sign in to the AWS access portal, whose address is in the Bitwarden item `AWS Identity Center russetleaf - operator login`, with this command in a block of its own, then run the block above again:

```bash
aws sso login --sso-session russetleaf
```

The CLI opens the IAM Identity Center authorization page in the default browser. The page asks for the IAM Identity Center user's name and then its password, both from the Bitwarden item `AWS Identity Center russetleaf - operator login`, then a touch of the primary YubiKey, and its FIDO2 PIN from the Bitwarden item `YubiKeys - PINs` if the browser asks. Last, it asks for approval for the client whose name begins with `botocore-client-`. AWS's documentation does not name this screen's button; it is the button that grants the client access, and the rehearsal records its label here. **Expected:** the terminal prints `Successfully logged into Start URL: <the AWS access portal's address>`. If the browser does not open, the CLI prints an authorization URL instead; open that URL in the browser on the same workstation.

Write down the UTC time (`date -u +%H:%M:%S`) at the start and end of each check: the verification record needs them.

1. **Offline page:** while the stack is down, aws.russetleaf.dev serves the offline page with status 503:

    ```bash
    AWS_PROFILE=rl-aws-admin python3 ~/GitHub/russetleaf-infra/tools/demo_stack.py age
    curl -sS -o /dev/null -w '%{http_code}\n' https://aws.russetleaf.dev/
    curl -sS https://aws.russetleaf.dev/ | grep -c 'russetleaf.dev'
    ```

    **Expected:** `Demo stack down`, then `503`, then a count of at least `1` (the page links to russetleaf.dev). If the stack is already up, stop: run `demo-down` (check 8) first, so the run starts from the offline page.

2. **`demo-up`:** the stack comes up, Argo CD syncs, and aws.russetleaf.dev returns 200. First start the clock, in a block of its own (it writes the start time, in seconds since 1970 UTC, to the file `~/.local/state/russetleaf/aws-e2e-start`, which checks 7 and 8 read):

    ```bash
    date -u +%s > ~/.local/state/russetleaf/aws-e2e-start
    ```

    Then, in the browser, open [https://github.com/russetleaf/russetleaf-infra/actions/workflows/demo-up.yml](https://github.com/russetleaf/russetleaf-infra/actions/workflows/demo-up.yml) → **Run workflow** → **Use workflow from:** **Branch: main** → **Run workflow**. Open the new run, wait for its job **Apply envs/aws** to show **Waiting**, then **Review deployments** → tick `apply` → **Approve and deploy**. Stay on the run's summary page, at `https://github.com/russetleaf/russetleaf-infra/actions/runs/<number>`, until the run ends ([viewing workflow run history](https://docs.github.com/en/actions/how-tos/monitor-workflows/view-workflow-run-history)). **Expected:** a green check and the status **Success** (the screen's wording is an on-screen check). A red cross instead fails the check: click the failed job, read the failed step's log, and go on to check 8 so the stack does not stay up. When the run has succeeded, point `kubectl` at the new cluster and check the site:

    ```bash
    aws eks update-kubeconfig --region us-east-1 --name rl-use1 --alias rl-use1 --profile rl-aws-admin
    kubectl config current-context
    kubectl -n argocd get applications.argoproj.io -o custom-columns=NAME:.metadata.name,SYNC:.status.sync.status,HEALTH:.status.health.status
    curl -sS -o /dev/null -w '%{http_code}\n' https://aws.russetleaf.dev/
    AWS_PROFILE=rl-aws-admin python3 ~/GitHub/russetleaf-infra/tools/demo_stack.py age
    ```

    **Expected:** `Added new context rl-use1 to <kubeconfig path>` (or `Updated context rl-use1 in <kubeconfig path>` if an entry already exists), then `rl-use1`; every Application `Synced` and `Healthy`; `200`; `Demo stack up since <time>`. In Slack, "aws.russetleaf.dev demo started" in `#rl-aws-alerts` and the kube-bench counts in `#rl-security`. An Application still `Progressing` is checked again after 2 minutes; one `OutOfSync` or `Degraded` after 5 minutes fails the check.

3. **Tracing:** a page request sent with a known trace header produces one trace in Tempo, covering WordPress, the database and the cache. The request carries a W3C `traceparent` header whose trace ID is made here and printed, so the trace found is the one this request started, not another visitor's:

    ```bash
    trace_id="$(openssl rand -hex 16)"
    span_id="$(openssl rand -hex 8)"
    echo "trace ID: ${trace_id}"
    curl -sS -o /dev/null -w '%{http_code}\n' -H "traceparent: 00-${trace_id}-${span_id}-01" https://aws.russetleaf.dev/
    ```

    **Expected:** the trace ID (32 hexadecimal characters) and `200`. Write the trace ID down for the record. The header reaches WordPress only if the CloudFront origin request policy forwards `traceparent` (step 1.2) and WordPress's OpenTelemetry instrumentation reads the W3C trace context (step 3.1); the rehearsal confirms both. Then open Grafana by port-forward (there is no Cloudflare Access on this site), in a terminal of its own that stays open until the query is done (stop it with Ctrl+C):

    ```bash
    kubectl -n monitoring port-forward svc/grafana 3000:80
    ```

    **Expected:** `Forwarding from 127.0.0.1:3000 -> 3000` and `Forwarding from [::1]:3000 -> 3000`. The `-> 3000` holds only if the Grafana Service's `targetPort` is `3000`, which the rehearsal confirms; another port there is not a failure. In the browser, open [http://localhost:3000](http://localhost:3000) → **Explore** → the data source `Tempo` → **TraceQL**, enter the query below with the trace ID written down in place of `<trace ID>`, **Run query**, and open the trace:

    ```text
    { trace:id = "<trace ID>" }
    ```

    **Expected:** exactly one trace with that ID, whose spans include the WordPress request, its database queries through RDS Proxy and its object-cache calls to Valkey. Traces arrive in Tempo within about a minute; run the query again if it finds nothing at first. No trace with that ID after 5 minutes means the header was dropped on the way (CloudFront, the ALB or the instrumentation), which fails the check even if other traces exist. While waiting, go on with check 5 and return.

4. **Progressive delivery:** an Argo Rollouts canary promotes on passing analysis, and a second, broken release aborts on failing analysis. First note the stable revision:

    ```bash
    kubectl argo rollouts get rollout wordpress -n wordpress
    ```

    **Expected:** the Rollout `Healthy`; note its stable revision and image digest for the record.

    Each release below is a production change in `russetleaf-gitops`, a normal change under [ADR 1063](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1063-change-management/), made by the operator: a branch named by the [naming standard](https://docs.russetleaf.dev/standards/naming/)'s `<step>-<short description>` (here step 5.2), a signed commit pushed over SSH, a pull request opened in the browser with its **Change** section filled, and a squash merge in the browser once every required check passes. The required check `merge-gate / merge-gate` passes these pull requests without an approval: each is the operator's own (its author is the operator's account and its branch does not start with `agent/`), which the gate passes as the operator's own change ([agent merge gate spec](https://github.com/russetleaf/russetleaf-docs/blob/main/docs/specs/phase-1/agent-merge-gate.md#decisions), decision 8, answered A), and GitHub does not let an author approve their own pull request; the operator's approval of the head commit is what the gate asks of agents' pull requests. The rehearsal confirms the overlay's file, `apps/wordpress/overlays/aws/values.yaml` ([step 3.1 spec](https://docs.russetleaf.dev/specs/phase-3/3.1-wordpress-aws-overlay/)), and the field that holds the image digest, and fixes the steps here if they differ.

    1. **A good release:** the WordPress image digest in the overlay changed, and nothing else, to a newer signed release of `russetleaf-wordpress`, on the branch `5.2-canary-good-<yyyymmdd>`:

        1. **Find the new digest,** in the browser: open [https://github.com/russetleaf/russetleaf-wordpress/releases](https://github.com/russetleaf/russetleaf-wordpress/releases). **Expected:** the releases, newest first. Take the newest release later than the stable one noted above, made by `build.yml` (only its images carry the signature Kyverno requires; an unsigned image is refused, as check 5 shows), and note its image digest, `sha256:` followed by 64 hexadecimal characters, as the release lists it (where the release page shows the digest is an on-screen check, confirmed at the rehearsal). If no release is newer than the stable one, stop: the good release needs one, and a new release of `russetleaf-wordpress` comes first.
        2. **Make the branch** from an up-to-date `main`. `git pull` asks for a touch of the YubiKey plugged in (the SSH key, no PIN):

            ```bash
            git -C ~/GitHub/russetleaf-gitops switch main && git -C ~/GitHub/russetleaf-gitops pull --ff-only
            git -C ~/GitHub/russetleaf-gitops switch -c "5.2-canary-good-$(date +%Y%m%d)"
            ```

            **Expected:** `Already on 'main'`, then `Already up to date.` or a fast-forward, then `Switched to a new branch '5.2-canary-good-<yyyymmdd>'`.

        3. **Change the digest:**

            ```bash
            vim ~/GitHub/russetleaf-gitops/apps/wordpress/overlays/aws/values.yaml
            ```

            Replace the stable digest noted above with the new one, change nothing else, and save with `:wq`. Then check the change:

            ```bash
            git -C ~/GitHub/russetleaf-gitops diff --stat
            git -C ~/GitHub/russetleaf-gitops diff -U0
            ```

            **Expected:** `1 file changed, 1 insertion(+), 1 deletion(-)`, then one `-` line with the stable digest and one `+` line with the new one. Anything else: open the file again and correct it, or start again from the file as committed with `git -C ~/GitHub/russetleaf-gitops restore apps/wordpress/overlays/aws/values.yaml`.

        4. **Commit and push.** The commit is signed with no prompt (the signing key loaded before starting); the push asks for a touch of the YubiKey:

            ```bash
            git -C ~/GitHub/russetleaf-gitops add apps/wordpress/overlays/aws/values.yaml &&
              git -C ~/GitHub/russetleaf-gitops commit -S -m "WordPress on AWS: canary check, newer signed image (step 5.2)" &&
              git -C ~/GitHub/russetleaf-gitops push -u origin "$(git -C ~/GitHub/russetleaf-gitops branch --show-current)"
            ```

            **Expected:** `[5.2-canary-good-<yyyymmdd> <short-sha>] WordPress on AWS: canary check, newer signed image (step 5.2)`, `1 file changed, 1 insertion(+), 1 deletion(-)`, and the push ending `branch '5.2-canary-good-<yyyymmdd>' set up to track 'origin/5.2-canary-good-<yyyymmdd>'.`

        5. **Open the pull request,** in the browser ([creating a pull request](https://docs.github.com/en/pull-requests/collaborating-with-pull-requests/proposing-changes-to-your-work-with-pull-requests/creating-a-pull-request)): open [https://github.com/russetleaf/russetleaf-gitops](https://github.com/russetleaf/russetleaf-gitops); in the **Branch** menu, choose `5.2-canary-good-<yyyymmdd>`; above the list of files, in the yellow banner, click **Compare & pull request**. **Expected:** the **base** dropdown shows `main` and the **compare** dropdown `5.2-canary-good-<yyyymmdd>`, with one commit and one changed file. In the title box, type `WordPress on AWS: canary check, newer signed image (step 5.2)`. The description box holds the repository's pull request template ([creating a pull request template for your repository](https://docs.github.com/en/communities/using-templates-to-encourage-useful-issues-and-pull-requests/creating-a-pull-request-template-for-your-repository)); replace its comments with the text below, with the two digests' first 12 hexadecimal characters in place of `<stable>` and `<new>`, and keep its headings and checklist:

            ```text
            Summary: Releases a newer signed WordPress image on the AWS demo, from sha256:<stable> to sha256:<new>: the good canary of the AWS end-to-end check (check 4, step 1).
            Issue: none
            Spec: https://docs.russetleaf.dev/specs/phase-3/5.2-full-rehearsal-and-end-to-end-verification/
            Type: normal
            Risk: medium: a visible effect on aws.russetleaf.dev if the release fails, with a tested rollback (the Rollout's analysis aborts a failing canary)
            Impact: WordPress on the AWS demo moves to the new image; no change to a security control or to personal data
            Tested: the required checks; the release is the canary check of the AWS end-to-end check runbook, run while the demo stack is up
            Rollback: Argo Rollouts aborts the canary if its analysis fails; otherwise revert this pull request; minutes
            Window: when merged, during the end-to-end check's session
            Verified: added as a comment after the merge
            ```

            Under **Checklist**, tick **Docs updated, or not needed** (not needed: the runbook covers the release), **Decisions recorded** (none made) and **Deferred work recorded** (none); leave **Checks pass locally** empty, with the line "Not run: a one-line digest change; CI runs the same checks." under it. Click **Create pull request**. **Expected:** the pull request's page, at `https://github.com/russetleaf/russetleaf-gitops/pull/<n>`, with its checks listed as running.

        6. **Merge it** once every required check passes ([merging a pull request](https://docs.github.com/en/pull-requests/collaborating-with-pull-requests/incorporating-changes-from-a-pull-request/merging-a-pull-request)): on the pull request's page, wait for the list of checks to finish. **Expected:** every check with a green check, `merge-gate / merge-gate` among them, with no approval asked for. If `merge-gate / merge-gate` fails, stop: the branch name starts with `agent/` or the pull request was not opened by the operator's account; close the pull request and start again from step 2 with the branch name above. Then, at the bottom of the page, click **Squash and merge**, leave the commit title and message as GitHub fills them, and click **Confirm squash and merge**. **Expected:** the pull request shown as **Merged** (the screen's wording is an on-screen check). Note the time of the merge (`date -u +%H:%M:%S`).
        7. **Bring `main` up to date.** `git pull` asks for a touch of the YubiKey:

            ```bash
            git -C ~/GitHub/russetleaf-gitops switch main && git -C ~/GitHub/russetleaf-gitops pull --ff-only
            ```

            **Expected:** `Switched to branch 'main'`, then a fast-forward that changes `apps/wordpress/overlays/aws/values.yaml`.

        8. **Send traffic** so the analysis has requests to measure, and watch:

            ```bash
            for i in $(seq 1 600); do curl -sS -o /dev/null -w '%{http_code}\n' https://aws.russetleaf.dev/; sleep 0.5; done | sort | uniq -c
            kubectl argo rollouts get rollout wordpress -n wordpress
            kubectl -n wordpress get analysisrun --sort-by=.metadata.creationTimestamp
            ```

            **Expected:** after about 5 minutes, only `200` counts; the Rollout `Healthy` on the new revision; the newest `AnalysisRun` `Successful`.

        9. **Record the verification** on the pull request ([commenting on a pull request](https://docs.github.com/en/pull-requests/collaborating-with-pull-requests/reviewing-changes-in-pull-requests/commenting-on-a-pull-request)): open `https://github.com/russetleaf/russetleaf-gitops/pull/<n>`; in the comment box at the bottom of the **Conversation** tab, type `Verified: the Rollout Healthy on revision <revision>, the AnalysisRun Successful, only 200 answers (AWS end-to-end check, <yyyy-mm-dd>).`, with the values step 8 showed; click **Comment**. **Expected:** the comment shown on the pull request. If step 8 did not show the expected result, write `Not verified:` and what it showed instead, and record that the check failed.

    2. **A broken release:** a change in the overlay that makes the new revision answer `500` on the home page, on the branch `5.2-canary-broken-<yyyymmdd>`. How it is made follows the answer to [step 5.1b's decision 1](https://github.com/russetleaf/russetleaf-docs/blob/main/docs/specs/phase-3/5.1b-rollback-drill-on-eks.md#decisions) (pending the operator; recommended: a wrong value in the WordPress `ConfigMap` in `apps/wordpress/overlays/aws`, with the same signed image), and the rehearsal writes the file and the change into sub-step 2 here:

        1. **Make the branch** from an up-to-date `main`. `git pull` asks for a touch of the YubiKey plugged in (the SSH key, no PIN):

            ```bash
            git -C ~/GitHub/russetleaf-gitops switch main && git -C ~/GitHub/russetleaf-gitops pull --ff-only
            git -C ~/GitHub/russetleaf-gitops switch -c "5.2-canary-broken-$(date +%Y%m%d)"
            ```

            **Expected:** `Already on 'main'`, then `Already up to date.`, then `Switched to a new branch '5.2-canary-broken-<yyyymmdd>'`.

        2. **Make the change,** in the file that step 5.1b's decision 1 names (with the recommended answer, the overlay's WordPress `ConfigMap`):

            ```bash
            vim ~/GitHub/russetleaf-gitops/apps/wordpress/overlays/aws/<file>
            ```

            Make only the change that decision sets, and save with `:wq`. Then check it:

            ```bash
            git -C ~/GitHub/russetleaf-gitops diff --stat
            git -C ~/GitHub/russetleaf-gitops diff -U0
            ```

            **Expected:** `1 file changed`, with the one value changed and nothing else.

        3. **Commit and push.** The commit is signed with no prompt; the push asks for a touch of the YubiKey:

            ```bash
            git -C ~/GitHub/russetleaf-gitops add apps/wordpress/overlays/aws &&
              git -C ~/GitHub/russetleaf-gitops commit -S -m "WordPress on AWS: canary check, broken release (step 5.2)" &&
              git -C ~/GitHub/russetleaf-gitops push -u origin "$(git -C ~/GitHub/russetleaf-gitops branch --show-current)"
            ```

            **Expected:** `[5.2-canary-broken-<yyyymmdd> <short-sha>] WordPress on AWS: canary check, broken release (step 5.2)`, `1 file changed`, and the push ending `branch '5.2-canary-broken-<yyyymmdd>' set up to track 'origin/5.2-canary-broken-<yyyymmdd>'.`

        4. **Open the pull request,** in the browser: open [https://github.com/russetleaf/russetleaf-gitops](https://github.com/russetleaf/russetleaf-gitops); in the **Branch** menu, choose `5.2-canary-broken-<yyyymmdd>`; above the list of files, in the yellow banner, click **Compare & pull request**. **Expected:** **base** `main`, **compare** `5.2-canary-broken-<yyyymmdd>`, one commit and one changed file. In the title box, type `WordPress on AWS: canary check, broken release (step 5.2)`. In the description box, replace the template's comments with the text below, keeping its headings and checklist:

            ```text
            Summary: Releases a WordPress revision on the AWS demo that answers 500 on the home page, so the Rollout's analysis aborts it: the broken canary of the AWS end-to-end check (check 4, step 2). It is reverted in a pull request of its own once the abort is seen.
            Issue: none
            Spec: https://docs.russetleaf.dev/specs/phase-3/5.2-full-rehearsal-and-end-to-end-verification/
            Type: normal
            Risk: medium: part of aws.russetleaf.dev's traffic answers 500 until the canary aborts, with a tested rollback (the abort itself, then the revert)
            Impact: the canary's share of the demo's requests fails for a few minutes; no change to a security control or to personal data
            Tested: the required checks; the release is the abort check of the AWS end-to-end check runbook, run while the demo stack is up
            Rollback: Argo Rollouts aborts the canary on its failing analysis; the revert pull request then removes the change from Git; minutes
            Window: when merged, during the end-to-end check's session
            Verified: added as a comment after the merge
            ```

            Under **Checklist**, tick **Docs updated, or not needed** (not needed), **Decisions recorded** (none made) and **Deferred work recorded** (none); leave **Checks pass locally** empty, with the line "Not run: a one-line change for the canary check; CI runs the same checks." under it. Click **Create pull request**. **Expected:** the pull request's page, at `https://github.com/russetleaf/russetleaf-gitops/pull/<n>`, with its checks listed as running.

        5. **Merge it** once every required check passes: on the pull request's page, wait for the list of checks to finish. **Expected:** every check with a green check, `merge-gate / merge-gate` among them, with no approval asked for; if `merge-gate / merge-gate` fails, stop, as in step 1. Then, at the bottom of the page, click **Squash and merge**, leave the commit title and message as GitHub fills them, and click **Confirm squash and merge**. **Expected:** the pull request shown as **Merged**. Note the time of the merge (`date -u +%H:%M:%S`).
        6. **Send traffic and watch:**

            ```bash
            for i in $(seq 1 600); do curl -sS -o /dev/null -w '%{http_code}\n' https://aws.russetleaf.dev/; sleep 0.5; done | sort | uniq -c
            kubectl argo rollouts get rollout wordpress -n wordpress
            kubectl -n wordpress get analysisrun --sort-by=.metadata.creationTimestamp
            curl -sS -o /dev/null -w '%{http_code}\n' https://aws.russetleaf.dev/
            ```

            **Expected:** counts of `200` and `500`, the `500` share about the canary's weight; the Rollout `Degraded`, with `RolloutAborted` and the stable revision serving all traffic; the newest `AnalysisRun` `Failed`; then `200`. If the analysis passes, run `kubectl argo rollouts abort wordpress -n wordpress` and record that the check failed.

        7. **Record the result** on the pull request: open `https://github.com/russetleaf/russetleaf-gitops/pull/<n>`; in the comment box at the bottom of the **Conversation** tab, type `Rolled back: the canary aborted on its failing analysis, as the AWS end-to-end check expects (<yyyy-mm-dd>); reverted in Git next.`; click **Comment**. **Expected:** the comment shown on the pull request.

    3. **Revert the broken release in Git,** since an aborted Rollout still holds it in `spec.template` and would try it again, on the branch `5.2-revert-canary-broken-<yyyymmdd>`:

        1. **Find the commit to revert,** read-only first: the squash merge of step 2 on `main`. `git pull` asks for a touch of the YubiKey:

            ```bash
            git -C ~/GitHub/russetleaf-gitops switch main && git -C ~/GitHub/russetleaf-gitops pull --ff-only
            git -C ~/GitHub/russetleaf-gitops log -1 --format='%h %s' -- apps/wordpress/overlays/aws
            ```

            **Expected:** `Already on 'main'`, then a fast-forward with step 2's change, then one line: a short commit ID and `WordPress on AWS: canary check, broken release (step 5.2) (#<n>)`, with step 2's pull request number. Any other line means another change reached the overlay since: stop, and revert step 2's commit by hand.

        2. **Make the revert and push it.** The block reverts only the newest commit on the overlay, and only when its title is step 2's; the revert commit is signed with no prompt, and the push asks for a touch of the YubiKey:

            ```bash
            cd ~/GitHub/russetleaf-gitops
            bad="$(git log -1 --format=%H -- apps/wordpress/overlays/aws)"
            case "$(git log -1 --format=%s "${bad}")" in
              'WordPress on AWS: canary check, broken release (step 5.2) (#'*)
                git switch -c "5.2-revert-canary-broken-$(date +%Y%m%d)" &&
                  git revert -S --no-edit "${bad}" &&
                  git push -u origin "$(git branch --show-current)" ;;
              *) echo "the newest overlay commit is not step 2's: nothing reverted" ;;
            esac
            ```

            **Expected:** `Switched to a new branch '5.2-revert-canary-broken-<yyyymmdd>'`; a commit whose message starts with `Revert "WordPress on AWS: canary check, broken release (step 5.2)`; the push ending `branch '5.2-revert-canary-broken-<yyyymmdd>' set up to track 'origin/5.2-revert-canary-broken-<yyyymmdd>'.` The line `nothing reverted` means sub-step 1's check did not match: stop.

        3. **Open the pull request,** in the browser: open [https://github.com/russetleaf/russetleaf-gitops](https://github.com/russetleaf/russetleaf-gitops); in the **Branch** menu, choose `5.2-revert-canary-broken-<yyyymmdd>`; above the list of files, in the yellow banner, click **Compare & pull request**. **Expected:** **base** `main`, **compare** `5.2-revert-canary-broken-<yyyymmdd>`, one commit and one changed file. In the title box, type `WordPress on AWS: revert the canary check's broken release (step 5.2)`. In the description box, replace the template's comments with the text below, with step 2's pull request number in place of `<n>`, keeping its headings and checklist:

            ```text
            Summary: Reverts #<n>, the broken canary of the AWS end-to-end check, which the Rollout aborted; an aborted Rollout still holds the broken revision in spec.template and would try it again.
            Issue: none
            Spec: https://docs.russetleaf.dev/specs/phase-3/5.2-full-rehearsal-and-end-to-end-verification/
            Type: normal
            Risk: medium: a visible effect on aws.russetleaf.dev if it fails, with a tested rollback
            Impact: the overlay returns to the good release of check 4, step 1, which already serves all traffic; no change to a security control or to personal data
            Tested: the required checks; the result is the good release already running
            Rollback: revert this pull request; minutes
            Window: when merged, during the end-to-end check's session
            Verified: added as a comment after the merge
            ```

            Under **Checklist**, tick **Docs updated, or not needed** (not needed: a revert), **Decisions recorded** (none made) and **Deferred work recorded** (none); leave **Checks pass locally** empty, with the line "Not run: a revert; CI runs the same checks." under it. Click **Create pull request**. **Expected:** the pull request's page, at `https://github.com/russetleaf/russetleaf-gitops/pull/<n>`, with its checks listed as running.

        4. **Merge it** once every required check passes: on the pull request's page, wait for the list of checks to finish. **Expected:** every check with a green check, `merge-gate / merge-gate` among them, with no approval asked for; if `merge-gate / merge-gate` fails, stop, as in step 1. Then, at the bottom of the page, click **Squash and merge**, leave the commit title and message as GitHub fills them, and click **Confirm squash and merge**. **Expected:** the pull request shown as **Merged**. Then bring `main` up to date and check the Rollout; `git pull` asks for a touch of the YubiKey:

            ```bash
            git -C ~/GitHub/russetleaf-gitops switch main && git -C ~/GitHub/russetleaf-gitops pull --ff-only
            kubectl argo rollouts get rollout wordpress -n wordpress
            ```

            **Expected:** `Switched to branch 'main'` and a fast-forward with the revert; the Rollout `Healthy` on the good release from step 1.

        5. **Record the verification** on the revert's pull request: open `https://github.com/russetleaf/russetleaf-gitops/pull/<n>`; in the comment box at the bottom of the **Conversation** tab, type `Verified: the Rollout Healthy on the good release (AWS end-to-end check, <yyyy-mm-dd>).`; click **Comment**. **Expected:** the comment shown on the pull request.

5. **Admission policy:** Kyverno rejects an unsigned image. A server-side dry run passes through admission without creating anything:

    ```bash
    kubectl get imagevalidatingpolicies.policies.kyverno.io images-russetleaf-wordpress -o jsonpath='{.spec.validationActions}{"\n"}'
    kubectl run unsigned-check -n wordpress --image=<unsigned image> --dry-run=server
    ```

    `<unsigned image>` is an image matching `ghcr.io/russetleaf/russetleaf-wordpress*`, pinned by digest, that carries no signature from `build.yml` in `russetleaf-wordpress`: the one [Phase 1 step 6.1](https://docs.russetleaf.dev/phase-1-russetleaf-dev/plan/#step-61-kyverno)'s enforce-mode test rejects, whose name the rehearsal writes in here. **Expected:** `["Deny"]`, then the request denied with an error from the admission webhook that names the policy `images-russetleaf-wordpress` and quotes its message:

    ```text
    The WordPress image must be signed by build.yml in russetleaf-wordpress.
    ```

    The first command needs the cluster's Kyverno to serve the `ImageValidatingPolicy` kind in the API `policies.kyverno.io/v1`; an error that the server does not have that resource type means the installed Kyverno is older than the policy, which fails the check. Quote the full rejection in the record. `["Audit"]`, or `pod/unsigned-check created (server dry run)`, fails the check: the policy is not enforcing. A rejection naming another policy (the registry or `:latest` policy) means the image was wrong for the check.

6. **Runtime security:** a shell in a WordPress pod raises a Falco alert in Slack:

    ```bash
    kubectl exec -it -n wordpress deploy/wordpress -c wordpress -- sh -c 'exit 0'
    ```

    **Expected:** the command returns with no output. Within a minute, a Falco alert in `#rl-security` from the rule `Terminal shell in container` ("A shell was spawned in a container with an attached terminal"), naming the pod, the namespace `wordpress` and the cluster `rl-use1`. Write down the Slack message's time for the record.

7. **Cost:** OpenCost shows the namespaces' costs for the session. Open the port-forward in a terminal of its own that stays open until the query is done (stop it with Ctrl+C):

    ```bash
    kubectl -n opencost port-forward deployment/opencost 9003
    ```

    **Expected:** `Forwarding from 127.0.0.1:9003 -> 9003` and `Forwarding from [::1]:9003 -> 9003`. Then, in a second terminal, ask OpenCost's `/allocation` API for the costs from the clock's start in check 2 until now:

    ```bash
    start="$(cat ~/.local/state/russetleaf/aws-e2e-start)"
    curl -sS "http://localhost:9003/allocation?window=${start},$(date -u +%s)&aggregate=namespace" | jq '.data[0] | map_values(.totalCost)'
    ```

    The `jq` filter assumes a response shape OpenCost does not document (`data` as a list of maps keyed by namespace, each with `totalCost`): not documented; confirm at the rehearsal, and fix the filter here if it differs. **Expected:** a cost above zero for each namespace (`wordpress`, `monitoring` and the others). Record the total, to compare with the Cost Explorer figure that the next day's `demo-cost-report` posts in `#rl-costs`.

8. **`demo-down`:** the stack is removed, nothing is left running, and the offline page returns. In the browser, open [https://github.com/russetleaf/russetleaf-infra/actions/workflows/demo-down.yml](https://github.com/russetleaf/russetleaf-infra/actions/workflows/demo-down.yml) → **Run workflow** → **Use workflow from:** **Branch: main** → **Run workflow**; open the new run, then **Review deployments** → tick `apply` → **Approve and deploy**. Stay on the run's summary page, at `https://github.com/russetleaf/russetleaf-infra/actions/runs/<number>`, until the run ends. **Expected:** a green check and the status **Success** (the screen's wording is an on-screen check); a red cross goes to the [demo teardown runbook](demo-teardown-stuck.md). When the run has ended, stop the clock and check:

    ```bash
    echo "stack time: $(( ($(date -u +%s) - $(cat ~/.local/state/russetleaf/aws-e2e-start)) / 60 )) minutes"
    AWS_PROFILE=rl-aws-admin python3 ~/GitHub/russetleaf-infra/tools/demo_stack.py leftovers
    curl -sS -o /dev/null -w '%{http_code}\n' https://aws.russetleaf.dev/
    rm ~/.local/state/russetleaf/aws-e2e-start
    ```

    The leftovers check waits 2 minutes, and asks again up to twice, 2 minutes apart, while anything is listed, since the Tagging API goes on listing what was just deleted for a while. **Expected:** `stack time: <n> minutes`, with `<n>` under 60; `0 leftover(s) tagged Stack=demo` (the final snapshot and the EKS key pending deletion show as `kept`); `503`. In Slack, only "aws.russetleaf.dev demo stopped" with the run time in `#rl-aws-alerts`, and no alert noise. A run that failed, or any leftover, goes to the [demo teardown runbook](demo-teardown-stuck.md).

## Likely causes

A failed check points to the step that built what it tests:

1. **Offline page or `demo-up`:** the CloudFront edge and the origin record ([step 1.2](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/plan/#step-12-always-on-edge-envsaws-edge)), or the demo workflows ([step 5.1](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/plan/#step-51-demo-workflows)).
2. **Tracing, admission or runtime security:** the shared platform services on AWS ([step 2.4](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/plan/#step-24-shared-platform-services-on-aws)).
3. **Progressive delivery:** the WordPress AWS overlay ([step 3.1](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/plan/#step-31-wordpress-aws-overlay)) and its CloudWatch analysis.
4. **Cost:** OpenCost on AWS (step 2.4) and its pricing settings.
5. **`demo-down`:** see the [demo teardown runbook](demo-teardown-stuck.md).

## Fixes

Each failed check is fixed in Git, through a pull request to the repository that holds what failed (a **Git change**), and the check is run again; a fix that needs the stack up is made during the same session when it fits in the hour, and otherwise after `demo-down`, at the next session. A difference between this runbook and the running stack (a service name, a port, a message) is fixed in this runbook in the same session. After the run, file the **dated verification record** in this repository's `docs/`, under the name the naming standard sets for it (proposed: `docs/verification/aws-end-to-end-<YYYY-MM-DD>.md`, pending the operator's decision in [Phase 3 step 5.2](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/plan/#step-52-full-rehearsal-and-end-to-end-verification)): each check's result and its evidence (a command's output, a Slack message's time, check 3's trace ID, check 5's quoted rejection), the stack time used (check 8's `stack time` line, from check 2's start to check 8's end), OpenCost's total from check 7, and the session's cost from the next day's `demo-cost-report`; link it from the decision log. The record is published in a public repository, so before it is committed, every AWS account ID, IP address and ARN in it is masked (`<account-id>`, `<address>`, and each ARN with its account ID masked), as step 5.2's spec requires and the [security policy](https://docs.russetleaf.dev/security/policy/#why-account-ids-are-not-published) sets. The search below, run from the clone's top folder, prints nothing for a record ready to commit:

```bash
grep -nE '[0-9]{12}|arn:aws|([0-9]{1,3}\.){3}[0-9]{1,3}' docs/verification/aws-end-to-end-<YYYY-MM-DD>.md
```

## Escalation

A failed check is not an incident unless it shows a security control not working on a live site: a Kyverno or Falco failure while aws.russetleaf.dev is up goes to [`incident-response.md`](https://github.com/russetleaf/russetleaf-gitops/blob/main/docs/runbooks/incident-response.md). A stack that does not come down goes to the [demo teardown runbook](demo-teardown-stuck.md).

## Related

- [Phase 3 plan, step 5.2](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/plan/#step-52-full-rehearsal-and-end-to-end-verification) (this check) and [step 4.2](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/plan/#step-42-cost-review) (the cost report)
- `tools/demo_stack.py` and `tools/demo_cost_report.py`, the [demo teardown runbook](demo-teardown-stuck.md), and the [AWS rollback drill](https://github.com/russetleaf/russetleaf-docs/blob/main/docs/runbooks/rollback-drill-eks.md), whose Part 1 check 4 follows
- References, checked again at the rehearsal: Grafana Tempo, [TraceQL](https://grafana.com/docs/tempo/latest/traceql/) (the `trace:id` intrinsic); W3C, [Trace Context](https://www.w3.org/TR/trace-context/) (the `traceparent` header); GitHub, [Manually running a workflow](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/manually-run-a-workflow) [Reviewing deployments](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/review-deployments), [Viewing workflow run history](https://docs.github.com/en/actions/how-tos/monitor-workflows/view-workflow-run-history), [Creating a pull request](https://docs.github.com/en/pull-requests/collaborating-with-pull-requests/proposing-changes-to-your-work-with-pull-requests/creating-a-pull-request) (**Branch**, **Compare & pull request**, **base**, **compare**, **Create pull request**; checked 2026-12-31), [Creating a pull request template for your repository](https://docs.github.com/en/communities/using-templates-to-encourage-useful-issues-and-pull-requests/creating-a-pull-request-template-for-your-repository), [Merging a pull request](https://docs.github.com/en/pull-requests/collaborating-with-pull-requests/incorporating-changes-from-a-pull-request/merging-a-pull-request) (**Squash and merge**, **Confirm squash and merge**) and [Commenting on a pull request](https://docs.github.com/en/pull-requests/collaborating-with-pull-requests/reviewing-changes-in-pull-requests/commenting-on-a-pull-request); AWS CLI, [`eks update-kubeconfig`](https://docs.aws.amazon.com/cli/latest/reference/eks/update-kubeconfig.html); Argo Rollouts, [kubectl plugin](https://argoproj.github.io/argo-rollouts/features/kubectl-plugin/) and [Analysis](https://argo-rollouts.readthedocs.io/en/stable/features/analysis/); Kubernetes, [`kubectl run`](https://kubernetes.io/docs/reference/kubectl/generated/kubectl_run/) (`--dry-run=server`); Kyverno, [ImageValidatingPolicy](https://kyverno.io/docs/policy-types/image-validating-policy/); Falco, [default rules](https://falco.org/docs/reference/rules/default-rules/); OpenCost, [API](https://opencost.io/docs/integrations/api/)
