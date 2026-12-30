# Instructions for working in `russetleaf-infra`

This repo holds the project's OpenTofu code: one root module per environment, with shared modules. These instructions apply to anyone working here, people and coding agents alike; `CLAUDE.md` imports this file so Claude Code reads it at the start of every session.

The rules shared by every RussetLeaf repo are in [russetleaf-docs' AGENTS.md](https://github.com/russetleaf/russetleaf-docs/blob/main/AGENTS.md); read them before working here.

## Working in the repo

- **Where documents go:** this repo's `docs/` holds what belongs with this repo's code, and `russetleaf-docs` the plans, ADRs and setup guides.

## Layout

- **Root modules:** `bootstrap/` (the state bucket, the state passphrase and the GitHub OIDC roles; [its README](bootstrap/README.md)), `envs/github`, `envs/onprem`, `envs/org` and `envs/security`, each with its own README ([step 2.1 spec](https://docs.russetleaf.dev/specs/phase-1/2.1-opentofu-bootstrap/), [step 2.1b spec](https://docs.russetleaf.dev/specs/phase-1/2.1b-organization-security-services/), [step 2.4 spec](https://docs.russetleaf.dev/specs/phase-1/2.4-russetleaf-infra-ci/), [ADR 1019](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1019-aws-multi-account-sra/)).
- **Shared modules** in `modules/`, each with `tofu test` tests in `modules/<name>/tests/` and a README whose inputs and outputs section `terraform-docs` writes (the pre-commit hook fails when it is out of date) ([Phase 1 design](https://docs.russetleaf.dev/phase-1-russetleaf-dev/design/#opentofu-pipeline-russetleaf-infra); [step 2.4 spec](https://docs.russetleaf.dev/specs/phase-1/2.4-russetleaf-infra-ci/)).
- **Tools are pinned in `.mise.toml`** (OpenTofu, the AWS CLI, Checkov, `gitleaks`, `terraform-docs`, `talosctl`, `kubectl`); install them with `mise install`, and change a version there only, since CI installs the same versions from it (as the file's header states).

## State and variable values

- **State is in the S3 backend,** encrypted by OpenTofu, as saved plans are ([ADR 1054](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1054-opentofu-state-and-plan-encryption/)). Each root module on the backend needs, once per clone, its `backend.hcl` and an allowed `.envrc`, as the [bootstrap README](bootstrap/README.md#state) sets out; run OpenTofu there as `direnv exec <folder> tofu <command>`.
- **Never committed:** state, `.terraform/`, `backend.hcl` (the key's ARN holds an account ID), `*.tfvars` (account IDs and names) and saved plans (`*.tfplan`); `.gitignore` refuses them. Each root module keeps a `*.tfvars.example` with placeholders instead, as its README describes ([security policy](https://docs.russetleaf.dev/security/policy/#why-account-ids-are-not-published); [step 2.1 spec](https://docs.russetleaf.dev/specs/phase-1/2.1-opentofu-bootstrap/); [ADR 1054](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1054-opentofu-state-and-plan-encryption/)).

## Plans and applies

- **CI plans and applies only `envs/github`:** `opentofu-pr` saves its plan on every same-repository pull request, and `opentofu-apply` applies exactly that saved plan once the operator approves the `apply` environment. `bootstrap/`, `envs/onprem`, `envs/org` and `envs/security` are applied from the workstation by the operator ([step 2.4 spec](https://docs.russetleaf.dev/specs/phase-1/2.4-russetleaf-infra-ci/#decisions), decision 1).
- **An account gets its CI plan and apply roles only in the change that gives a workflow its root module,** since every same-repository pull request can assume a plan role and decrypt that account's state ([bootstrap README](bootstrap/README.md#files)).
- **A workstation apply uses a saved plan,** `tofu plan -out=<name>.tfplan`, then `tofu apply <name>.tfplan`, and the plan file is deleted after the apply ([Phase 1 design](https://docs.russetleaf.dev/phase-1-russetleaf-dev/design/#opentofu-pipeline-russetleaf-infra); [ADR 1054](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1054-opentofu-state-and-plan-encryption/)).
- **Every plan is checked with `tools/check_plan.py`** (every AWS resource tagged, only the allowed Regions, each policy through IAM Access Analyzer): CI checks `envs/github`'s, and a workstation plan is checked by the same tool before its apply, as the [bootstrap README](bootstrap/README.md#running-it) shows; the apply waits for `0 problem(s)`. The tool's tests are in `tools/tests/`.

## Checkov

- **What is scanned:** `.checkov.yaml` sets the frameworks (`terraform`, `github_actions`) and the repo's own policies in `.checkov/`.
- **A skip names its check ID and gives its reason,** inline on the resource, `# checkov:skip=<check ID>:<reason>`, or in `.checkov.yaml`, never without a reason ([Phase 1 design](https://docs.russetleaf.dev/phase-1-russetleaf-dev/design/)). The reason meets the shared rule "An accepted deviation is recorded as controlled" in [russetleaf-docs' AGENTS.md](https://github.com/russetleaf/russetleaf-docs/blob/main/AGENTS.md#ask-the-operator-first): the requirement that makes the setting necessary, and the controls that limit it.

## Copies of shared files

- **Identical copies of russetleaf-docs:** `scripts/lib/common.sh`, `scripts/lib/bats-helpers.bash`, `tools/check_bash_style.py`, `tools/claude_bash_hook.py`, `tools/check_doc_style.py`, `tools/check_doc_links.py`, `.vale.ini`, `.markdownlint-cli2.yaml` and the Vale vocabulary are changed only in russetleaf-docs, then copied here; CI fails when a copy differs.
- **The Claude Code guard hook,** `tools/claude_guard_hook.py`, is a required copy of the one in russetleaf-docs, wired as a `PreToolUse` hook on Bash in `.claude/settings.json`: it refuses commands that send Git around the security keys (the GitHub CLI's token, an HTTPS address, a changed credential helper) or read credential caches. CI fails if the hook is missing, differs or is not wired ([risk register](https://docs.russetleaf.dev/security/risk-register/), R18).

## References in this repo's documents

An ADR or another page of the docs site is linked by its address on `docs.russetleaf.dev`; this repo's own documents by relative links ([documentation style guide](https://docs.russetleaf.dev/standards/documentation/#links-and-references)).

## Checks before finishing

Run these, and fix anything they report:

```bash
pre-commit run --all-files                         # gitleaks, tofu fmt, terraform-docs, Checkov, shell and doc checks
python3 -m unittest discover -s tools/tests        # the plan-check tool's tests
bats -r scripts </dev/null                         # the scripts' tests
for root in bootstrap envs/github envs/onprem envs/org envs/security; do
  tofu -chdir="${root}" init -backend=false -input=false -no-color >/dev/null
  tofu -chdir="${root}" validate -no-color
done
for module in modules/*/; do
  tofu -chdir="${module}" init -backend=false -input=false -no-color >/dev/null
  tofu -chdir="${module}" test -no-color
done
```

CI also runs markdownlint. Install the hooks once per clone with `pre-commit install`, and Vale's style package with `vale sync`.
