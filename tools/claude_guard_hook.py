#!/usr/bin/env python3
# This program is licensed under the terms of the GNU General Public License v3.0.
"""Claude Code PreToolUse hook: refuse shell commands that work around a security control.

Reads the hook's JSON from stdin and, for a Bash command, refuses it (a "deny" decision
with the reason, which Claude Code passes back to Claude) when it would:
  - send Git through the GitHub CLI's token or any other credential helper, or rewrite
    a remote's address with `-c url.<...>.insteadOf`, instead of SSH with the security
    keys, which needs a YubiKey touch for each new connection (workstation YubiKey
    guide; decision log, 2026-12-07)
  - give Git an HTTPS address for GitHub or GitLab
  - print or copy the GitHub CLI's token (`gh auth token`)
  - touch a file that holds cached credentials: the AWS CLI's and SSO caches, the AWS
    credentials file, or the GitHub CLI's hosts file
Anything else is allowed (exit 0 with no output). The rules hold whatever Claude intends,
so a blocked step is handed to the operator rather than rerouted.

Configured in .claude/settings.json. Risk R18 in docs/security/risk-register.md.
"""
import json
import re
import sys

RULES = [
    (re.compile(r'gh\s+auth\s+git-credential'),
     "Git must not use the GitHub CLI's token: push and pull over SSH, which needs a YubiKey touch."),
    (re.compile(r'gh\s+auth\s+token'),
     "The GitHub CLI's token is not printed or passed on."),
    (re.compile(r'credential\.helper|credential\.https?://'),
     "Git's credential helper is not changed: Git to GitHub and GitLab goes over SSH with the security keys."),
    (re.compile(r'\bgit\b.*\burl\.[^\s=]*\.(push)?insteadof', re.IGNORECASE),
     "Git's address rewriting is not overridden: it is what keeps Git on SSH."),
    (re.compile(r'\bgit\b.*https://(www\.)?(github|gitlab)\.com', re.IGNORECASE),
     "Git uses SSH addresses for GitHub and GitLab (git@github.com:...), never HTTPS."),
    (re.compile(r'\.aws/(cli/cache|sso/cache|credentials)|\.config/gh/hosts\.yml'),
     "Files that hold cached credentials are not read, copied or changed; list folder names only."),
]


def check(command):
    """Return the reason a command is refused, or None if it is allowed."""
    for pattern, reason in RULES:
        if pattern.search(command):
            return reason
    return None


def main():
    try:
        event = json.load(sys.stdin)
    except (json.JSONDecodeError, ValueError):
        return 0
    if event.get('tool_name') != 'Bash':
        return 0
    command = (event.get('tool_input') or {}).get('command') or ''
    reason = check(command)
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
