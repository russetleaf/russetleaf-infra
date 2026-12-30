# RDS IAM spike

A throwaway root for the first task of Phase 3 step 1.6 (the step 1.6 spec, `docs/specs/phase-3/1.6-database-and-cache.md` in russetleaf-docs, approach 1). It answers two questions before `envs/aws` takes its database settings:

1. Does a pod log in to RDS Proxy with an IAM token over TLS, from PHP in the WordPress image? A failure takes the design's fallback, the plan's **Fail** branch.
2. Does the proxy log in to RDS for MariaDB with IAM in turn (`default_auth_scheme = "IAM_AUTH"`, end-to-end IAM)? Decision 2 was answered A: on a pass, `envs/aws` sets `rds_proxy_auth_scheme` to `IAM_AUTH` and has no `wordpress` secret; on a fail, `SECRETS`.

The results go into the Phase 3 decision log. The hand-off that the operator follows is written from this README as a setup guide in russetleaf-docs and checked by the verifier before it is handed over.

## What it builds

In russetleaf-aws, `us-east-1`, all tagged `Spike=rds-iam`, through the demo stack's own module [`rds-mariadb`](../../modules/rds-mariadb/README.md), so the spike tests the code the demo stack runs:

- **Database:** RDS for MariaDB `rl-aws-wordpress-test`, 11.4.13, single-AZ on `db.t4g.micro` (the smallest class), TLS required, IAM database authentication on, the master password managed by RDS in Secrets Manager under `alias/rl-aws-secrets`, storage under `alias/rl-aws-rds`; no restore.
- **Proxy:** RDS Proxy `rl-aws-wordpress-test`, `require_tls`, default authentication scheme `IAM_AUTH`, its role `rl-aws-rds-proxy-wordpress` with `rds-db:connect` on the instance's `wordpress` user and no secret.
- **Security groups:** `rl-use1-db-proxy` and `rl-use1-db`: the cluster security group to the proxy and, for the setup pod, to the instance (decision 8, B); the proxy to the instance.
- **Test roles, through EKS Pod Identity** in the namespace `wordpress-test`: `rl-aws-rds-iam-test` (service account `rds-iam-test`), `rds-db:connect` as `wordpress` through the proxy only; `rl-aws-db-setup-secrets` (service account `db-setup-test`), which reads only the master secret. The second takes the name of step 1.7's `db-setup` role, which the secrets key's policy lets decrypt, so the key's policy needs no change for the spike. **Pending the operator:** reusing the production name is a grant of the secrets key, the step 1.6 spec's pending decision 1 of 3 on the RDS IAM spike's access to the secrets key (recommendation B: a role of its own, `rl-aws-db-setup-test`, a reader of the key for the sitting only); the name stays until the operator answers. **Also pending:** both roles' trust admits `pods.eks.amazonaws.com` with `aws:SourceAccount` only, without the session-tag conditions that step 1.4's decision 6 (A) requires of the cluster's own Pod Identity roles; whether the spike's roles follow it is the same section's pending decision 3 of 3 (recommendation B: the cluster, `wordpress-test` and each role's service account in its trust), built as option A until answered. Its condition is also `aws:SourceAccount`, where step 0.2's decision 2 (A, decided) gives the cluster's Pod Identity roles `aws:SourceOrgId`; the trust is changed once decision 3 is answered.
- **Manifests applied by hand:** `manifests/wordpress-test.yaml` (the namespace, the service accounts and the PHP scripts), `manifests/db-setup-test.yaml` and `manifests/rds-iam-test.yaml`.

The names of the proxy's role and of the security groups are the demo stack's; the spike runs before the first demo and is destroyed in the same sitting, so the two never exist together.

## Before the spike

- **A cluster** in russetleaf-aws with the EKS Pod Identity agent, `rl-use1` by default (`cluster_name`): the Bottlerocket spike's cluster, or the demo stack's once step 1.4 is in `envs/aws`. Its VPC, two of its private subnets and its cluster security group are the inputs. The plan stops if a subnet is in `use1-az3`, the one zone of `us-east-1` where RDS Proxy does not run (Amazon RDS Proxy, quotas and limitations).
- **`envs/aws-edge` applied,** for `alias/rl-aws-rds` and `alias/rl-aws-secrets`. The operator's Identity Center role, which runs the spike, is in `secrets_key_extra_writer_arns` there, since RDS creates the master secret with the caller's permissions on the secrets key. **Pending the operator:** making that role a writer of the key is the step 1.6 spec's pending decision 2 of 3 on the RDS IAM spike's access to the secrets key (recommendation B: a writer for the spike's sitting only, removed after the destroy); this prerequisite changes with the answer.
- **GuardDuty RDS Protection** on (decision 3, A), so the spike's instance gets its login monitoring; the module refuses an engine before 11.4.10 either way.

## Running it

From `spikes/rds-iam`, with the profile `rl-aws-admin` signed in and `TF_VAR_state_passphrase` set from the Bitwarden item `OpenTofu russetleaf - state passphrase`:

```bash
export TF_VAR_aws_account_id="$(aws sts get-caller-identity --profile rl-aws-admin --query Account --output text)"
tofu init
tofu apply
```

Then the namespace, the endpoints and the setup pod, which creates the `wordpress` user with the AWS authentication plugin:

```bash
kubectl apply -f manifests/wordpress-test.yaml
kubectl -n wordpress-test create configmap rds-iam-spike \
  --from-literal=PROXY_ENDPOINT="$(tofu output -raw proxy_endpoint)" \
  --from-literal=INSTANCE_ADDRESS="$(tofu output -raw instance_address)" \
  --from-literal=MASTER_SECRET_ARN="$(tofu output -raw master_user_secret_arn)"
kubectl apply -f manifests/db-setup-test.yaml
kubectl -n wordpress-test wait --for=jsonpath='{.status.phase}'=Succeeded pod/db-setup-test --timeout=180s
kubectl -n wordpress-test logs db-setup-test -c php
```

The setup pod prints `PASS` for a refused login without TLS to the instance, `PASS` for the master user's login over TLS with the RDS CA bundle, `AWSAuthenticationPlugin` as `wordpress`'s plugin, and `SETUP PASSED`. Then the test:

```bash
kubectl apply -f manifests/rds-iam-test.yaml
kubectl -n wordpress-test wait --for=jsonpath='{.status.phase}'=Succeeded pod/rds-iam-test --timeout=180s
kubectl -n wordpress-test logs rds-iam-test -c php
aws rds describe-db-proxies --profile rl-aws-admin --region us-east-1 --db-proxy-name rl-aws-wordpress-test \
  --query 'DBProxies[0].[DefaultAuthScheme,length(Auth)]' --output text
```

**Pass:** `SPIKE PASSED`, with `PASS` for the IAM token through the proxy over TLS with the server's certificate verified (both questions at once: the pod's login to the proxy, and the proxy's IAM login to the database, since the proxy holds no secret), for the write and read through the proxy, for a refused login without TLS and for a refused plain password; and `describe-db-proxies` showing `IAM_AUTH` and `0` auth entries. A `FAIL` on the first line, with the setup passed, is recorded with the error it prints, which names the side that refused (the proxy refusing the pod's token, or the database refusing the proxy); the plan's **Fail** branch and decision 2's fallback follow. The `Ssl_cipher` line is information only: AWS says "SSL session variables are not set for SSL connections to a database using RDS Proxy", so it may be empty, and the step's acceptance criterion that asks for it is checked against this result.

## Cost

About **$0.05 an hour** while it exists, from AWS's public price list for `us-east-1` (read 2026-12-29), not counting the cluster:

| Item | Price | Per hour |
| --- | --- | --- |
| RDS for MariaDB `db.t4g.micro`, single-AZ | $0.016 an hour | $0.016 |
| RDS Proxy, billed per vCPU of the instance (2), with a 10-minute minimum | $0.015 per vCPU-hour | $0.030 |
| gp3 storage, 20 GiB | $0.115 per GiB-month | $0.003 |
| GuardDuty RDS Protection (decision 3's arithmetic) | about $1 per vCPU-month | $0.003 |
| The master user's secret in Secrets Manager | $0.40 per secret-month | $0.001 |
| **Total** | | **about $0.053** |

A burstable instance that runs out of CPU credits also pays $0.075 per vCPU-hour of surplus credits, which a short spike does not reach. A two-hour sitting costs about $0.11.

## Destroying it

In the same sitting, from `spikes/rds-iam`:

```bash
kubectl delete namespace wordpress-test
PREFIX="$(tofu output -raw final_snapshot_prefix)"
tofu destroy
aws rds describe-db-snapshots --profile rl-aws-admin --region us-east-1 --snapshot-type manual \
  --query "DBSnapshots[?starts_with(DBSnapshotIdentifier, '${PREFIX}-')].DBSnapshotIdentifier" --output text
```

`tofu destroy` takes the module's final snapshot, `rl-aws-wordpress-test-final-<yyyymmddthhmmssz>`, which the last command lists; it never matches the demo stack's `rl-aws-wordpress-final-*`. Delete it by the name listed:

```bash
aws rds delete-db-snapshot --profile rl-aws-admin --region us-east-1 --db-snapshot-identifier <name listed above>
aws resourcegroupstaggingapi get-resources --profile rl-aws-admin --region us-east-1 \
  --tag-filters Key=Spike,Values=rds-iam --query 'ResourceTagMappingList[].ResourceARN' --output text
```

**Expected:** the last command prints nothing once the snapshot's deletion finishes (it can take a few minutes; run it again until it prints nothing). Once the result is in the decision log, this folder is deleted in a pull request of its own.

## State

Local and encrypted with the passphrase of the other roots (`TF_VAR_state_passphrase`). CI validates and tests this root with a mocked provider and never plans or applies it.

## Tests

```bash
tofu -chdir=spikes/rds-iam init -backend=false
tofu -chdir=spikes/rds-iam test
```
