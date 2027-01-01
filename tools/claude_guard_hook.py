#!/usr/bin/env python3
# This program is licensed under the terms of the GNU General Public License v3.0.
"""Claude Code PreToolUse hook: refuse shell commands and file edits that work around a security control.

Reads the hook's JSON from stdin and refuses the tool call (a "deny" decision with the
reason, which Claude Code passes back to Claude) when a Bash command would:
  - send Git through the GitHub CLI's token or any other credential helper, or rewrite
    a remote's address with `-c url.<...>.insteadOf`, instead of SSH with the security
    keys, which needs a YubiKey touch for each new connection (workstation YubiKey
    guide; decision log, 2026-12-07)
  - give Git an HTTPS address for GitHub or GitLab
  - print or copy the GitHub CLI's token (`gh auth token`, `gh auth status --show-token`)
    or read or change Git's stored credentials (`git credential fill`)
  - change Git's or the GitHub CLI's configuration files, hooks or stored credentials
  - touch a file that holds credentials: the AWS CLI's and SSO caches, the AWS
    credentials file, the GitHub CLI's hosts file, the Argo CD CLI's configuration,
    kubeconfigs (~/.kube), talosconfigs (~/.talos), Bitwarden's CLI data or a `.env` file
and when a file tool (Read, Edit, Write, MultiEdit, NotebookEdit, Grep, Glob) names one of
those files or a path inside those folders, or when Write or Edit would put any of those
things in a file other than a Markdown document (a script, a configuration, a hook would run
them later).

The refused paths, the same list as the `permissions.deny` rules in .claude/settings.json
(AGENTS.md, "Never print a file that can hold a credential"): under the home folder, the
folders of the AWS CLI's cache, the AWS SSO cache, kubeconfigs, talosconfigs and Bitwarden's
CLI data, and the files of the AWS credentials, the GitHub CLI's hosts, the Argo CD CLI's
configuration and Git's stored credentials (the one in the home folder and the one in Git's
own configuration folder); and any file named dot-env, wherever it is. A file tool's path is
matched after its symbolic links are resolved (`protected_path()`), and Grep's glob and Glob's
pattern by the same name pattern as a Bash command (`CREDENTIAL_PATHS`). On a Bash command
line, Git's stored-credentials files are refused by the Git-control rule (`GIT_CONTROL`), and
text that names any of these files is refused wherever it stands, except where it is only
passed on as words (a quoted here-document body given to cat, tee, git or gh; the value of a
commit or pull-request message option; a sed, grep or rg pattern) in a command that runs no
code (`RUNS_CODE`): to see what a tool recorded there, list file names or JSON keys only.

The credential-text rule (AGENTS.md, Never: "Never put text that names a credential on a
command line"): the Bash check reads the whole of every command, and Write, Edit,
MultiEdit and NotebookEdit refuse new text that names a credential file, the GitHub CLI's
token, Git's credential helper or an HTTPS address for Git, unless the target is a Markdown
document outside code, hook and configuration folders (`documentation_file()`): its path,
resolved through symbolic links, ends in .md and has no folder named scripts, tools, hooks,
.githooks, .husky, .git or .github, and no .claude folder other than a session's scratch
folder (the home folder's .claude/jobs/<session>/tmp/) or project memory
(.claude/projects/<project>/memory/). Only the new text is checked, matched whole.

The content check on Write and Edit, and its Markdown exception, is a speed bump, not a
boundary: a Markdown file can still be copied and run under another name; an edit can be
split so that no single part names anything; and Bash can write any file. The control is the
Bash check when a command runs, which sees every command whole. That check refuses a command
that runs a Markdown file (an interpreter given it as a file, on standard input or through a
pipe; its own path as the command; `make -f`, `pre-commit -c`; sed given it with a script
file). Only one form is exempt, whatever words its pattern or program holds: a single simple
command (no list, subshell, substitution, glob, variable, assignment prefix or redirection but
one `>>` append to a Markdown document outside code folders), or a pipe of such commands with
the append, if any, on the last, each from a fixed allowlist with fixed options
(`markdown_read()`): cat; head or tail with `-n N`; grep or rg with listed short flags
(`-c` among them); `sed -n` with addresses (line numbers, `$`, or regular expressions between
slashes with no slash, backslash or bracket inside) and `p` only; `git show <rev>:<path>.md`;
and the filters wc, sort and uniq with listed short flags (no `sort -o`, no second operand to
uniq). The pipe, the filters and the regular-expression addresses come from brief 286
(answered E, 2026-12-30): they widen reads only, of files the Read and Grep tools already
reach. awk and
every interpreter are not on the list: their programs cannot be checked safely. Any other
command is checked as before, so a form not listed fails closed.

The Bash check is origin/main's check, unchanged (`main_refusal()`), followed by checks that
only refuse more (`extra_refusal()`), so it is never weaker than origin/main: a command
origin/main refuses is refused here by the same code (decision log, 2026-12-28, the
operator's answer A). Documentation, commit messages and pull-request bodies that name
these things are written to Markdown files with the Write or Edit tools and passed by path
(`git commit -F <file>`, `gh pr create --body-file <file>`), never put on a command line.

After those checks, a Bash command that runs `gh pr merge` (with a number, a URL, a branch or
none; gh named by any path, such as /usr/bin/gh) is refused when the pull request is a
production change: its body, read with `gh pr view <ref> --json body` (a subprocess with a
timeout of GH_VIEW_TIMEOUT seconds, in the session's folder), has a Change section (a
`Change` heading, ATX or setext, with or without more words) with any content beyond the
pull-request template's own instruction, empty labels and <!-- --> placeholders, a line that
is "Not a production change" whole (a trailing period aside) excepted (`merge_refusal()`,
`change_section_filled()`). Production changes are merged by the operator (ADR 1063; the
AGENTS.md restructure's decision 5, answer A). Every gh at a command's place is read as gh
reads its words (`gh_command()`): the flags gh takes before a command (-R/--repo and its
value, --help, --version) are skipped, and the repository they name is the one checked. The
check fails closed: when the body cannot be read (gh missing or failing, no such pull
request, a timeout, output that is not JSON), or the command's form cannot be read for
certain (any other command on the line, before or after it, since an earlier one could
change the repository, the branch or the environment, such as `export GH_REPO=...`, `git
switch` or `gh pr checkout`; quoted words; any other flag before the command; an assignment
or other prefix; a substitution, variable or redirection; more than one merge; text naming it
in a command that runs code; `xargs gh`), the merge is refused: `gh pr merge` is checked only
as the only command on the line. Refused outright: a gh command that is not one of gh's
built-ins (an alias or an extension could run `pr merge` under another name), `gh alias
import`, `gh extension exec` and `gh copilot`; `gh api` to a merge endpoint
(`/pulls/<n>/merge`, `/merges`, with any method), a percent-encoded path under /pulls/, a
merge mutation (`mergePullRequest`, `enablePullRequestAutoMerge`, `enqueuePullRequest`), or
an endpoint that is not plain (a `$`, backtick, glob or brace character); `gh api graphql`
whose query is not an inline literal (a `$`, a backtick, `@file`, `--input`, a redirection,
or no inline query); every curl, wget or HTTPie call to api.github.com (any host form, path
or method; agents use gh for GitHub), one with ANSI-C or locale quoting (`$'...'`,
`$"..."`) in its own arguments, and one that reads its URLs from a file (-K/--config,
-i/--input-file) on a line that mentions github. A Change section left as the untouched
template, or empty, is unanswered and refused; a body with no Change section is allowed.
Other gh commands are untouched, and gh is not called.

The merge check is a denylist and defense in depth, not a complete control: it refuses the
routes to a merge that it knows, and any route it does not know passes. The known residual
class is any program that can make HTTP requests (python, node or any other interpreter or
binary the agent writes or runs) and any other host or proxy that reaches the API, along
with a merge by `gh pr merge` of a pull request whose body has no Change section (Renovate's
bodies). No other technical control stands behind it today: the `main` ruleset requires no
approval (`required_approving_review_count: 0`). The complete control is a separate identity
for agents that cannot merge, or an approval rule on `main` (decision brief 259, the
operator's decision).

Claude Code's own `permissions.deny` rules in the same settings file cover the file tools
too; the hook is the second layer, and the only one for Bash command text ("To inspect the
full command text with your own logic before it runs, use a PreToolUse hook", Claude Code's
permissions page). Input that cannot be read is refused, and the hook is set to
`"onFailure": "block"`, so a failing hook stops the call. Anything else is allowed (exit 0
with no output). The rules hold whatever Claude intends, so a blocked step is handed to the
operator rather than rerouted.

Configured in .claude/settings.json. Risk R18 in docs/security/risk-register.md.
"""
import json
import os
import re
import shlex
import subprocess
import sys
import urllib.parse

