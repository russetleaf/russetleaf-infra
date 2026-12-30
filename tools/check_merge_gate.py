#!/usr/bin/env python3
# This program is licensed under the terms of the GNU General Public License v3.0.
"""Merge gate: a production change needs the operator's approving review of its last commit.

A required check (decision brief 259, option D, part (b)): it fails while a pull request is a
production change under ADR 1063 and no approving review by the configured approver covers the
pull request's head commit. GitHub then refuses the merge however it is attempted, so the line
between agents' merges and the operator's no longer rests only on the guard hook reading the
agent's own command (OWASP LLM06, prevention 7: "Implement authorization in downstream
systems").

Production is decided in two ways:
  - the body: a filled Change section, by the guard hook's own function,
    `change_section_filled()` in tools/claude_guard_hook.py, imported here so the two never
    disagree;
  - the paths (optional, `--production-paths`): any changed file matching one of the patterns
    counts as production whatever the body says. The body can only add production, never take
    it away.

KNOWN GAP (PENDING agent-merge-gate brief: production classification): the body is written by
whoever opens the pull request, which may be the agent the gate is meant to hold. An agent that
writes "Not a production change", or deletes the Change heading, makes the body test pass, and
without `--production-paths` the gate then passes with no approval. `--production-paths` closes
the gap only for the paths it lists. How production is classified is a pending decision brief.

The check passes when:
  - the pull request is not a production change by either test; or
  - the approver's latest review that approves, requests changes or was dismissed is an
    approval whose commit is the head commit of the event that started the run. A comment-only
    or pending review changes nothing; a later push, a request for changes or a dismissal ends
    the approval.

Input, as JSON:
  --pull FILE     the pull request: `gh api repos/<owner>/<repo>/pulls/<n>`, or a GitHub event
                  payload holding it under "pull_request"; "-" (the default) reads stdin. An
                  object with "body", "head_sha" and "reviews" is read as all three at once.
  --head-sha SHA  the head commit from the event (`github.event.pull_request.head.sha`). An
                  approval counts only for this commit, and the run fails when the pull request
                  read has a different head (a push came after the event; its own run judges it).
                  Default: the head commit in --pull.
  --reviews FILE  the reviews: `gh api --paginate repos/<owner>/<repo>/pulls/<n>/reviews` (its
                  pages, one JSON array after another, are joined).
  --approver ID   the approver's numeric GitHub user ID (a login is refused, since logins can be
                  renamed and reused); default: the environment variable MERGE_GATE_APPROVER.
                  Nothing is hard-coded.
  --production-paths FILE
                  PENDING agent-merge-gate brief: production classification. Patterns, one per
                  line (blank lines and `#` comments skipped), read from the base branch: `*`
                  matches within one path segment, `**` across segments, `?` one character, and
                  a pattern ending in `/` matches everything under that folder.
  --files FILE    the changed files: `gh api --paginate repos/<owner>/<repo>/pulls/<n>/files`
                  (each file's "filename" and, for a rename, "previous_filename"); required with
                  --production-paths. GitHub's endpoint lists at most 3000 files, so the number
                  read must equal the pull request's "changed_files", or the gate fails closed.

Exit 0: the gate passes. Exit 1: a production change without the approval, or a head commit that
differs from the event's. Exit 2: input or configuration that cannot be read (fail closed):
unreadable JSON, a missing body or head commit, reviews or files that are not a list, a number of
changed files read that differs from (or has no) the pull request's "changed_files", a pattern
file with no patterns, an approver that is not a numeric ID, or no approver set for a production
change.

Usage: tools/check_merge_gate.py [--approver <user-id>] [--pull <file>] [--head-sha <sha>]
                                 [--reviews <file>] [--production-paths <file> --files <file>]
"""
import argparse
import json
import os
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from claude_guard_hook import change_section_filled  # noqa: E402  (after the path is set)

APPROVER_ENV = 'MERGE_GATE_APPROVER'
SHA = re.compile(r'[0-9a-f]{40}')
USER_ID = re.compile(r'[1-9][0-9]*')
# Review states that decide the approver's position; COMMENTED and PENDING do not.
DECISIVE = {'APPROVED', 'CHANGES_REQUESTED', 'DISMISSED'}


class Unreadable(Exception):
    """Input or configuration the gate cannot read; it fails closed."""


def load_json_values(text):
    """Return every JSON value in `text`, which may hold several one after another."""
    decoder, values, position = json.JSONDecoder(), [], 0
    while True:
        while position < len(text) and text[position].isspace():
            position += 1
        if position == len(text):
            break
        try:
            value, position = decoder.raw_decode(text, position)
        except ValueError as error:
            raise Unreadable(f'the input is not JSON ({error})') from None
        values.append(value)
    if not values:
        raise Unreadable('the input is empty')
    return values


