# Runbook: demo teardown stuck

> [!WARNING]
> **Draft until rehearsed.** Written ahead of [Phase 3 step 5.1](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/plan/#step-51-demo-workflows), before `envs/aws`, the `demo-down` workflow and the demo's EKS cluster exist. The commands come from the AWS CLI and Kubernetes references listed in [Related](#related), and are checked again, with each expected output, at the step's rehearsal (a tagged test resource left outside OpenTofu before `demo-down`, found and removed by following this runbook); the [runbook index](https://docs.russetleaf.dev/runbooks/) records the date. Until then, read each command's output before acting on it.

- **Alert:** none: a runbook for a situation, not an alert (the hourly safety net and the `demo-down` final check post to `#rl-costs` and `#rl-critical`)
- **Severity:** warning
- **Components:** the `demo-down` workflow, `envs/aws`, the AWS Load Balancer Controller, the Amazon VPC CNI, Karpenter, `tools/demo_stack.py`
- **Related decisions:** [ADR 3006](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/adr/3006-on-demand-demo-stack/) (the on-demand demo stack), [ADR 1046](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1046-incident-response-and-runbook-index/) (runbooks)

## Summary

`demo-down` removes the demo stack in order: it suspends Argo CD's auto-sync, deletes the Applications in reverse order, waits (with timeouts) until the ALB, the `origin.aws.russetleaf.dev` record and the Karpenter nodes are gone, runs `tofu destroy` in `envs/aws`, and finally lists anything still tagged `Stack=demo`. Resources that controllers in the cluster created, rather than OpenTofu, are the usual cause of a hang: once the cluster is gone, nothing deletes them, and they hold the subnets, security groups and VPC that `tofu destroy` must remove. The stack costs about $0.70 an hour while any of it runs, so a stuck teardown is fixed the same day.

## Symptoms

- The `demo-down` run fails on a timeout ("waiting for the ALB", "waiting for Karpenter nodes") or in `tofu destroy`, with an error such as `DependencyViolation` on a subnet, security group or VPC.
- The run's final check fails: `tools/demo_stack.py leftovers` printed `leftover:` lines and `N leftover(s) tagged Stack=demo`.
- The hourly safety net posts that the demo stack has run longer than its limit, after a `demo-down` that was thought to have finished.
- The next day's cost report shows costs tagged `Stack=demo` on days without the cluster.

## Impact

Money, not service: aws.russetleaf.dev is a demo, and the always-on edge serves the offline page whenever the origin is gone. A leftover NAT gateway, load balancer or instance keeps charging until it is removed. SEV3 in [`incident-response.md`](https://github.com/russetleaf/russetleaf-gitops/blob/main/docs/runbooks/incident-response.md); no incident thread is needed unless the cost runs past a day or a resource cannot be deleted.

## Checks

**Before starting.** Check the forensic hold first: while any resource of the stack is tagged `ForensicHold=true` ([Phase 3 step 5.1c](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/plan/#step-51c-forensic-hold-and-forensics-drill-on-eks)), nothing in it is deleted; the hold is released by the compromised-container runbook's release steps, never by this one. Then sign in, in a terminal, with the profile `rl-aws-admin` (russetleaf-aws, the `admin` permission set): `aws sso login --sso-session russetleaf` opens the AWS access portal, whose address is in the Bitwarden item `AWS Identity Center russetleaf - operator login`; it asks for the Identity Center user's name and then its password, both from that item, then a YubiKey touch, then approval on the screen for the client whose name begins with `botocore-client-`.

1. **Check the sign-in and the clone:**

    ```bash
    aws sts get-caller-identity --profile rl-aws-admin --query Arn --output text
    git -C ~/GitHub/russetleaf-infra branch --show-current
    ```

    Expected: an ARN with `AWSReservedSSO_admin_`, then `main`.

2. **List what is left,** from the clone, with the profile's credentials:

    ```bash
    AWS_PROFILE=rl-aws-admin python3 ~/GitHub/russetleaf-infra/tools/demo_stack.py leftovers --settle-seconds 0 --attempts 1
    ```

    The two options skip the waits `demo-down`'s final check makes for the Tagging API to stop listing what was just deleted; a resource deleted in the last hour or so (a terminated instance, for example) can still be listed, so check such a line against its own service before acting on it. Expected: one `leftover:` line per resource still tagged `Stack=demo`, `kept:` lines for the RDS final snapshot and a KMS key pending deletion (both meant to outlive the demo), and any `forensic hold:` line (stop here if one appears). The Resource Groups Tagging API finds only resources that carry the tag: those the Load Balancer Controller and Karpenter create carry it only through their own tag settings, and network interfaces the VPC CNI creates may carry none. So also list what is left in the VPC itself.

3. **Find the VPC and what is in it** (the VPC is the last thing `tofu destroy` deletes, so it is still there while anything blocks it):

    ```bash
    aws ec2 describe-vpcs --profile rl-aws-admin --region us-east-1 --filters Name=tag:Stack,Values=demo --query 'Vpcs[].VpcId' --output text
    ```

    Expected: one VPC ID, written `<vpc-id>` below; none means `tofu destroy` already removed the network, and only the step 2 leftovers remain. Then, with that ID:

    ```bash
    aws elbv2 describe-load-balancers --profile rl-aws-admin --region us-east-1 --query "LoadBalancers[?VpcId=='<vpc-id>'].[LoadBalancerName,LoadBalancerArn]" --output text
    aws elbv2 describe-target-groups --profile rl-aws-admin --region us-east-1 --query "TargetGroups[?VpcId=='<vpc-id>'].[TargetGroupName,TargetGroupArn]" --output text
    aws ec2 describe-instances --profile rl-aws-admin --region us-east-1 --filters Name=vpc-id,Values=<vpc-id> Name=instance-state-name,Values=pending,running,stopping,stopped --query 'Reservations[].Instances[].[InstanceId,State.Name]' --output text
    aws ec2 describe-network-interfaces --profile rl-aws-admin --region us-east-1 --filters Name=vpc-id,Values=<vpc-id> --query 'NetworkInterfaces[].[NetworkInterfaceId,Status,InterfaceType,Description]' --output text
    aws ec2 describe-security-groups --profile rl-aws-admin --region us-east-1 --filters Name=vpc-id,Values=<vpc-id> --query 'SecurityGroups[].[GroupId,GroupName]' --output text
    ```

    Expected: once the stack is gone, all five print nothing but the VPC's `default` security group. Each line that remains is a cause from the next section.

4. **If the cluster still exists,** check what holds the deletion inside it, from a machine the cluster's endpoint accepts (the on-premises runners, or the workstation when step 1.4's endpoint settings allow it):

    ```bash
    aws eks list-clusters --profile rl-aws-admin --region us-east-1 --output text
    kubectl get ingress -A
    kubectl get nodeclaims
    kubectl get nodes
    ```

    Expected while stuck: an Ingress or NodeClaim with a deletion timestamp that does not go away; `kubectl get <kind> <name> -o jsonpath='{.metadata.finalizers}'` shows the finalizer holding it (the Load Balancer Controller's on an Ingress, Karpenter's on a NodeClaim).

## Likely causes

1. **A load balancer or target groups left by the AWS Load Balancer Controller:** the Ingress was deleted after the controller, or the controller could not finish, so the ALB keeps its network interfaces and security groups in the VPC.
2. **Network interfaces left by the VPC CNI** in the `available` state after their instances ended; they hold subnets and security groups.
3. **Karpenter nodes not terminating:** a NodeClaim held by its finalizer because a pod cannot be evicted (a PodDisruptionBudget, or `karpenter.sh/do-not-disrupt`), or the controller was removed before its nodes.
4. **Finalizers on Ingresses or NodeClaims** whose controller is already gone, so the object never leaves and `demo-down`'s wait times out.
5. **Security groups still referenced** by a network interface or by another group's rule, so neither the group nor the VPC can be deleted.
6. **A resource created outside OpenTofu** (by hand, or by a test) that OpenTofu does not know, so `tofu destroy` never deletes it.

## Fixes

Delete in dependency order, re-running the step 3 list after each fix: what is in the cluster first, then load balancers and target groups, then instances, then network interfaces, then security groups, and `tofu destroy` last, which removes the NAT gateways, subnets and VPC it created. Every deletion here is a **command**, recorded in the incident thread when there is one, and not **reversible**: the stack is rebuilt by the next `demo-up`, so nothing deleted is needed again. A command never deletes the RDS final snapshot, the RDS KMS key (`alias/rl-aws-rds`, in `envs/aws-edge`), or anything in the always-on edge (`Stack=edge`).

1. **While the cluster exists, let the controllers finish:** delete the remaining Ingresses (`kubectl delete ingress <name> -n <namespace>`) and wait; the Load Balancer Controller deletes their ALB and target groups. Remove a finalizer only once its AWS resource is confirmed gone in step 3, since a finalizer removed early leaves that resource behind for good:

    ```bash
    kubectl patch ingress <name> -n <namespace> --type merge -p '{"metadata":{"finalizers":null}}'
    kubectl patch nodeclaim <name> --type merge -p '{"metadata":{"finalizers":null}}'
    ```

    **Risk:** low once the AWS resource is gone; otherwise it orphans the resource.

2. **Delete a load balancer, then its target groups:**

    ```bash
    aws elbv2 delete-load-balancer --profile rl-aws-admin --region us-east-1 --load-balancer-arn <load balancer ARN>
    aws elbv2 delete-target-group --profile rl-aws-admin --region us-east-1 --target-group-arn <target group ARN>
    ```

    A target group in use by a listener cannot be deleted, so the load balancer goes first. **Risk:** low; the edge serves the offline page while the origin is gone.

3. **Terminate a node instance** that Karpenter left running:

    ```bash
    aws ec2 terminate-instances --profile rl-aws-admin --region us-east-1 --instance-ids <instance ID>
    ```

    Expected: `shutting-down`, then the instance's network interfaces are released. Skip an instance with termination protection: protection is set only during a forensic hold, which this runbook never overrides.

4. **Delete a network interface** in the `available` state (one `in-use` belongs to something still running, which is found and removed first):

    ```bash
    aws ec2 delete-network-interface --profile rl-aws-admin --region us-east-1 --network-interface-id <interface ID>
    ```

5. **Delete a security group** once nothing uses it (the first command prints nothing), never the VPC's `default` group, which goes with the VPC:

    ```bash
    aws ec2 describe-network-interfaces --profile rl-aws-admin --region us-east-1 --filters Name=group-id,Values=<group ID> --query 'NetworkInterfaces[].NetworkInterfaceId' --output text
    aws ec2 delete-security-group --profile rl-aws-admin --region us-east-1 --group-id <group ID>
    ```

    A `DependencyViolation` means another group's rule still refers to it: delete the referring group first, or that rule (`aws ec2 revoke-security-group-ingress`).

6. **Re-run `tofu destroy`** once step 3 shows only what OpenTofu created: re-run the `demo-down` workflow (**Actions** → `demo-down` → **Run workflow**, **Branch:** `main`, **Run workflow**, then the run's **Review deployments** → `apply` → **Approve and deploy**). Expected: the run ends with `0 leftover(s)`. This depends on a requirement on `demo-down` that is pending the operator (a scope addition to step 5.1, in the [step 5.1 spec](https://docs.russetleaf.dev/specs/phase-3/5.1-demo-workflows/#decisions)); if approved, step 5.1 builds it and its test checks it: a re-run after a partial teardown resumes at `tofu destroy`, so each step before it passes when its work is already done or cannot apply. The logical dump in particular is skipped, with a warning in the run, when the RDS instance no longer exists (`aws rds describe-db-instances` returns `DBInstanceNotFound`), since the final snapshot `tofu destroy` took already holds the data; the silence, the heartbeat pause and the Argo CD steps pass when the cluster is gone, and the waits pass when what they wait for is gone. `envs/aws` is applied and destroyed only by the demo workflows ([Phase 3 step 1.9](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/plan/#step-19-russetleaf-infra-ci-for-aws)), never from the workstation, so `demo-down` is the only way to run `tofu destroy`; until the re-run works this way, the stuck teardown goes to [Escalation](#escalation).

7. **A tagged resource OpenTofu does not know** (cause 6) is deleted with its own service's delete command, after recording in the incident thread what it was and who made it.

**Confirm the cost has stopped:** step 2 prints `0 leftover(s)`, step 3 prints nothing for the VPC (or no VPC), `aws eks list-clusters` lists no demo cluster, and the next day's `demo-cost-report` shows no costs tagged `Stack=demo` beyond the final snapshot's storage.

## Escalation

Declare an incident ([`incident-response.md`](https://github.com/russetleaf/russetleaf-gitops/blob/main/docs/runbooks/incident-response.md)) when a resource cannot be deleted after the fixes above, or the stack has cost more than a day's running. A resource AWS refuses to delete (an interface stuck `in-use` with no owner, for example) goes to AWS Support from the russetleaf-aws account. A leftover with `ForensicHold=true` goes to the compromised-container runbook.

## Related

- [Phase 3 plan, step 5.1](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/plan/#step-51-demo-workflows) (the demo workflows and this runbook) and [step 5.1c](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/plan/#step-51c-forensic-hold-and-forensics-drill-on-eks) (the forensic hold)
- `tools/demo_stack.py` (`leftovers` and `age`), the [OpenTofu state runbook](opentofu-state.md), the [AWS end-to-end check](aws-end-to-end-check.md)
- AWS CLI references: [`resourcegroupstaggingapi get-resources`](https://docs.aws.amazon.com/cli/latest/reference/resourcegroupstaggingapi/get-resources.html), [`elbv2 delete-load-balancer`](https://docs.aws.amazon.com/cli/latest/reference/elbv2/delete-load-balancer.html), [`elbv2 delete-target-group`](https://docs.aws.amazon.com/cli/latest/reference/elbv2/delete-target-group.html), [`ec2 terminate-instances`](https://docs.aws.amazon.com/cli/latest/reference/ec2/terminate-instances.html), [`ec2 delete-network-interface`](https://docs.aws.amazon.com/cli/latest/reference/ec2/delete-network-interface.html), [`ec2 delete-security-group`](https://docs.aws.amazon.com/cli/latest/reference/ec2/delete-security-group.html); Kubernetes: [Finalizers](https://kubernetes.io/docs/concepts/overview/working-with-objects/finalizers/); checked again at the rehearsal