# Paths of files that hold credentials, as they appear in a command or a name pattern:
# origin/main's pattern, with alternatives added (only more matches): the Argo CD CLI's
# configuration, and `.env` after any character that cannot be part of a longer name or
# attached to a short option (`-g.env`).
CREDENTIAL_PATHS = re.compile(
    r'\.aws/(cli/cache|sso/cache|credentials)|\.config/gh/hosts\.yml'
    r'|\.kube/|\.talos/|Bitwarden CLI|(^|[\s/\'"=<>*])\.env(?![\w.-])'
    r'|\.config/argocd/config'
    r'|(?:(?<![\w.-])|(?<=\s-[A-Za-z])|(?<=\s-[A-Za-z]{2}))\.env(?![\w.-])')

PATH_REASON_BASH = "Files that hold credentials are not read, copied or changed; list folder names only."
HTTPS_REASON = "Git uses SSH addresses for GitHub and GitLab (git@github.com:...), never HTTPS."
HELPER_REASON = ("Git's credential helper is not changed: Git to GitHub and GitLab goes over SSH "
                 "with the security keys.")
TOKEN_REASON = "The GitHub CLI's token is not printed or passed on."

# origin/main's rules, unchanged but for the wider credential-path pattern above.
MAIN_RULES = [
    (re.compile(r'gh\s+auth\s+git-credential'),
     "Git must not use the GitHub CLI's token: push and pull over SSH, which needs a YubiKey touch."),
    (re.compile(r'gh\s+auth\s+token'), TOKEN_REASON),
    (re.compile(r'credential\.helper|credential\.https?://'), HELPER_REASON),
    (re.compile(r'\bgit\b.*\burl\.[^\s=]*\.(push)?insteadof', re.IGNORECASE),
     "Git's address rewriting is not overridden: it is what keeps Git on SSH."),
    (re.compile(r'\bgit\b.*https://(www\.)?(github|gitlab)\.com', re.IGNORECASE), HTTPS_REASON),
    (CREDENTIAL_PATHS, PATH_REASON_BASH),
]

# origin/main's text taken out before the credential-path rule, unchanged.
MAIN_TEXT_COMMANDS = re.compile(r'(?:^|[\s;&|(])(?:cat|tee|git|gh)\b[^\n]*<<-?\s*(?P<q>[\'"]?)(?P<tag>\w+)(?P=q)')
MAIN_MESSAGE_VALUE = re.compile(
    r'(?<=\s)(?:-m|--message|-t|--title|--subject|-b|--body|--comment|--description)(?:\s+|=)'
    r'(?:\'[^\']*\'|"(?:[^"\\$`]|\\[^$`])*")')
MAIN_SCRIPT_VALUE = re.compile(r'\b(?:sed|grep|rg)\b(?:\s+-[\w-]+)*\s+\'[^\']*\'')


def main_strip_text(command):
    """origin/main's strip_text(), unchanged: the command with text only passed on as words taken out."""
    out, pos = [], 0
    for match in MAIN_TEXT_COMMANDS.finditer(command):
        line_end = command.find('\n', match.end())
        if line_end < 0:
            continue
        end = re.compile(r'^\s*' + re.escape(match['tag']) + r'\s*$', re.M).search(command, line_end + 1)
        if not end:
            continue
        body = command[line_end + 1:end.start()]
        if not match['q'] and re.search(r'[$`]', body):
            continue  # an unquoted delimiter with something that expands: the body runs
        out.append(command[pos:line_end + 1])
        pos = end.start()
    out.append(command[pos:])
    text = ''.join(out)
    text = MAIN_MESSAGE_VALUE.sub(' ', text)
    return MAIN_SCRIPT_VALUE.sub(lambda m: m.group(0).split("'", 1)[0], text)


def main_refusal(command):
    """origin/main's check(), unchanged: the reason it refuses a command, or None."""
    for pattern, reason in MAIN_RULES:
        subject = main_strip_text(command) if pattern is CREDENTIAL_PATHS else command
        if pattern.search(subject):
            return reason
    return None


# Checks added to origin/main's. Each only refuses more, so a mistake in one can refuse a
# command origin/main allows, never allow one it refuses.

# Git's and the GitHub CLI's configuration files, hooks and stored credentials, and the
# settings that point Git at another configuration or hooks folder.
GIT_CONTROL = re.compile(
    r'(?:^|[\s\'"=<>:/])\.gitconfig(?![\w.-])|\.config/git/(?:config|credentials)(?![\w.-])'
    r'|(?:^|[\s\'"=<>/])\.git/(?:config|hooks)(?![\w.-])|\.git-credentials(?![\w.-])'
    r'|\.config/gh/config\.yml|\binclude(?:if\.[^\s=]*)?\.path\b|\bcore\.hookspath\b'
    r'|\bGIT_CONFIG_(?:GLOBAL|SYSTEM)\b', re.IGNORECASE)
GIT_ADDRESS = re.compile(r'https?://(?:[^\s/@\'"`]*@)?(www\.)?(github|gitlab)\.com', re.IGNORECASE)