def read_pull(value):
    """Return (body, head_sha, reviews or None) from a pull request, an event or a combined object."""
    if not isinstance(value, dict):
        raise Unreadable('the pull request is not a JSON object')
    if 'head_sha' in value:
        body, head, reviews = value.get('body', ...), value['head_sha'], value.get('reviews')
    else:
        pull = value.get('pull_request', value)
        if not isinstance(pull, dict):
            raise Unreadable('the event has no pull request object')
        head_obj = pull.get('head')
        head = head_obj.get('sha') if isinstance(head_obj, dict) else None
        body, reviews = pull.get('body', ...), None
    if body is ...:
        raise Unreadable("the pull request has no body field")
    if body is None:  # GitHub sends null for an empty body
        body = ''
    if not isinstance(body, str):
        raise Unreadable('the pull request body is not text')
    if not isinstance(head, str) or not SHA.fullmatch(head):
        raise Unreadable('the pull request head commit is missing or not a commit SHA')
    return body, head, reviews


def read_pages(values, what):
    """Join pages (each a JSON array of objects) into one list."""
    items = []
    for page in values:
        if not isinstance(page, list):
            raise Unreadable(f'the {what} are not a JSON array')
        items.extend(page)
    if not all(isinstance(item, dict) for item in items):
        raise Unreadable(f'one of the {what} is not a JSON object')
    return items


def read_reviews(values):
    """Join the review pages into one list of review objects."""
    reviews = read_pages(values, 'reviews')
    for review in reviews:
        if not isinstance(review.get('user'), (dict, type(None))):
            raise Unreadable('a review has a user that is not a JSON object')
    return reviews


def changed_files_count(value):
    """Return the pull request's "changed_files" from a pull request, an event or a combined
    object, or None when it has none."""
    pull = value.get('pull_request', value) if isinstance(value, dict) else None
    count = pull.get('changed_files') if isinstance(pull, dict) else None
    if isinstance(count, bool) or not isinstance(count, int) or count < 0:
        return None
    return count


def read_files(values, expected=None):
    """Return every path a pull request changes, renames' old paths included.

    GitHub's list of a pull request's files stops at 3000, so the number of files read must equal
    `expected`, the pull request's "changed_files"; a missing count or a different number is
    unreadable (fail closed), since an unlisted file could be a production path."""
    items = read_pages(values, 'changed files')
    if expected is None:
        raise Unreadable('the pull request has no changed_files count to check the file list '
                         'against')
    if len(items) != expected:
        raise Unreadable(f'{len(items)} changed files were read but the pull request has '
                         f'{expected} (GitHub lists at most 3000)')
    paths = []
    for item in items:
        name = item.get('filename')
        if not isinstance(name, str) or not name:
            raise Unreadable('a changed file has no filename')
        paths.append(name)
        previous = item.get('previous_filename')
        if isinstance(previous, str) and previous:
            paths.append(previous)
    return paths


def pattern_regex(pattern):
    """Translate a path pattern (`*`, `**`, `?`, a trailing `/` for a folder) into a regex."""
    folder = pattern.endswith('/')
    pattern = pattern.strip('/')
    out, index = [], 0
    while index < len(pattern):
        if pattern.startswith('**/', index):
            out.append('(?:.*/)?')
            index += 3
        elif pattern.startswith('**', index):
            out.append('.*')
            index += 2
        elif pattern[index] == '*':
            out.append('[^/]*')
            index += 1
        elif pattern[index] == '?':
            out.append('[^/]')
            index += 1
        else:
            out.append(re.escape(pattern[index]))
            index += 1
    return re.compile(''.join(out) + ('/.*' if folder else ''))


def read_patterns(text):
    """Return the compiled patterns of a production-paths file; none at all is unreadable."""
    patterns = [line.strip() for line in text.splitlines()]
    patterns = [line for line in patterns if line and not line.startswith('#')]
    if not patterns:
        raise Unreadable('the production-paths file has no patterns')
    return [(line, pattern_regex(line)) for line in patterns]


def production_paths(files, patterns):
    """Return the changed files that match a production pattern, each with its pattern."""
    return [(path, line) for path in files for line, regex in patterns if regex.fullmatch(path)]


def by_approver(review, approver):
    """Return True if the review's author is the approver, by numeric user ID."""
    user_id = (review.get('user') or {}).get('id')
    return isinstance(user_id, int) and not isinstance(user_id, bool) and str(user_id) == approver


