# Runbook: AWS end-to-end check

> [!WARNING]
> **Draft until rehearsed.** Written ahead of [Phase 3 step 5.2](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/plan/#step-52-full-rehearsal-and-end-to-end-verification), before the demo stack, its workflows and its in-cluster services exist. Service names, ports and policy names in the commands are those the earlier Phase 3 steps plan, and are confirmed against the running stack at the rehearsal, which fixes this runbook wherever it differed; the [runbook index](https://docs.russetleaf.dev/runbooks/) records the date. Until then, read each command's output before relying on it.

- **Alert:** none: a runbook for a check, not an alert
- **Severity:** warning
- **Components:** the always-on edge (`envs/aws-edge`), the demo stack (`envs/aws`), the `demo-up` and `demo-down` workflows, Argo CD, Tempo, Argo Rollouts, Kyverno, Falco, OpenCost
- **Related decisions:** [ADR 3006](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/adr/3006-on-demand-demo-stack/) (the on-demand demo stack), [ADR 1012](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1012-opencost-and-aws-billing/) (OpenCost and AWS billing), [ADR 1046](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1046-incident-response-and-runbook-index/) (runbooks)

## Summary

An ordered list of checks across the whole AWS stack, each with its expected result, from the offline page through `demo-up`, tracing, progressive delivery, admission policy, runtime security and cost, to `demo-down` and the offline page again. Run after bringing the stack up for verification, and after significant changes to it. Every check passes within an hour of stack time, which at about $0.90 an hour keeps a full run near $1; each run is filed as a dated verification record.

## Symptoms

Not an alert. Run it when step 5.2's rehearsal or verification is due, or after a significant change to `envs/aws`, `envs/aws-edge` or the AWS overlays in `russetleaf-gitops`.

## Impact

A failed check means the AWS demo does not show what the project claims for it. The check itself costs stack time: if it stops partway, `demo-down` (check 8) still runs, so the stack is never left up; a stuck teardown goes to the [demo teardown runbook](demo-teardown-stuck.md).

## Checks

**Before starting:** a terminal with the clone on `main`, signed in to AWS with the profile `rl-aws-admin` (russetleaf-aws, the `admin` permission set: `aws sso login --sso-session russetleaf`, the AWS access portal's address and the Identity Center user's name and password in the Bitwarden item `AWS Identity Center russetleaf - operator login`, then a YubiKey touch, then approval for the client whose name begins with `botocore-client-`), the GitHub CLI signed in, and Slack open on `#rl-aws-alerts`, `#rl-security` and `#rl-costs`. Write down the time at each check: the verification record needs the stack time used.

```bash
git -C ~/GitHub/russetleaf-infra branch --show-current
aws sts get-caller-identity --profile rl-aws-admin --query Arn --output text
gh auth status
```

Expected: `main`, an ARN with `AWSReservedSSO_admin_`, and `Logged in to github.com`.

1. **Offline page:** while the stack is down, aws.russetleaf.dev serves the offline page with status 503:

    ```bash
    AWS_PROFILE=rl-aws-admin python3 ~/GitHub/russetleaf-infra/tools/demo_stack.py age
    curl -sS -o /dev/null -w '%{http_code}\n' https://aws.russetleaf.dev/
    curl -sS https://aws.russetleaf.dev/ | grep -c 'russetleaf.dev'
    ```

    Expected: `Demo stack down`, then `503`, then a count of at least `1` (the page links to russetleaf.dev).

2. **`demo-up`:** the stack comes up, Argo CD syncs, and aws.russetleaf.dev returns 200. In GitHub: **Actions** → `demo-up` → **Run workflow**, **Branch:** `main`, **Run workflow**; then the run's **Review deployments** → `apply` → **Approve and deploy**. Then:

    ```bash
    gh run list -R russetleaf/russetleaf-infra --workflow demo-up.yml --limit 1
    curl -sS -o /dev/null -w '%{http_code}\n' https://aws.russetleaf.dev/
    AWS_PROFILE=rl-aws-admin python3 ~/GitHub/russetleaf-infra/tools/demo_stack.py age
    ```

    Expected: the run `completed` with `success`; `200`; `Demo stack up since <time>`, the start the stack time is measured from. In Slack, "aws.russetleaf.dev demo started" in `#rl-aws-alerts` and the kube-bench counts in `#rl-security`.

3. **Tracing:** a page request sent with a known trace header produces that trace in Tempo, covering WordPress, the database and the cache. Send the request with a W3C `traceparent` header whose trace ID is made here and printed, so the trace found is the one this request started, not another visitor's:

    ```bash
    trace_id="$(openssl rand -hex 16)"
    span_id="$(openssl rand -hex 8)"
    echo "trace ID: ${trace_id}"
    curl -sS -o /dev/null -w '%{http_code}\n' -H "traceparent: 00-${trace_id}-${span_id}-01" https://aws.russetleaf.dev/
    ```

    Expected: the trace ID (32 hexadecimal characters) and `200`. Write the trace ID down for the record. The header reaches WordPress only if the CloudFront origin request policy forwards `traceparent` (step 1.2) and WordPress's OpenTelemetry instrumentation reads the W3C trace context (step 3.1); the rehearsal confirms both. Then open Grafana by port-forward (there is no Cloudflare Access on this site), from a machine the cluster's endpoint accepts:

    ```bash
    kubectl -n monitoring port-forward svc/grafana 3000:80
    ```

    In Grafana (`http://localhost:3000`): **Explore** → the Tempo data source → **TraceQL**, the query below with the trace ID written down in place of `<trace ID>`, **Run query**, and open the trace.

    ```text
    { trace:id = "<trace ID>" }
    ```

    Expected: exactly one trace with that ID, whose spans include the WordPress request, its database queries through RDS Proxy and its object-cache calls to Valkey. No trace with that ID means the header was dropped on the way (CloudFront, the ALB or the instrumentation), which fails the check even if other traces exist.

4. **Progressive delivery:** an Argo Rollouts canary promotes on passing analysis and aborts on failing analysis. Release a new WordPress version through the normal promotion pull request in `russetleaf-gitops`, then watch it:

    ```bash
    kubectl argo rollouts get rollout wordpress -n wordpress --watch
    ```

    Expected: the steps advance, the CloudWatch analysis runs `Successful`, and the rollout ends `Healthy` on the new revision. Then a version built to fail its analysis: the analysis turns `Failed`, and the rollout is `Degraded` with the stable revision still serving.

5. **Admission policy:** Kyverno rejects an unsigned image. A server-side dry run passes through admission without creating anything:

    ```bash
    kubectl run unsigned-check -n wordpress --image=<unsigned image> --dry-run=server
    ```

    `<unsigned image>` is an image under `ghcr.io/russetleaf/`, pinned by digest, that carries no signature: the one [Phase 1 step 6.1](https://docs.russetleaf.dev/phase-1-russetleaf-dev/plan/#step-61-kyverno)'s enforce-mode test rejects, whose name the rehearsal writes in here. Expected: the request is denied, and the message names Kyverno's image-verification policy (not the registry or `:latest` policy, which would mean the image was wrong for the check).

6. **Runtime security:** a shell in a WordPress pod raises a Falco alert in Slack:

    ```bash
    kubectl exec -it -n wordpress deploy/wordpress -c wordpress -- sh -c 'exit 0'
    ```

    Expected: within a minute, a Falco alert in `#rl-security` for a terminal shell in a container, naming the pod, the namespace and the cluster `rl-use1`.

7. **Cost:** OpenCost shows the namespaces' costs for the session:

    ```bash
    kubectl -n opencost port-forward svc/opencost 9003:9003
    ```

    Then, in a second terminal:

    ```bash
    curl -sS 'http://localhost:9003/allocation/compute?window=today&aggregate=namespace' | jq '.data[0] | map_values(.totalCost)'
    ```

    Expected: a cost for each namespace (`wordpress`, `monitoring` and the others) above zero. Record the total, to compare with the Cost Explorer figure that the next day's `demo-cost-report` posts.

8. **`demo-down`:** the stack is removed, nothing is left running, and the offline page returns. **Actions** → `demo-down` → **Run workflow**, **Branch:** `main`, **Run workflow**; then **Review deployments** → `apply` → **Approve and deploy**. Then:

    ```bash
    gh run list -R russetleaf/russetleaf-infra --workflow demo-down.yml --limit 1
    AWS_PROFILE=rl-aws-admin python3 ~/GitHub/russetleaf-infra/tools/demo_stack.py leftovers
    curl -sS -o /dev/null -w '%{http_code}\n' https://aws.russetleaf.dev/
    ```

    The leftovers check waits 2 minutes, and asks again up to twice, 2 minutes apart, while anything is listed, since the Tagging API goes on listing what was just deleted for a while. Expected: the run `completed` with `success`; `0 leftover(s) tagged Stack=demo` (the final snapshot and the EKS key pending deletion show as `kept`); `503`. In Slack, only "aws.russetleaf.dev demo stopped" with the run time in `#rl-aws-alerts`, and no alert noise.

## Likely causes

A failed check points to the step that built what it tests:

1. **Offline page or `demo-up`:** the CloudFront edge and the origin record ([step 1.2](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/plan/#step-12-always-on-edge-envsaws-edge)), or the demo workflows ([step 5.1](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/plan/#step-51-demo-workflows)).
2. **Tracing, admission or runtime security:** the shared platform services on AWS ([step 2.4](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/plan/#step-24-shared-platform-services-on-aws)).
3. **Progressive delivery:** the WordPress AWS overlay ([step 3.1](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/plan/#step-31-wordpress-aws-overlay)) and its CloudWatch analysis.
4. **Cost:** OpenCost on AWS (step 2.4) and its pricing settings.
5. **`demo-down`:** see the [demo teardown runbook](demo-teardown-stuck.md).

## Fixes

Each failed check is fixed in Git, through a pull request to the repository that holds what failed (a **Git change**), and the check is run again; a fix that needs the stack up is made during the same session when it fits in the hour, and otherwise after `demo-down`, at the next session. A difference between this runbook and the running stack (a service name, a port, a message) is fixed in this runbook in the same session. After the run, file the **dated verification record** in this repository's `docs/`, under the name the naming standard sets for it (proposed: `docs/verification/aws-end-to-end-<YYYY-MM-DD>.md`, pending the operator's decision in [Phase 3 step 5.2](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/plan/#step-52-full-rehearsal-and-end-to-end-verification)): each check's result and its evidence (a command's output, a Slack message's time, check 3's trace ID), the stack time used (from check 2's start to check 8's end), OpenCost's total from check 7, and the session's cost from the next day's `demo-cost-report`; link it from the decision log. The record is published in a public repository, so before it is committed, every AWS account ID, IP address and ARN in it is masked (`<account-id>`, `<address>`, and each ARN with its account ID masked), as step 5.2's spec requires and the [security policy](https://docs.russetleaf.dev/security/policy/#why-account-ids-are-not-published) sets. The search below, run from the clone's top folder, prints nothing for a record ready to commit:

```bash
grep -nE '[0-9]{12}|arn:aws|([0-9]{1,3}\.){3}[0-9]{1,3}' docs/verification/aws-end-to-end-<YYYY-MM-DD>.md
```

## Escalation

A failed check is not an incident unless it shows a security control not working on a live site: a Kyverno or Falco failure while aws.russetleaf.dev is up goes to [`incident-response.md`](https://github.com/russetleaf/russetleaf-gitops/blob/main/docs/runbooks/incident-response.md). A stack that does not come down goes to the [demo teardown runbook](demo-teardown-stuck.md).

## Related

- [Phase 3 plan, step 5.2](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/plan/#step-52-full-rehearsal-and-end-to-end-verification) (this check) and [step 4.2](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/plan/#step-42-cost-review) (the cost report)
- `tools/demo_stack.py` and `tools/demo_cost_report.py`, the [demo teardown runbook](demo-teardown-stuck.md)
- References, checked again at the rehearsal: Grafana Tempo, [TraceQL](https://grafana.com/docs/tempo/latest/traceql/) (the `trace:id` intrinsic); W3C, [Trace Context](https://www.w3.org/TR/trace-context/) (the `traceparent` header); Argo Rollouts, [kubectl plugin](https://argoproj.github.io/argo-rollouts/features/kubectl-plugin/); Kubernetes, [`kubectl run`](https://kubernetes.io/docs/reference/kubectl/generated/kubectl_run/) (`--dry-run=server`); OpenCost, [API](https://opencost.io/docs/integrations/api/)