# The agents' own push route is decided (agent push credential spec, decisions 1 to 9): the
# installed command rl-agent-push mints a short-lived GitHub App token and hands it to Git
# for one push without naming it on a command line or in a file, so this hook needs no
# exception for it. GitHub enforces its limits (the App's permissions and the rulesets that
# hold it to agent/ branches); this hook stays a second layer, and every HTTPS address and
# helper change remains refused.

EXTRA_RULES = [
    (re.compile(r'\bgh\s+auth\s+status\b[^;&|\n]*\s(?:--show-token|-[a-zA-Z]*t[a-zA-Z]*)(?![\w-])'
                r'|\bgh\s+config\s+get\b[^;&|\n]*\boauth_token\b|\bsecret-tool\b[^;&|\n]*\bgh:'),
     TOKEN_REASON),
    (re.compile(r'\bgit\b[^;&|\n]*?[\s-]credential(?:-[\w-]+)?\s+(?:fill|approve|reject|get|store|erase)\b'),
     "Git's stored credentials are not read or changed: Git to GitHub and GitLab goes over SSH."),
    (re.compile(r'credential\.[^\s=]*helper|credential\.https?://', re.IGNORECASE), HELPER_REASON),
    (re.compile(r'\bgit\b.*' + GIT_ADDRESS.pattern, re.IGNORECASE), HTTPS_REASON),
    (GIT_CONTROL,
     "Git's and the GitHub CLI's configuration files, hooks and stored credentials are changed only by the operator."),
]

# A command that runs code (an interpreter or runner, the `.` builtin, a program named by a
# path, eval, a substitution) could run text that another part of it writes, so the
# credential paths are matched against the whole command, with nothing taken out.
RUNS_CODE = re.compile(
    r'(?:^|[\s;&|(`])(?:\S*/)?(?:bash|sh|zsh|dash|ksh|mksh|fish|busybox|source|eval|exec|perl|ruby|node'
    r'|nodejs|deno|bun|php|lua|tclsh|expect|python|python3|awk|gawk|mawk|nawk|xargs|parallel|make|bats'
    r'|pytest|tox|nox|pre-commit|npm|npx|yarn|pnpm|docker|podman|ssh|script|watch|patch|env|sudo'
    r'|nohup|timeout|nice|setsid|find)(?=[\s;&|)`]|$)'
    r'|\$\(|`|<\(|>\(|(?:^|[;&|(\n]\s*)\.\s|(?:^|[\s;&|(])\./'
    r'|\bgit\b[^;&|\n]*\s-c\s|\bgit\s+(?:apply|am)\b|\bgh\s+(?:alias|extension|api)\b')
# Words read from a file or a pipe into a command (the read builtin, mapfile, a while-read
# loop, xargs -a, `$(<file)`): the file could name a credential path or an address that
# never appears in the command.
READ_INTO_WORDS = re.compile(
    r'(?:^|[;&|(\n]|\bdo\b|\bthen\b|\bwhile\b|\buntil\b)\s*(?:read|mapfile|readarray)\b'
    r'|\bxargs\b[^;&|\n]*\s(?:-a\S*|--arg-file\S*)|\$\(\s*<')
# A Markdown file given to a shell or an interpreter, as a file, on standard input or through
# a pipe: Markdown may name credential paths (check_file_tool()), so it is never run.
INTERPRETERS = (r'(?:\S*/)?(?:bash|sh|zsh|dash|ksh|mksh|fish|busybox|source|eval|\.|python|python3|perl'
                r'|ruby|node|nodejs|deno|bun|php|lua|luajit|tclsh|expect|awk|gawk|mawk|nawk)')
# Where a word is a command: the start of a segment, a substitution, a shell keyword, or after
# a program that runs the next word (exec, env, sudo, xargs and the like).
COMMAND_START = (r'(?:^|[;&|(\n`]|\$\(|\b(?:do|then|else|exec|env|sudo|nohup|nice|setsid|xargs|time'
                 r'|command|builtin|watch|timeout\s+\S+)\s)\s*(?:\w+=\S*\s+)*')
RUNS_MARKDOWN = re.compile(
    r'(?:^|[\s;&|(])' + INTERPRETERS + r'\s[^;&|\n]*\.md\b'
    r'|\.md\b[^;&\n]*\|\s*' + INTERPRETERS + r'(?=[\s;&|)]|$)'
    # v3.1: a pipe after a redirection whose & is not a separator (`2>&1 |`, `&> f |`),
    r'|\.md\b(?:[^;&\n]|(?<=[<>])&|&(?=>))*\|\s*' + INTERPRETERS + r'(?=[\s;&|)]|$)'
    # a Markdown file run by its path, read by make or pre-commit as their own
    # configuration, or given to sed as its file of scripts.
    r'|' + COMMAND_START + r'["\']?[^\s;&|()]*/[^\s;&|()]*\.md\b'
    r'|(?:^|[\s;&|(])(?:\S*/)?g?make\s[^;&|\n]*(?:-f\s*|--file[=\s]|--makefile[=\s])["\']?[^\s;&|]*\.md\b'
    r'|(?:^|[\s;&|(])(?:\S*/)?pre-commit\s[^;&|\n]*(?:-c\s*|--config[=\s])["\']?[^\s;&|]*\.md\b'
    r'|(?:^|[\s;&|(])(?:\S*/)?sed\s[^;&|\n]*(?:-[A-Za-z]*f\s*|--file[=\s])["\']?[^\s;&|]*\.md\b',
    re.IGNORECASE)
# v3.1: a read of a Markdown file is exempt from RUNS_MARKDOWN only when the whole command is
# one simple command from this allowlist, with only these options, and nothing else: no pipe,
# list, subshell, substitution, glob, escape, variable, assignment prefix or redirection but
# one `>>` append to a Markdown document. Anything else is checked exactly as by v3 (fail
# closed: a form not listed here is never exempt).
READ_FLAGS = {
    'grep': ('nichHlLvwxoEFrRsq', 'mABCe'),  # flags; options that take the next word
    'rg': ('nicHlvwxoFsq', 'mABCe'),
}
NUMERIC_OPTIONS = set('mABC')
# Brief 286 (answered E, the wider read allowlist): filters that may stand at any stage
# of a pipe of readers, with only these flags (no option that takes a value, no long option:
# sort -o, sort -T and uniq's second operand write files, so they are off the list).
FILTER_FLAGS = {
    'wc': 'lwcm',
    'sort': 'nrufb',
    'uniq': 'cdui',
}
# A sed address: a line number, `$`, or (brief 286) a regular expression between
# slashes holding no slash, backslash, bracket or new line, so that sed and this pattern end
# it at the same slash (an escaped `\/` or a `[/]` could hide a w or e command from the
# pattern). Each address or range is followed by p alone; no w, e, s, r or ! is ever matched.
SED_ADDRESS = r'(?:\d+|\$|/[^/\\\[\]\n]+/)'
SED_PRINT = re.compile(
    SED_ADDRESS + r'(?:,' + SED_ADDRESS + r')?p(?:;' + SED_ADDRESS + r'(?:,' + SED_ADDRESS + r')?p)*')