def approved(reviews, head, approver):
    """Return (passes, reason): whether the approver's standing review approves the head commit.

    Reviews are taken in the order GitHub lists them (oldest first); the approver's last decisive
    review (approved, changes requested or dismissed) is the standing one."""
    standing = None
    for review in reviews:
        if by_approver(review, approver) and review.get('state') in DECISIVE:
            standing = review
    if standing is None:
        return False, f'no approving review by user {approver}'
    state, commit = standing.get('state'), standing.get('commit_id')
    if state == 'DISMISSED':
        return False, f"user {approver}'s approval was dismissed"
    if state != 'APPROVED':
        return False, f'user {approver} requested changes'
    if commit != head:
        return False, (f"user {approver}'s approval is of commit {str(commit)[:12]}, not the "
                       f'head commit {head[:12]}')
    return True, f'approved by user {approver} at the head commit {head[:12]}'


def production_reasons(body, files=None, patterns=None):
    """Return why a pull request is a production change (empty when it is not)."""
    reasons = []
    if patterns is not None:
        if files is None:
            raise Unreadable('--production-paths needs the changed files (--files)')
        for path, line in production_paths(files, patterns):
            reasons.append(f'{path} matches the production path {line}')
    if change_section_filled(body):
        reasons.append('the Change section is filled')
    return reasons


def gate(body, head, reviews, approver, files=None, patterns=None, read_head=None):
    """Return (exit code, message) for a pull request's body, head commit, reviews and approver."""
    if read_head is not None and read_head != head:
        return 1, (f"Merge gate failed: the pull request's head is now {read_head[:12]}, not the "
                   f"event's {head[:12]}; a push came after the event, and its own run judges it.")
    reasons = production_reasons(body, files, patterns)
    if not reasons:
        return 0, 'Merge gate passed: not a production change.'
    if not approver:
        raise Unreadable(f'no approver is set (--approver or {APPROVER_ENV}), so a production '
                         'change cannot be checked')
    if not USER_ID.fullmatch(approver):
        raise Unreadable('the approver must be a numeric GitHub user ID, not a login')
    if reviews is None:
        raise Unreadable('no reviews were given (--reviews)')
    why = '; '.join(reasons)
    passes, reason = approved(reviews, head, approver)
    if passes:
        return 0, f'Merge gate passed: a production change ({why}), {reason}.'
    return 1, (f'Merge gate failed: this is a production change (ADR 1063: {why}), and it needs '
               f'an approving review by user {approver} of the head commit {head[:12]}; found '
               f'{reason}. The operator reviews and approves it, then this check runs again.')


def read_file(path):
    try:
        return sys.stdin.read() if path == '-' else Path(path).read_text(encoding='utf-8')
    except (OSError, UnicodeDecodeError) as error:
        raise Unreadable(f'{path} could not be read ({error})') from None


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('--approver', default=os.environ.get(APPROVER_ENV, ''),
                        help=f"the approver's numeric user ID (default: ${APPROVER_ENV})")
    parser.add_argument('--pull', default='-', help='the pull request or event JSON ("-": stdin)')
    parser.add_argument('--head-sha', help='the head commit from the event')
    parser.add_argument('--reviews', help='the reviews JSON, from gh api --paginate')
    parser.add_argument('--production-paths',
                        help='PENDING: production path patterns, one per line')
    parser.add_argument('--files', help='the changed files JSON, from gh api --paginate')
    args = parser.parse_args(argv)
    try:
        values = load_json_values(read_file(args.pull))
        if len(values) != 1:
            raise Unreadable('the pull request input holds more than one JSON value')
        body, read_head, reviews = read_pull(values[0])
        head = read_head
        if args.head_sha is not None:
            head = args.head_sha.strip()
            if not SHA.fullmatch(head):
                raise Unreadable('--head-sha is not a commit SHA')
        if args.reviews:
            reviews = read_reviews(load_json_values(read_file(args.reviews)))
        elif reviews is not None:
            reviews = read_reviews([reviews])
        patterns = files = None
        if args.production_paths:
            patterns = read_patterns(read_file(args.production_paths))
        if args.files:
            files = read_files(load_json_values(read_file(args.files)),
                               changed_files_count(values[0]))
        code, message = gate(body, head, reviews, args.approver.strip(), files, patterns,
                             read_head)
    except Unreadable as error:
        print(f'Merge gate failed (fail closed): {error}.', file=sys.stderr)
        return 2
    print(message, file=sys.stdout if code == 0 else sys.stderr)
    return code


if __name__ == '__main__':
    sys.exit(main())
