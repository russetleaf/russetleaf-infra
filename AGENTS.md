# Instructions for working in `russetleaf-infra`

This repo holds the project's OpenTofu code: one root module per environment, with shared modules. These instructions apply to anyone working here, people and coding agents alike; `CLAUDE.md` imports this file so Claude Code reads it at the start of every session.

The rules shared by every RussetLeaf repo are in [russetleaf-docs' AGENTS.md](https://github.com/russetleaf/russetleaf-docs/blob/main/AGENTS.md); read them before working here.

## Working in the repo

- **Where documents go:** this repo's `docs/` holds what belongs with this repo's code, and `russetleaf-docs` the plans, ADRs and setup guides.

## Layout

- **Root modules:** `bootstrap/` (the state bucket, the state passphrase and the GitHub OIDC roles; [its README](bootstrap/README.md)), `envs/github`, `envs/onprem`, `envs/org` and `envs/security`, each with its own README.
- **Shared modules** in `modules/`, each with `tofu test` tests in `modules/<name>/tests/` and a README whose inputs and outputs section `terraform-docs` writes (the pre-commit hook fails when it is out of date).
- **Tools are pinned in `.mise.toml`** (OpenTofu, the AWS CLI, Checkov, `gitleaks`, `terraform-docs`, `talosctl`, `kubectl`); install them with `mise install`, and change a version there only, since CI installs the same versions from it (as the file's header states).

## State and variable values

- **State is in the S3 backend,** encrypted by OpenTofu, as saved plans are ([ADR 1054](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1054-opentofu-state-and-plan-encryption/)). Each root module on the backend needs, once per clone, its `backend.hcl` and an allowed `.envrc`, as the [bootstrap README](bootstrap/README.md#state) sets out; run OpenTofu there as `direnv exec <folder> tofu <command>`.
- **Never committed:** state, `.terraform/`, `backend.hcl` (the key's ARN holds an account ID), `*.tfvars` (account IDs and names) and saved plans (`*.tfplan`); `.gitignore` refuses them. Each root module keeps a `*.tfvars.example` with placeholders instead, as its README describes.

## Plans and applies

- **CI plans and applies `envs/github`, and applies or destroys `envs/aws`:** `opentofu-pr` saves `envs/github`'s plan on every same-repository pull request, and `opentofu-apply` applies exactly that saved plan once the operator approves the `apply` environment. The demo stack's `envs/aws` is applied and destroyed only by the workflows `demo-up` and `demo-down`, started by hand on `main`, each run waiting for the operator's approval in the `apply` environment ([ADR 3006](https://docs.russetleaf.dev/phase-3-aws-russetleaf-dev/adr/3006-on-demand-demo-stack/); what they need before a first run is in the [`envs/github` README](envs/github/README.md#how-it-runs)). `bootstrap/`, `envs/onprem`, `envs/org` and `envs/security` are applied from the workstation by the operator.
- **An account gets its CI plan and apply roles only in the change that gives a workflow its root module,** since every same-repository pull request can assume a plan role and decrypt that account's state ([bootstrap README](bootstrap/README.md#files)).
- **A workstation apply uses a saved plan,** `tofu plan -out=<name>.tfplan`, then `tofu apply <name>.tfplan`, and the plan file is deleted after the apply.
- **Every plan is checked with `tools/check_plan.py`** (every AWS resource tagged, only the allowed Regions, each policy through IAM Access Analyzer): CI checks `envs/github`'s, and a workstation plan is checked by the same tool before its apply, as the [bootstrap README](bootstrap/README.md#running-it) shows; the apply waits for `0 problem(s)`. The tool's tests are in `tools/tests/`.

## Checkov

- **What is scanned:** `.checkov.yaml` sets the frameworks (`terraform`, `github_actions`) and the repo's own policies in `.checkov/`.
- **A skip names its check ID and gives its reason,** inline on the resource, `# checkov:skip=<check ID>:<reason>`, or in `.checkov.yaml`, never without a reason ([Phase 1 design](https://docs.russetleaf.dev/phase-1-russetleaf-dev/design/)). The reason meets the shared rule "An accepted deviation is recorded as controlled" in [russetleaf-docs' AGENTS.md](https://github.com/russetleaf/russetleaf-docs/blob/main/AGENTS.md#ask-the-operator-first): the requirement that makes the setting necessary, and the controls that limit it.

## Copies of shared files

- **Identical copies of russetleaf-docs:** `scripts/lib/common.sh`, `scripts/lib/bats-helpers.bash`, `tools/check_bash_style.py`, `tools/claude_bash_hook.py`, `tools/check_doc_style.py`, `tools/check_doc_links.py`, `.vale.ini`, `.markdownlint-cli2.yaml` and the Vale vocabulary are changed only in russetleaf-docs, then copied here; CI fails when a copy differs.
- **The Claude Code guard hook,** `tools/claude_guard_hook.py`, is a required copy of the one in russetleaf-docs, wired as a `PreToolUse` hook on Bash in `.claude/settings.json`: it refuses commands that send Git around the security keys (the GitHub CLI's token, an HTTPS address, a changed credential helper) or read credential caches. CI fails if the hook is missing, differs or is not wired ([risk register](https://docs.russetleaf.dev/security/risk-register/), R18).
- **The merge gate,** `tools/check_merge_gate.py` and its test `tools/tests/test_check_merge_gate.py`, are identical copies of the ones on russetleaf-docs' `main` ([russetleaf-docs pull request #924](https://github.com/russetleaf/russetleaf-docs/pull/924)). The tool imports `change_section_filled()` from the guard hook; the guard hook stays at the copy CI pins (russetleaf-docs commit `ec40165`) until the operator moves the pin in `.github/workflows/ci.yml`. Once the merge-gate workflow and rulesets are built and in force ([agent merge gate spec](https://docs.russetleaf.dev/specs/phase-1/agent-merge-gate/)), the workflow `.github/workflows/merge-gate.yml` runs it as the required check `merge-gate` (decision brief 259, option D), and a production change then cannot merge without the operator's approving review of its head commit. CI does not yet compare the merge gate's copies with russetleaf-docs. This repo's production paths are in `.github/merge-gate-paths.txt` (merge-gate decision 6, option A: every path except `docs/` and Markdown files), which the gate reads from the base branch and which is on its own list; `tools/tests/test_merge_gate_paths_list.py` checks it through the gate's own matcher.

## References in this repo's documents

An ADR or another page of the docs site is linked by its address on `docs.russetleaf.dev`; this repo's own documents by relative links.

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