# awk is not on the list: no pattern for its programs can be both useful and safe, since awk
# reads `p /x/ p` as a division, so `p /system("...")/ p` passes a regular-expression check
# and still calls system() (the re-review of 2026-12-29). grep, sed -n, head, tail and cat read.
GIT_BLOB = re.compile(r'[A-Za-z0-9_][\w./~^-]*:[\w./-]+\.md')
READ_REASON = ("Words read from a file or a pipe into a command are refused: the file could name a "
               "credential path or an address; pass the path itself.")
BRACE_GROUP = re.compile(r'\{([^{}\s]*,[^{}\s]*)\}')
MAX_BRACE_VARIANTS = 64

# The narrower strip used by narrow_refusal(): git's -m and --message only (`git commit -t`
# is --template, a file); here-documents only for cat and tee, and for the git and gh
# subcommands that read a message; sed, grep and rg scripts only straight after the command
# word and options that take no file.
NARROW_MESSAGE = re.compile(
    r'(?<=\s)(?P<opt>-m|--message|-t|--title|--subject|-b|--body|--comment|--description)(?:\s+|=)'
    r'(?:\'[^\']*\'|"(?:[^"\\$`]|\\[^$`])*")')
NARROW_SCRIPT = re.compile(
    r'^(\s*(?:\w+=\S*\s+)*(?:sed|grep|rg)(?:\s+-(?![A-Za-z]*[fg])[A-Za-z]+'
    r'|\s+--(?!include|exclude|file|glob|ignore-file|pre|regexp-file)[\w-]+)*\s+)(\'[^\']*\')')
def split_segments(text):
    """Return the text split at command separators (a new line, ;, & and |) outside quotes,
    the separators kept at the odd positions; None when it has a backslash or an unclosed
    quote, so nothing is taken out."""
    if '\\' in text:
        return None
    parts, current, quote = [], [], None
    for c in text:
        if quote:
            quote = None if c == quote else quote
            current.append(c)
        elif c in '\'"':
            quote = c
            current.append(c)
        elif c in '\n;&|':
            parts += [''.join(current), c]
            current = []
        else:
            current.append(c)
    if quote:
        return None
    return parts + [''.join(current)]


def narrow_strip(command):
    """Return the command with text taken out more narrowly than origin/main does: where a
    split cuts through a quote, or any part is unsure, nothing is taken out."""
    out, pos = [], 0
    for match in MAIN_TEXT_COMMANDS.finditer(command):
        line_end = command.find('\n', match.end())
        end = re.compile(r'^' + re.escape(match['tag']) + r'$', re.M).search(command, line_end + 1) \
            if line_end >= 0 else None
        head = command[match.start():line_end] if line_end >= 0 else ''
        if not end or not match['q'] or not re.match(
                r'\s*[;&|(]?\s*(?:cat|tee|git\s+(?:commit|tag|notes)|gh\s+(?:pr|issue|release))\b', head):
            continue
        out.append(command[pos:line_end + 1])
        pos = end.start()
    out.append(command[pos:])
    parts = split_segments(''.join(out))
    if parts is None:
        return command
    kept = []
    for i, part in enumerate(parts):
        if i % 2 == 0:
            first = re.match(r'\s*(?:\w+=\S*\s+)*(\S+)', part)
            name = first.group(1) if first else ''
            if name in ('git', 'gh'):
                part = NARROW_MESSAGE.sub(
                    lambda m: ' ' if name == 'gh' or m['opt'] in ('-m', '--message') else m.group(0), part)
            m = NARROW_SCRIPT.match(part)
            if m and (not re.match(r'\s*(?:\w+=\S*\s+)*sed', part) or sed_script_is_text(m.group(2)[1:-1])):
                part = m.group(1) + part[m.end():]
        kept.append(part)
    return ''.join(kept)


def sed_script_is_text(script):
    """Return True if a sed script only edits text: no e, r, R, w or W command, and no e or
    w flag. Unsure scripts count as not text, so they are not taken out."""
    return not re.search(r'(?:^|[;\n{}]|[/|#,!0-9$])\s*[eErRwW](?:\s|$|[;}])|/[gpiImM0-9]*[ew]', script)


def simple_command(command):
    """Return (words, append_target) when the command is one simple command: outside single
    quotes nothing but words, spaces and at most one ` >> ` near the end (no pipe, list,
    subshell, substitution, glob, escape, variable, other redirection or new line), double
    quotes holding none of $ ` \\; otherwise None."""
    stripped = command.strip()
    append, quote = None, None
    for i, c in enumerate(stripped):
        if quote:
            if c == quote:
                quote = None
            elif quote == '"' and c in '$`\\':
                return None
            continue
        if c in '\'"':
            quote = c
        elif c == '>' and append is None and stripped[i:i + 2] == '>>' and stripped[i - 1:i] == ' ' \
                and stripped[i + 2:i + 3] == ' ':
            append = i
        elif c == '>' and append is not None and i == append + 1:
            continue
        elif c in '|;&()<>`$\\*?[]{}!#\n\t':
            return None
    if quote:
        return None
    left, target = (stripped[:append], stripped[append + 2:]) if append is not None else (stripped, None)
    try:
        words = shlex.split(left, posix=True)
        targets = shlex.split(target, posix=True) if target is not None else None
    except ValueError:
        return None
    if not words or re.match(r'\w+=', words[0]) or (targets is not None and len(targets) != 1):
        return None
    return words, (targets[0] if targets else None)


def options_allowed(words, flags, takes_value):
    """Return True if words (after the command name) hold only the given single-letter flags,
    alone or combined, and the options in takes_value each alone and followed by its value
    (a number for -m, -A, -B, -C); no long option, and `--` only before operands."""
    rest = iter(words)
    for word in rest:
        if word == '--':
            return True
        if not word.startswith('-') or word == '-':
            continue
        letters = word[1:]
        if len(letters) == 1 and letters in takes_value:
            value = next(rest, None)
            if value is None or (letters in NUMERIC_OPTIONS and not value.isdigit()):
                return False
        elif not letters or word.startswith('--') or any(c not in flags for c in letters):
            return False
    return True


def pipe_stages(command):
    """Return the command split at each `|` outside quotes, or None when a stage is empty
    (`||`, a leading or trailing `|`) or a quote is not closed. Brief 286."""
    stages, current, quote = [], [], None
    for c in command:
        if quote:
            quote = None if c == quote else quote
            current.append(c)
        elif c in '\'"':
            quote = c
            current.append(c)
        elif c == '|':
            stages.append(''.join(current))
            current = []
        else:
            current.append(c)
    stages.append(''.join(current))
    if quote or any(not stage.strip() for stage in stages):
        return None
    return stages


