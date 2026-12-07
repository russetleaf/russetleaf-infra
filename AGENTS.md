# Instructions for working in `russetleaf-infra`

This repo holds OpenTofu code, one folder per environment in `envs/`, with shared modules. These instructions apply to anyone working here, people and coding agents alike; `CLAUDE.md` imports this file so Claude Code reads it at the start of every session. The project's documentation is at [docs.russetleaf.dev](https://docs.russetleaf.dev/), from the [russetleaf-docs](https://github.com/russetleaf/russetleaf-docs) repo, which holds the plans, the architecture decisions (ADRs) and the shared tooling.

## Working in the repo

- **Fix related gaps in the same piece of work.** When a change shows that other documents are now outdated, or reveals a small related gap, fix them in the same change rather than leaving them as suggestions for later. Ask first only when the fix needs a decision the operator has not made.
- **Document at once, never later.** When a decision, procedure or fact that the documentation needs comes up, update the documents in the same session: this repo's `docs/` for what belongs with this repo's code, and `russetleaf-docs` for the plans, ADRs and setup guides. Record deferred work in the phase's [improvements list](https://docs.russetleaf.dev/phase-1-russetleaf-dev/improvements/) and decisions in the plan's [decision log](https://docs.russetleaf.dev/phase-1-russetleaf-dev/plan/#decision-log).
- **Stage only the files the change touched** (`git add <paths>`, never `git add -A` or `git add .`), and check `git diff --cached` before committing. Commits are signed; the commit message describes everything in it.
- **Changes reach `main` only through a pull request** whose required checks pass, squash-merged on GitHub; a direct push to `main` is refused ([GitHub organization setup guide](https://docs.russetleaf.dev/phase-1-russetleaf-dev/setup/github-organization/#part-8-protect-main-in-each-repo)). Work on a branch, push it, open the pull request with its body written from the repo's template, `.github/pull_request_template.md` (the summary, the links to the issue and the spec, the Change section for a production change, and each checklist item ticked, or left empty with the reason under it), using `gh pr create --title <title> --body-file <file>` rather than `--fill`, which ignores the template, and merge with `gh pr merge --squash` once `gh pr checks` passes.
- **Open-source tools by default** ([ADR 1053](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1053-open-source-tools-by-default/)).
- **Keep private details out of the repo:** no secrets, AWS account or Organization IDs, personal email addresses or phone numbers. Write placeholders, and keep real values in Bitwarden, the project's password manager.
- **Professional reasons only:** justify decisions on technical, operational, security, cost or compliance grounds.
- **No judgments of skill levels** (such as "junior", "intermediate" or "advanced") about people or their work in any file.
- **Ask when an instruction can be read two ways,** before acting on it, rather than choosing a reading.

## Bash scripts

Every bash script follows the **[bash script standard](https://docs.russetleaf.dev/standards/bash/)** ([ADR 1048](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1048-bash-script-standard/)), without exception and without needing to be asked:

- Start from the template in `russetleaf-docs`, [`scripts/templates/script-template.sh`](https://github.com/russetleaf/russetleaf-docs/blob/main/scripts/templates/script-template.sh), and its test.
- Source `scripts/lib/common.sh` for messages, colors, error and signal handling, and `--verbose` tracing. The library, `scripts/lib/bats-helpers.bash`, `tools/check_bash_style.py` and `tools/claude_bash_hook.py` are identical copies of the ones in `russetleaf-docs`: change them only there, then copy them here. CI fails when a copy differs.
- **The Claude Code guard hook,** `tools/claude_guard_hook.py`, is a required copy of the one in `russetleaf-docs`, wired as a `PreToolUse` hook on Bash in `.claude/settings.json`: it refuses commands that send Git around the security keys (the GitHub CLI's token, an HTTPS address, a changed credential helper) or read credential caches. A blocked step is stopped and handed to the operator, never rerouted. CI fails if the hook is missing, differs or is not wired ([risk register](https://docs.russetleaf.dev/security/risk-register/), R18).
- Every script has a bats test at `tests/<name>.bats` next to it. Tests use the isolated PATH and stubs from `scripts/lib/bats-helpers.bash`, and never change the machine they run on.
- The checks (shellcheck, shfmt `-i 2 -ci`, `tools/check_bash_style.py`, bats) run in pre-commit, in the Claude Code hook after every edit to a shell file, and in CI. Fix what they report; do not disable a check to make it pass, except with a `# shellcheck disable=...` on the one line it applies to and a comment saying why.
- Anything that mainly processes data is written in Python instead.

## Documentation

Every Markdown file follows the **[documentation style guide](https://docs.russetleaf.dev/standards/documentation/)** ([ADR 1057](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1057-documentation-style-guide/)), without exception and without needing to be asked. The rules most often needed:

- **Writing style:** third person ("the operator"), no second person, no contractions; instructions in the imperative; present tense.
- **Structure:** one H1; sentence-case headings; numbered lists only for ordered steps; a language on every code block.
- **Names are given, never left to the reader,** following the project's [naming convention](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1041-naming-convention/).
- **References are links:** an ADR or another page of the docs site is linked by its address on `docs.russetleaf.dev`; this repo's own documents by relative links.
- **Checks:** Vale, `tools/check_doc_style.py` and `tools/check_doc_links.py` run in pre-commit, in the Claude Code hook after every edit to a Markdown file, and in CI, with markdownlint. The doc tools, `.vale.ini`, `.markdownlint-cli2.yaml` and the Vale vocabulary are identical copies of the ones in `russetleaf-docs`: a new word for the vocabulary is added there first, then copied here. CI fails when a copy differs.

## License

Everything in the repo is licensed under the GNU General Public License v3.0 (`LICENSE`). Every script, library, test and tool carries the line `# This program is licensed under the terms of the GNU General Public License v3.0.` in its header. The exception is the RussetLeaf **name and logo** ([ADR 1049](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1049-licensing/)): reserved, kept only in `brand/` folders, and never copied or inlined anywhere else.

## Checks before finishing

Run these, and fix anything they report:

```bash
pre-commit run --all-files
docker run --rm -v "$PWD":/workdir davidanson/markdownlint-cli2:v0.14.0
```

Install the hooks once per clone with `pre-commit install`, and Vale's style package with `vale sync`.
