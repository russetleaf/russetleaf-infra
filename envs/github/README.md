# The `envs/github` root

The `russetleaf` GitHub organization's settings as code (Phase 1 step 2.4, [spec](https://docs.russetleaf.dev/specs/phase-1/2.4-russetleaf-infra-ci/)): the Actions policy and allow-list, the default workflow token, each repo's ruleset `main` and its environments, imported from what the [GitHub organization guide](https://docs.russetleaf.dev/phase-1-russetleaf-dev/setup/github-organization/) set by hand. A change to these settings is made here, in a pull request, never on GitHub's settings pages; the weekly `opentofu-drift` plan reports one made by hand.

Not managed here: the repos themselves, among them the private `russetleaf-onprem-jobs` (step 5.5), created by hand; each repo's merge settings and its secret scanning and push protection, which the provider manages only through `github_repository` with Contents: Read and write (decision 3); the environments' secrets and variables; the runner groups and the fork-approval policy, set by hand in the GitHub organization guide, since the provider has no argument for the policy and the runner groups need an organization permission no other step uses; the organization's own settings (`github_organization_settings`, which needs the billing email and resets every field not set).

## Files

- `versions.tf`: OpenTofu and the GitHub provider, the S3 backend (`envs/github/terraform.tfstate`, the state key by its alias), and the state and plan encryption ([ADR 1054](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1054-opentofu-state-and-plan-encryption/)).
- `providers.tf`: the GitHub provider, signed in as a GitHub App from `var.github_app`.
- `variables.tf`: the state passphrase and the app's ID, installation ID and key, both set by CI from Secrets Manager; and `agent_push_app_id`, the App ID of the GitHub App `russetleaf-agent-push`, which is not a secret: CI sets it from the repository's Actions variable `AGENT_PUSH_APP_ID`. It has no default, so no plan of this root runs until the operator has created the App and set the variable ([agent push credential spec](https://docs.russetleaf.dev/specs/phase-1/agent-push-credential/)).
- `actions.tf`: the Actions policy, the allow-list and the default workflow token.
- `rulesets.tf`: each repo's ruleset `main`, with its required checks; the agent push credential's four rulesets in each repository the App `russetleaf-agent-push` is installed on (`agent-branches`, `agent-branch-rules`, `main-updates`, `tags`), which hold the App to `agent/**/*` branches; and the private repository `russetleaf-agent-state`'s rulesets (signed commits on `main`, which takes direct pushes, and no workflow files), the repository itself having been created by hand.
- `environments.tf`: each repo's environments and their `main` deployment policies, and russetleaf-infra's `plan` environment, open to every branch, whose runs the operator approves: apart from the `opentofu-drift` workflow on `main`, only its jobs can assume the plan role, which reads the state passphrase; and, created rather than imported, `russetleaf-gitops`'s `dispatch` environment (step 5.5), holding the dispatch App's key, and its `promotion` environment (step 5.7), holding the promotion App's second key, each deploying only from `main`.

## How it runs

Only in CI (`.github/workflows/`), never from the workstation:

- **`opentofu-pr`:** on a pull request, the plan role in russetleaf-shared-services reads the state passphrase and the key of the read-only app `russetleaf-opentofu-read`, plans, comments the plan's text and, when there are changes, uploads the saved plan (encrypted) as the artifact `tfplan-github`, kept 7 days.
- **The plan's checks,** in the same job: `tools/check_plan.py` (every AWS resource tagged `Project`, `Site` and `Env`; only `us-east-1` and `us-west-2`; each policy through IAM Access Analyzer's `validate-policy`, `check-no-public-access` and `check-no-new-access`) and Checkov on the plan with the repo's own policies in `.checkov/`. The plan's JSON, which holds sensitive values in clear, is deleted after them, never uploaded.
- **`opentofu-apply`:** after the merge, finds that pull request's last successful `opentofu-pr` run and, when its plan had changes, waits for the operator's approval in the `apply` environment; the apply role reads the key of `russetleaf-opentofu` and applies exactly that saved plan.

The workflows read the role ARNs from the Actions secrets `AWS_ROLE_PLAN_SHARED` (repository) and `AWS_ROLE_APPLY_SHARED` (the `apply` environment), so account IDs stay out of the public logs.