def markdown_read(command):
    """Return True if the command is one simple command, or (brief 286) a pipe of
    simple commands, each of which only reads or filters from the allowlist (READ_FLAGS,
    SED_PRINT, GIT_BLOB, FILTER_FLAGS), the last optionally appending its output to a
    Markdown document outside code folders; such a command does not run a Markdown file."""
    stages = pipe_stages(command)
    if stages is None:
        return False
    for i, stage in enumerate(stages):
        parsed = simple_command(stage)
        if parsed is None:
            return False
        words, target = parsed
        if target is not None and (i < len(stages) - 1 or not documentation_file(target)):
            return False
        if not stage_reads(words):
            return False
    return True


def stage_reads(words):
    """Return True if one simple command's words are a reader or a filter from the allowlist,
    with only its listed options."""
    name, args = words[0], words[1:]
    if name in FILTER_FLAGS:
        if '--' in args:
            return False  # operands after `--` could look like options; never needed here
        operands = [a for a in args if not a.startswith('-') or a == '-']
        if name == 'uniq' and len(operands) > 1:
            return False  # uniq's second operand is a file it writes
        return options_allowed(args, FILTER_FLAGS[name], '')
    if name == 'cat':
        return all(not a.startswith('-') for a in args)
    if name in ('head', 'tail'):
        if args[:1] == ['-n']:
            if len(args) < 2 or not args[1].isdigit():
                return False
            args = args[2:]
        return all(not a.startswith('-') for a in args)
    if name in READ_FLAGS:
        return options_allowed(args, *READ_FLAGS[name])
    if name == 'sed':
        return len(args) >= 2 and args[0] == '-n' and bool(SED_PRINT.fullmatch(args[1])) \
            and all(not a.startswith('-') for a in args[2:])
    if name == 'git':
        return len(args) == 2 and args[0] == 'show' and bool(GIT_BLOB.fullmatch(args[1]))
    return False


def brace_variants(command):
    """Return the command's brace expansions (`{a,b}`), up to MAX_BRACE_VARIANTS, or None
    when there are more."""
    variants, done = [command], []
    while variants:
        text = variants.pop()
        m = BRACE_GROUP.search(text)
        if not m:
            done.append(text)
        else:
            variants += [text[:m.start()] + alt + text[m.end():] for alt in m.group(1).split(',')]
        if len(variants) + len(done) > MAX_BRACE_VARIANTS:
            return None
    return done


def extra_refusal(command):
    """Return the reason one of the added checks refuses a command, or None."""
    for pattern, reason in EXTRA_RULES:
        if pattern.search(command):
            return reason
    if READ_INTO_WORDS.search(command):
        return READ_REASON
    if not markdown_read(command) and RUNS_MARKDOWN.search(command):
        return "A Markdown file is not run: it may name credential paths, which only documents may."
    if CREDENTIAL_PATHS.search(narrow_strip(command)):
        return PATH_REASON_BASH
    if RUNS_CODE.search(command) and CREDENTIAL_PATHS.search(command):
        return PATH_REASON_BASH
    if GIT_ADDRESS.search(command) and re.search(r'\bgit\b', command) and re.search(
            r'[$`]|\bxargs\b|\bread\b', command):
        return HTTPS_REASON
    return None


def check(command):
    """Return the reason a command is refused, or None if it is allowed."""
    reason = main_refusal(command) or extra_refusal(command)
    if reason or not BRACE_GROUP.search(command):
        return reason
    variants = brace_variants(command)
    if variants is None:
        return "The command has too many brace expansions to check; write them out."
    for variant in variants:
        reason = main_refusal(variant) or extra_refusal(variant)
        if reason:
            return reason
    return None


FILE_TOOLS = {'Read', 'Edit', 'Write', 'MultiEdit', 'NotebookEdit', 'Grep', 'Glob'}

# Folders whose files hold credentials, and single files that do, under the home folder;
# the same list as the permissions.deny rules in .claude/settings.json.
PROTECTED_DIRS = ('.aws/cli/cache', '.aws/sso/cache', '.kube', '.talos', '.config/Bitwarden CLI')
PROTECTED_FILES = ('.aws/credentials', '.config/gh/hosts.yml', '.config/argocd/config',
                   '.git-credentials', '.config/git/credentials')

PATH_REASON = ("Files that hold credentials are not read, searched or changed with the file "
               "tools; list folder names only, with `ls`.")
CONTENT_REASON = ("Only a Markdown document may name a credential file, the GitHub CLI's token, Git's "
                  "credential helper or an HTTPS address for Git; a script, a configuration or a hook "
                  "would run it. ")

# Folders whose Markdown files are instructions or code rather than documentation: scripts,
# tools, hooks, GitHub's configuration, and Claude Code's own configuration (any .claude/
# folder, except two under the home folder: a session's scratch folder,
# ~/.claude/jobs/<session>/tmp/, and project memory, ~/.claude/projects/<project>/memory/).
CODE_FOLDERS = {'scripts', 'tools', 'hooks', '.githooks', '.husky', '.git', '.github'}
CLAUDE_DOCUMENT_FOLDERS = re.compile(r'\.claude/(?:jobs/[^/]+/tmp|projects/[^/]+/memory)/.+')


def protected_path(path, home=None):
    """Return True if a path names a credential file or lies inside a credential folder."""
    if not isinstance(path, str) or not path:
        return False
    home = os.path.realpath(home or os.path.expanduser('~'))
    full = os.path.realpath(os.path.expanduser(path))
    if os.path.basename(full) == '.env':
        return True
    for name in PROTECTED_FILES:
        if full == os.path.join(home, name):
            return True
    for name in PROTECTED_DIRS:
        folder = os.path.join(home, name)
        if full == folder or full.startswith(folder + os.sep):
            return True
    return False


def documentation_file(path, home=None):
    """Return True if a path, with its symbolic links resolved, is a Markdown document outside
    code, hook and configuration folders."""
    if not isinstance(path, str) or not path:
        return False
    full = os.path.realpath(os.path.expanduser(path))
    if not full.lower().endswith('.md'):
        return False
    parts = full.split(os.sep)
    if any(part in CODE_FOLDERS for part in parts[:-1]):
        return False
    if '.claude' in parts[:-1]:
        home = os.path.realpath(home or os.path.expanduser('~'))
        relative = os.path.relpath(full, home) if full.startswith(home + os.sep) else ''
        return bool(CLAUDE_DOCUMENT_FOLDERS.fullmatch(relative))
    return True


def content_refusal(text):
    """Return the reason a file's new text is refused, matched as a whole with nothing taken out."""
    if not isinstance(text, str):
        return None
    for pattern, reason in MAIN_RULES + EXTRA_RULES:
        if pattern.search(text):
            return CONTENT_REASON + reason
    return None


