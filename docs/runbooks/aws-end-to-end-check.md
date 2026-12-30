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

**Before starting: the session, changing nothing.** A terminal with the clones of `russetleaf-infra` and `russetleaf-gitops` on `main`, the GitHub CLI signed in, `kubectl` with the Argo Rollouts plugin, and Slack open on `#rl-aws-alerts`, `#rl-security` and `#rl-costs`. The profile `rl-aws-admin` is russetleaf-aws with the `admin` permission set.

```bash
git -C ~/GitHub/russetleaf-infra branch --show-current
git -C ~/GitHub/russetleaf-gitops branch --show-current
aws sts get-caller-identity --profile rl-aws-admin --query Arn --output text | sed -E 's/::[0-9]{12}:/::<account>:/'
gh auth status
kubectl argo rollouts version --short
```

**Expected:** `main` twice; an ARN with `AWSReservedSSO_admin_`; `Logged in to github.com`; the plugin's version. If a clone is on another branch, stop: another session may be working in it.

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

    Then, in the browser, open [https://github.com/russetleaf/russetleaf-infra/actions/workflows/demo-up.yml](https://github.com/russetleaf/russetleaf-infra/actions/workflows/demo-up.yml) → **Run workflow** → **Use workflow from:** **Branch: main** → **Run workflow**. Open the new run, wait for its job **Apply envs/aws** to show **Waiting**, then **Review deployments** → tick `apply` → **Approve and deploy**. When the run ends, point `kubectl` at the new cluster and check the site:

    ```bash
    gh run list -R russetleaf/russetleaf-infra --workflow demo-up.yml --limit 1
    aws eks update-kubeconfig --region us-east-1 --name rl-use1 --alias rl-use1 --profile rl-aws-admin
    kubectl config current-context
    kubectl -n argocd get applications.argoproj.io -o custom-columns=NAME:.metadata.name,SYNC:.status.sync.status,HEALTH:.status.health.status
    curl -sS -o /dev/null -w '%{http_code}\n' https://aws.russetleaf.dev/
    AWS_PROFILE=rl-aws-admin python3 ~/GitHub/russetleaf-infra/tools/demo_stack.py age
    ```

    **Expected:** the run `completed` with `success`; `Added new context rl-use1 to <kubeconfig path>` (or `Updated context rl-use1 in <kubeconfig path>` if an entry already exists), then `rl-use1`; every Application `Synced` and `Healthy`; `200`; `Demo stack up since <time>`. In Slack, "aws.russetleaf.dev demo started" in `#rl-aws-alerts` and the kube-bench counts in `#rl-security`. An Application still `Progressing` is checked again after 2 minutes; one `OutOfSync` or `Degraded` after 5 minutes fails the check.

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

    1. **A good release:** a pull request in `russetleaf-gitops` on a branch `check/canary-good-<yyyymmdd>`, changing only the WordPress image digest in `overlays/aws` (the field step 3.1 sets) to a newer signed release of `russetleaf-wordpress`, merged once its checks pass at [https://github.com/russetleaf/russetleaf-gitops/pulls](https://github.com/russetleaf/russetleaf-gitops/pulls). Note the time of the merge, then send traffic so the analysis has requests to measure, and watch:

        ```bash
        for i in $(seq 1 600); do curl -sS -o /dev/null -w '%{http_code}\n' https://aws.russetleaf.dev/; sleep 0.5; done | sort | uniq -c
        kubectl argo rollouts get rollout wordpress -n wordpress
        kubectl -n wordpress get analysisrun --sort-by=.metadata.creationTimestamp
        ```

        **Expected:** after about 5 minutes, only `200` counts; the Rollout `Healthy` on the new revision; the newest `AnalysisRun` `Successful`.

    2. **A broken release:** a second pull request on a branch `check/canary-broken-<yyyymmdd>` that makes the new revision answer `500` on the home page, merged once its checks pass; how it is made follows the answer to [step 5.1b's decision 1](https://github.com/russetleaf/russetleaf-docs/blob/main/docs/specs/phase-3/5.1b-rollback-drill-on-eks.md#decisions) (pending the operator; recommended: a wrong value in the WordPress `ConfigMap` in `overlays/aws`, with the same signed image), and the rehearsal writes the change in here. Note the time of the merge, then send traffic and watch:

        ```bash
        for i in $(seq 1 600); do curl -sS -o /dev/null -w '%{http_code}\n' https://aws.russetleaf.dev/; sleep 0.5; done | sort | uniq -c
        kubectl argo rollouts get rollout wordpress -n wordpress
        kubectl -n wordpress get analysisrun --sort-by=.metadata.creationTimestamp
        curl -sS -o /dev/null -w '%{http_code}\n' https://aws.russetleaf.dev/
        ```

        **Expected:** counts of `200` and `500`, the `500` share about the canary's weight; the Rollout `Degraded`, with `RolloutAborted` and the stable revision serving all traffic; the newest `AnalysisRun` `Failed`; then `200`. If the analysis passes, run `kubectl argo rollouts abort wordpress -n wordpress` and record that the check failed.

    3. **Revert the broken release in Git,** since an aborted Rollout still holds it in `spec.template` and would try it again: a pull request that reverts the one in step 2 (`git revert <merge commit>` on a branch `check/revert-canary-broken-<yyyymmdd>`), merged once its checks pass. Then:

        ```bash
        kubectl argo rollouts get rollout wordpress -n wordpress
        ```

        **Expected:** `Healthy` on the good release from step 1.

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

8. **`demo-down`:** the stack is removed, nothing is left running, and the offline page returns. In the browser, open [https://github.com/russetleaf/russetleaf-infra/actions/workflows/demo-down.yml](https://github.com/russetleaf/russetleaf-infra/actions/workflows/demo-down.yml) → **Run workflow** → **Use workflow from:** **Branch: main** → **Run workflow**; open the new run, then **Review deployments** → tick `apply` → **Approve and deploy**. When the run ends, stop the clock and check:

    ```bash
    gh run list -R russetleaf/russetleaf-infra --workflow demo-down.yml --limit 1
    echo "stack time: $(( ($(date -u +%s) - $(cat ~/.local/state/russetleaf/aws-e2e-start)) / 60 )) minutes"
    AWS_PROFILE=rl-aws-admin python3 ~/GitHub/russetleaf-infra/tools/demo_stack.py leftovers
    curl -sS -o /dev/null -w '%{http_code}\n' https://aws.russetleaf.dev/
    rm ~/.local/state/russetleaf/aws-e2e-start
    ```

    The leftovers check waits 2 minutes, and asks again up to twice, 2 minutes apart, while anything is listed, since the Tagging API goes on listing what was just deleted for a while. **Expected:** the run `completed` with `success`; `stack time: <n> minutes`, with `<n>` under 60; `0 leftover(s) tagged Stack=demo` (the final snapshot and the EKS key pending deletion show as `kept`); `503`. In Slack, only "aws.russetleaf.dev demo stopped" with the run time in `#rl-aws-alerts`, and no alert noise. A run that failed, or any leftover, goes to the [demo teardown runbook](demo-teardown-stuck.md).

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
- References, checked again at the rehearsal: Grafana Tempo, [TraceQL](https://grafana.com/docs/tempo/latest/traceql/) (the `trace:id` intrinsic); W3C, [Trace Context](https://www.w3.org/TR/trace-context/) (the `traceparent` header); GitHub, [Manually running a workflow](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/manually-run-a-workflow) and [Reviewing deployments](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/review-deployments); AWS CLI, [`eks update-kubeconfig`](https://docs.aws.amazon.com/cli/latest/reference/eks/update-kubeconfig.html); Argo Rollouts, [kubectl plugin](https://argoproj.github.io/argo-rollouts/features/kubectl-plugin/) and [Analysis](https://argo-rollouts.readthedocs.io/en/stable/features/analysis/); Kubernetes, [`kubectl run`](https://kubernetes.io/docs/reference/kubectl/generated/kubectl_run/) (`--dry-run=server`); Kyverno, [ImageValidatingPolicy](https://kyverno.io/docs/policy-types/image-validating-policy/); Falco, [default rules](https://falco.org/docs/reference/rules/default-rules/); OpenCost, [API](https://opencost.io/docs/integrations/api/)