def check_file_tool(tool_input, home=None):
    """Return the reason a file tool's call is refused, or None if it is allowed."""
    for key in ('file_path', 'notebook_path', 'path'):
        if protected_path(tool_input.get(key), home):
            return PATH_REASON
    # Grep's `glob` and Glob's `pattern` filter by name; refuse those naming the files.
    for key in ('glob', 'pattern'):
        value = tool_input.get(key)
        if isinstance(value, str) and CREDENTIAL_PATHS.search(value):
            return PATH_REASON
    # New text written by Write, Edit, MultiEdit or NotebookEdit: allowed to name these
    # things only in a Markdown document (the operator's design of 2026-12-28).
    texts = [tool_input.get('content'), tool_input.get('new_string'), tool_input.get('new_source')]
    edits = tool_input.get('edits')
    if isinstance(edits, list):
        texts += [e.get('new_string') for e in edits if isinstance(e, dict)]
    target = tool_input.get('file_path') or tool_input.get('notebook_path')
    if any(isinstance(t, str) for t in texts) and not documentation_file(target, home):
        for text in texts:
            reason = content_refusal(text)
            if reason:
                return reason
    return None


# Production changes are merged by the operator (AGENTS.md restructure, decision 5, answer A;
# ADR 1063): `gh pr merge` is refused when the pull request's body has a filled Change section.
GH_PR_MERGE = re.compile(r'(?:\S*/)?gh\s+pr\s+merge(?![\w-])')
# gh at a command's place (the start of a segment, a substitution, after a program that runs the
# next word, a path such as /usr/bin/gh), and the words that follow it up to a separator.
GH_AT_COMMAND = re.compile(COMMAND_START + r'(?P<gh>(?:[^\s;&|()`]*/)?gh)(?=[\s;&|)`]|$)')
GH_WORD = re.compile(r'[ \t]*(?P<word>[^\s;&|()<>`]+)')
UNREADABLE_WORD = re.compile(r'[\'"$`\\*?{}\[\]]')
# gh's built-in commands (`gh help`, gh 2.106): anything else is an alias or an extension, which
# can run `pr merge` under another name. `copilot` is left out: it runs another agent, which can
# merge, and no planned step uses it.
GH_BUILTINS = frozenset({
    'agent-task', 'alias', 'api', 'attestation', 'auth', 'browse', 'cache', 'codespace',
    'completion', 'config', 'discussion', 'event', 'extension', 'gist', 'gpg-key', 'help',
    'issue', 'label', 'licenses', 'org', 'pr', 'preview', 'project', 'release', 'repo',
    'ruleset', 'run', 'search', 'secret', 'skill', 'ssh-key', 'status', 'variable', 'version',
    'workflow'})
# Subcommands refused outright: `gh alias import` (a file of aliases, unseen) and `gh extension
# exec` (runs an extension by name).
GH_REFUSED_SUBCOMMANDS = {'alias': {'import'}, 'extension': {'exec'}}
# The same command named in text (a quoted script for a shell, a pipe into one), with any words
# between gh and `merge`, such as global flags.
MERGE_TEXT = re.compile(r'(?:^|[^\w./-])(?:\S*/)?gh\s[^;&|\n]*?\bmerge(?![\w-])')
# Other ways to merge a pull request through `gh api`: the REST merge endpoints, GraphQL
# mutations and a percent-encoded path under /pulls/. The command is matched as written, with
# its quotes taken out, and percent-decoded (merge_routes()).
MERGE_ELSEWHERE = re.compile(
    r'\bgh\s[^;&|\n]*\bapi\b[^;&|\n]*(?:/merges?(?![\w-])|mergePullRequest|enablePullRequestAutoMerge'
    r'|enqueuePullRequest)'
    r'|\bgh\s[^;&|\n]*\bapi\b[^;&|\n]*pulls(?:/|%2f)[^\s;&|]*%[0-9a-f]{2}'
    r'|\bgh\s+alias\s+set\b[^;&|\n]*\bmerge\b', re.IGNORECASE)
# curl, wget and HTTPie: agents use gh for GitHub, so any call of theirs to api.github.com (any
# host form, path or method) is refused; so is one with ANSI-C or locale quoting ($'...',
# $"...") in its own arguments, which can spell the host with escapes, and one that reads its
# URLs from a file (-K/--config, -i/--input-file) on a line that mentions github.
HTTP_TOOL = re.compile(r'(?:^|[\s;&|(`])(?:\S*/)?(?:curl|wget|https?|xh)(?=\s|$)')
GITHUB_API_HOST = re.compile(r'api\.github\.com', re.IGNORECASE)
SHELL_QUOTING = re.compile(r'\$[\'"]')
HTTP_URL_FILE = re.compile(r'(?:^|\s)(?:-K\S*|--config\b|-i\b|--input-file\b)')
# `gh api`: its endpoint (the first word that is not a flag or a flag's value) must be plain,
# with no `$`, backtick, glob or brace character (`*?[]{}`), since the shell or gh could turn it
# into a merge endpoint.
GH_API_CALL = re.compile(r'\bgh\s[^;&|\n]*?\bapi\b')
GH_API_VALUE_FLAGS = {'-X', '--method', '-H', '--header', '-f', '--raw-field', '-F', '--field',
                      '--input', '-q', '--jq', '-t', '--template', '--hostname', '--cache', '-p',
                      '--preview', '-R', '--repo'}
GH_API_UNREADABLE_PATH = re.compile(r'[$`*?\[\]{}]')
# `gh api graphql`: its query must be given inline as a literal (`-f`/`-F`/`--field`/
# `--raw-field` query=...), with no `$`, backtick, `@file`, `--input` or redirection anywhere
# in the command, since a query that cannot be read could be a merge mutation.
GRAPHQL_CALL = re.compile(r'\bgh\s[^;&|\n]*?\bapi\b[^;&|\n]*?\bgraphql\b', re.IGNORECASE)
GRAPHQL_INLINE_QUERY = re.compile(r'(?:^|\s)(?:-[fF]|--(?:raw-)?field)(?:\s+|=)?[\'"]?query=(?!@)')
GRAPHQL_UNREADABLE = re.compile(r'[$`<]|--input\b|query=@|\\')
MERGE_VALUE_OPTIONS = {'-A', '--author-email', '-b', '--body', '-F', '--body-file',
                       '--match-head-commit', '-t', '--subject', '-R', '--repo'}
PR_URL = re.compile(r'https://github\.com/[\w.-]+/[\w.-]+/pull/\d+/?')
GH_VIEW_TIMEOUT = 6  # seconds; the hook's own timeout in .claude/settings.json is 10
# The Change heading, with or without more words after it, as an ATX heading (`## Change ...`)
# or a setext heading (its text over a line of = or -).
CHANGE_HEADING = re.compile(r'\s{0,3}(?P<level>#{1,6})\s+[*_]*change\b.*', re.IGNORECASE)
CHANGE_TEXT = re.compile(r'\s{0,3}[*_]*change\b.*', re.IGNORECASE)
SETEXT_UNDERLINE = re.compile(r'\s{0,3}(?:=+|-+)\s*')
ANY_HEADING = re.compile(r'\s{0,3}(?P<level>#{1,6})(?:\s|$)')
# The template's own lines (.github/pull_request_template.md in each repo): its instruction,
# ending `write "Not a production change" and delete the list.`, and the list's labels left
# empty once their <!-- --> placeholders are taken out.
TEMPLATE_INSTRUCTION = re.compile(r'write\s+["“]Not a production change["”]\s+and delete the list\.$')
EMPTY_LABEL = re.compile(r'[-*+]\s+\*\*[\w ]+:\*\*')
NOT_PRODUCTION = re.compile(r'not a production change\.?', re.IGNORECASE)

PRODUCTION_REASON = ("The pull request's Change section is filled, so it is a production change "
                     "(ADR 1063), and production changes are merged by the operator; report it to "
                     "the operator instead of merging it.")
MERGE_FETCH_REASON = ("The pull request's body could not be read with `gh pr view` to check its "
                      "Change section, so the merge is refused (fail closed): production changes "
                      "are merged by the operator.")
MERGE_FORM_REASON = ("`gh pr merge` is checked only as the only command on the line: no other "
                     "command before or after it (an earlier one could change the repository, the "
                     "branch or the environment), one merge, its words unquoted, no prefix, "
                     "substitution, variable or redirection; run it on its own. Production changes "
                     "are merged by the operator.")
MERGE_ELSEWHERE_REASON = ("Pull requests are merged only with `gh pr merge`, which checks for a "
                          "production change, never through `gh api` (its endpoint must be plain), "
                          "a GraphQL query that is not an inline literal, curl, wget or HTTPie to "
                          "api.github.com (use gh for GitHub), a percent-encoded pull-request path "
                          "or a `gh` alias: production "
                          "changes are merged by the operator.")
GH_FORM_REASON = ("gh is run only with one of its built-in commands, named in plain words, with no "
                  "flag before the command but -R/--repo, --help and --version (an alias, an "
                  "extension, `gh alias import` or `gh extension exec` could hide a merge, and "
                  "production changes are merged by the operator).")


def change_section_filled(body):
    """Return True if a pull request's body has a Change section with any content beyond the
    template's own instruction, empty labels and <!-- --> placeholders. The Change heading may
    have more words after it, and be an ATX or a setext heading. The section ends at the next
    ATX heading of the same or a higher level; a setext heading inside it is counted as content
    (fail closed). The section counts as not filled only when its one line of content is "Not a
    production change" whole (a trailing period and spaces aside), the template's answer for any
    other change. Anything else counts as filled: content, an untouched template (its
    instruction and empty labels only) or an empty section, which are unanswered (fail closed),
    and an unclosed comment."""
    text = re.sub(r'<!--.*?-->', '', body, flags=re.S)
    if '<!--' in text:
        return True
    lines = text.splitlines()
    for start, line in enumerate(lines):
        heading = CHANGE_HEADING.fullmatch(line)
        if heading:
            level, first = len(heading['level']), start + 1
        elif (CHANGE_TEXT.fullmatch(line) and start + 1 < len(lines)
              and SETEXT_UNDERLINE.fullmatch(lines[start + 1])):
            level, first = (1 if '=' in lines[start + 1] else 2), start + 2
        else:
            continue
        content = []
        for rest in lines[first:]:
            other = ANY_HEADING.match(rest)
            if other and len(other['level']) <= level:
                break
            rest = rest.strip()
            if rest and not TEMPLATE_INSTRUCTION.search(rest) and not EMPTY_LABEL.fullmatch(rest):
                content.append(rest)
        if not (len(content) == 1 and NOT_PRODUCTION.fullmatch(content[0])):
            return True
    return False


def gh_api_path_unreadable(text):
    """Return True when the `gh api` command at the start of `text` (up to a separator) cannot
    be read, or its endpoint holds a `$`, backtick, glob or brace character."""
    parts = split_segments(text)
    if parts is None:
        return True
    try:
        words = shlex.split(parts[0], posix=True)
    except ValueError:
        return True
    if 'api' not in words:
        return True
    rest = iter(words[words.index('api') + 1:])
    for word in rest:
        if word in GH_API_VALUE_FLAGS:
            next(rest, None)
        elif word.startswith('-') and word != '-':
            continue
        else:
            return bool(GH_API_UNREADABLE_PATH.search(word))
    return False


def merge_routes(command):
    """Return True when a command merges, or could merge, through another route than `gh pr
    merge`: MERGE_ELSEWHERE, matched on the command as written, without quotes and
    percent-decoded; curl, wget or HTTPie to api.github.com, with ANSI-C or locale quoting in
    their own arguments, or reading URLs from a file on a line that mentions github; a `gh api`
    endpoint that is not plain (gh_api_path_unreadable()); or `gh api graphql` with a query that
    is not an inline literal."""
    unquoted = re.sub(r'[\'"\\]', '', command)
    forms = (command, unquoted, urllib.parse.unquote(command), urllib.parse.unquote(unquoted))
    if any(MERGE_ELSEWHERE.search(form) for form in forms):
        return True
    for form in (command, unquoted):
        for match in HTTP_TOOL.finditer(form):
            parts = split_segments(form[match.start():])
            segment = parts[0] if parts is not None else form[match.start():]
            if (GITHUB_API_HOST.search(segment) or GITHUB_API_HOST.search(urllib.parse.unquote(segment))
                    or (form is command and SHELL_QUOTING.search(segment))
                    or (HTTP_URL_FILE.search(segment) and re.search('github', command, re.IGNORECASE))):
                return True
    for match in GH_API_CALL.finditer(command):
        if gh_api_path_unreadable(command[match.start():]):
            return True
    for match in GRAPHQL_CALL.finditer(command):
        parts = split_segments(command[match.start():])
        segment = parts[0] if parts is not None else None
        if (segment is None or GRAPHQL_UNREADABLE.search(segment)
                or not GRAPHQL_INLINE_QUERY.search(segment)):
            return True
    return False


def gh_command(command, position):
    """Read the gh command whose words start at `position` (just after the word gh), as gh
    reads them: global flags (-R/--repo and its value, --help, --version), the command, and for
    `gh pr` its flags and subcommand. Return (kind, repo, end): kind is 'unreadable' (a word
    that is quoted, holds a variable, glob or escape, or a flag gh would not take there),
    'refused' (not a built-in command, `gh alias import`, `gh extension exec`), 'bare' (no
    command, or `gh pr` with no subcommand), 'merge' (`gh pr merge`, end where its own words
    start) or 'other'; repo is the -R/--repo value given before the subcommand."""
    words = []
    while True:
        word = GH_WORD.match(command, position)
        if not word:
            break
        words.append((word['word'], word.end()))
        position = word.end()
    repo = None

    def skip_flags(index):
        nonlocal repo
        while index < len(words) and words[index][0].startswith('-'):
            flag = words[index][0]
            if UNREADABLE_WORD.search(flag):
                return None
            if flag in ('-R', '--repo'):
                if index + 1 >= len(words) or UNREADABLE_WORD.search(words[index + 1][0]):
                    return None
                repo, index = words[index + 1][0], index + 2
            elif flag.startswith('--repo='):
                repo, index = flag.split('=', 1)[1], index + 1
            elif flag.startswith('-R') and not flag.startswith('-R-'):
                repo, index = flag[2:], index + 1
            elif flag in ('-h', '--help', '--version') or flag.startswith(('--help=', '--version=')):
                index += 1
            else:
                return None
        return index

    index = skip_flags(0)
    if index is None:
        return 'unreadable', None, None
    if index >= len(words):
        return 'bare', repo, None
    name = words[index][0]
    if UNREADABLE_WORD.search(name):
        return 'unreadable', None, None
    if name not in GH_BUILTINS:
        return 'refused', None, None
    if name in GH_REFUSED_SUBCOMMANDS:
        following = words[index + 1][0] if index + 1 < len(words) else ''
        if UNREADABLE_WORD.search(following):
            return 'unreadable', None, None
        if following in GH_REFUSED_SUBCOMMANDS[name]:
            return 'refused', None, None
    if name != 'pr':
        return 'other', repo, None
    index = skip_flags(index + 1)
    if index is None:
        return 'unreadable', None, None
    if index >= len(words):
        return 'bare', repo, None
    if UNREADABLE_WORD.search(words[index][0]):
        return 'unreadable', None, None
    if words[index][0] == 'merge':
        return 'merge', repo, words[index][1]
    return 'other', repo, None


def merge_target(tail):
    """Return (ref, repo) from the words after `gh pr merge`, or None when they cannot be
    read for certain: a substitution, variable, redirection, glob or a second operand."""
    if re.search(r'[$`<>*?\\]', tail):
        return None
    try:
        words = shlex.split(tail, posix=True)
    except ValueError:
        return None
    refs, repo, rest = [], None, iter(words)
    for word in rest:
        if word in MERGE_VALUE_OPTIONS:
            value = next(rest, None)
            if value is None:
                return None
            if word in ('-R', '--repo'):
                repo = value
        elif word.startswith('--repo='):
            repo = word.split('=', 1)[1]
        elif word.startswith('-R') and len(word) > 2:
            repo = word[2:]
        elif word.startswith('-') and word != '-':
            continue
        else:
            refs.append(word)
    if len(refs) > 1:
        return None
    return (refs[0] if refs else None), repo


def merge_refusal(command, cwd=None, run=subprocess.run):
    """Return the reason a `gh pr merge` in a command is refused, or None.

    Every gh at a command's place is read as gh reads its words (gh_command()): global flags
    and their values are skipped, and a form that cannot be read, a command that is not one of
    gh's built-ins (an alias or an extension), `gh alias import` and `gh extension exec` are
    refused. A merge through `gh api`, a GraphQL query that is not an inline literal, a direct
    call to the API's merge or GraphQL endpoint, or a percent-encoded pull-request path is
    refused outright (merge_routes()).

    The pull request is the one `gh pr merge` would merge: the number, URL or branch given,
    or, with none, the current branch's, read in the session's folder (the hook input's
    `cwd`). Its body is read with `gh pr view <ref> --json body`, and the merge is refused
    when its Change section is filled (change_section_filled()). Fail closed: when the body
    cannot be read (gh missing, an error, no pull request, a timeout after GH_VIEW_TIMEOUT
    seconds, output that is not JSON) or the command's form cannot be read for certain, the
    merge is refused, since an unread body could be a production change. A command that
    does not run `gh pr merge` is otherwise untouched, and gh is not called."""
    unquoted = re.sub(r'[\'"\\]', '', command)
    if merge_routes(command):
        return MERGE_ELSEWHERE_REASON
    merges = []
    for match in GH_AT_COMMAND.finditer(command):
        kind, repo, end = gh_command(command, match.end())
        if kind in ('unreadable', 'refused'):
            return GH_FORM_REASON
        if kind == 'bare' and RUNS_CODE.search(command):
            # `xargs gh` or `xargs gh pr` takes its command from standard input, unseen.
            return GH_FORM_REASON
        if kind == 'merge':
            merges.append((match, repo, end))
    if not merges:
        # Only text naming it, such as a grep pattern: refused if the command can run text.
        if MERGE_TEXT.search(unquoted) and RUNS_CODE.search(command):
            return MERGE_FORM_REASON
        return None
    if len(merges) != 1 or len(MERGE_TEXT.findall(unquoted)) > 1:
        return MERGE_FORM_REASON
    match, global_repo, end = merges[0]
    if command[:match.start('gh')].strip():
        return MERGE_FORM_REASON
    parts = split_segments(command[end:])
    if parts is not None and any(part.strip() for part in parts[1:]):
        return MERGE_FORM_REASON
    target = merge_target(parts[0]) if parts is not None else None
    if target is None:
        return MERGE_FORM_REASON
    ref, repo = target
    if global_repo and repo and global_repo != repo:
        return MERGE_FORM_REASON
    repo = repo or global_repo
    args = ['gh', 'pr', 'view'] + ([ref] if ref else []) + (['--repo', repo] if repo else []) \
        + ['--json', 'body']
    try:
        result = run(args, capture_output=True, text=True, stdin=subprocess.DEVNULL,
                     timeout=GH_VIEW_TIMEOUT,
                     cwd=cwd if isinstance(cwd, str) and os.path.isdir(cwd) else None)
        body = json.loads(result.stdout)['body'] if result.returncode == 0 else None
    except (OSError, subprocess.SubprocessError, ValueError, KeyError, TypeError):
        body = None
    if not isinstance(body, str):
        return MERGE_FETCH_REASON
    return PRODUCTION_REASON if change_section_filled(body) else None


def decide(event):
    """Return the reason a tool call is refused, or None if it is allowed."""
    tool = event.get('tool_name')
    tool_input = event.get('tool_input') or {}
    if not isinstance(tool_input, dict):
        return "The tool call's input could not be read, so the call is refused."
    if tool == 'Bash':
        command = tool_input.get('command') or ''
        return check(command) or merge_refusal(command, event.get('cwd'))
    if tool in FILE_TOOLS:
        return check_file_tool(tool_input)
    return None


def main():
    try:
        event = json.load(sys.stdin)
        if not isinstance(event, dict):
            raise ValueError('not a JSON object')
    except ValueError:
        reason = "The hook's input could not be read, so the call is refused."
    else:
        reason = decide(event)
    if reason:
        json.dump({'hookSpecificOutput': {
            'hookEventName': 'PreToolUse',
            'permissionDecision': 'deny',
            'permissionDecisionReason': f'Refused by tools/claude_guard_hook.py: {reason} '
                                        'If this step is needed, stop and ask the operator.',
        }}, sys.stdout)
    return 0


if __name__ == '__main__':
    sys.exit(main())
