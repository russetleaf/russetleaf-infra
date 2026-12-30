#!/usr/bin/env python3
# This program is licensed under the terms of the GNU General Public License v3.0.
"""Tests for check_merge_gate.py. Nothing is run or written outside a temporary folder."""
import base64
import io
import json
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_merge_gate as gate

HEAD = 'a' * 40
OLDER = 'b' * 40
APPROVER_LOGIN = 'operator-login'
APPROVER = '1001'

NOT_PRODUCTION = """## Summary

Docs only.

## Change

Not a production change

## Checklist
"""

PRODUCTION = """## Summary

A workflow change.

## Change

- **Type:** normal
- **Risk:** medium, it changes a required check

## Checklist
"""

PATTERNS = gate.read_patterns("""# production paths
.github/workflows/
renovate/**
scripts/lib/*.sh
""")


def review(state, commit=HEAD, login=APPROVER_LOGIN, user_id=int(APPROVER)):
    return {'user': {'login': login, 'id': user_id}, 'state': state, 'commit_id': commit}


REPO = 'example-org/example-repo'
BASE_REF = 'main'
BASE_LIST = """# production paths
.github/
renovate/
scripts/lib/
tools/
"""
DOCS_FILE = [{'filename': 'docs/overview.md'}]


def contents_reply(text):
    """The contents API's reply for a file."""
    return json.dumps({'type': 'file', 'encoding': 'base64',
                       'content': base64.encodebytes(text.encode('utf-8')).decode('ascii')})


class FakeApi:
    """Stands in for gh_api: serves the paths list per ref and the changed files; records calls."""

    def __init__(self, lists=None, files_text=None, reviews_text='[]'):
        self.lists = {BASE_REF: contents_reply(BASE_LIST)} if lists is None else lists
        self.files_text = json.dumps(DOCS_FILE) if files_text is None else files_text
        self.reviews_text = reviews_text
        self.calls = []

    def __call__(self, path, paginate=False):
        self.calls.append((path, paginate))
        prefix = f'repos/{REPO}/contents/{gate.PATHS_FILE}?ref='
        if path.startswith(prefix):
            ref = path[len(prefix):]
            if ref not in self.lists:
                raise gate.Unreadable(f'the API read of {path} failed (HTTP 404: Not Found)')
            return self.lists[ref]
        if path == f'repos/{REPO}/pulls/7/files?per_page=100':
            return self.files_text
        if path == f'repos/{REPO}/pulls/7/reviews?per_page=100':
            if self.reviews_text is None:
                raise gate.Unreadable(f'the API read of {path} failed (HTTP 502)')
            return self.reviews_text
        raise AssertionError(f'unexpected API read {path}')


def pull(body, head=HEAD, changed_files=1, author_id=None, head_ref=None, base_ref=BASE_REF):
    value = {'number': 7, 'body': body, 'head': {'sha': head}}
    if base_ref is not None:
        value['base'] = {'ref': base_ref}
    if author_id is not None:
        value['user'] = {'login': 'author', 'id': author_id}
    if head_ref is not None:
        value['head']['ref'] = head_ref
    if changed_files is not None:
        value['changed_files'] = changed_files
    return value


class GateTest(unittest.TestCase):
    def test_not_production_passes_without_any_review(self):
        code, message = gate.gate(NOT_PRODUCTION, HEAD, [], APPROVER)
        self.assertEqual(code, 0)
        self.assertIn('not a production change', message)

    def test_not_production_passes_with_no_approver_set(self):
        self.assertEqual(gate.gate(NOT_PRODUCTION, HEAD, None, '')[0], 0)

    def test_production_with_no_approval_fails(self):
        code, message = gate.gate(PRODUCTION, HEAD, [review('COMMENTED')], APPROVER)
        self.assertEqual(code, 1)
        self.assertIn('no approving review', message)

    def test_production_approved_at_the_head_passes(self):
        self.assertEqual(gate.gate(PRODUCTION, HEAD, [review('APPROVED')], APPROVER)[0], 0)

    def test_approver_given_as_a_login_is_refused(self):
        with self.assertRaises(gate.Unreadable):
            gate.gate(PRODUCTION, HEAD, [review('APPROVED')], APPROVER_LOGIN)

    def test_review_with_the_login_but_another_id_does_not_count(self):
        renamed = review('APPROVED', user_id=3003)
        self.assertEqual(gate.gate(PRODUCTION, HEAD, [renamed], APPROVER)[0], 1)

    def test_approval_on_an_older_commit_fails(self):
        code, message = gate.gate(PRODUCTION, HEAD, [review('APPROVED', commit=OLDER)], APPROVER)
        self.assertEqual(code, 1)
        self.assertIn('not the head commit', message)

    def test_approval_by_someone_else_fails(self):
        other = review('APPROVED', login='someone-else', user_id=2002)
        code, message = gate.gate(PRODUCTION, HEAD, [other], APPROVER)
        self.assertEqual(code, 1)
        self.assertIn('no approving review', message)

    def test_approval_then_dismissed_fails(self):
        # GitHub lists a dismissed approval with the state DISMISSED.
        code, message = gate.gate(PRODUCTION, HEAD, [review('DISMISSED')], APPROVER)
        self.assertEqual(code, 1)
        self.assertIn('dismissed', message)

    def test_approval_then_changes_requested_fails(self):
        reviews = [review('APPROVED'), review('CHANGES_REQUESTED')]
        self.assertEqual(gate.gate(PRODUCTION, HEAD, reviews, APPROVER)[0], 1)

    def test_a_comment_after_the_approval_keeps_it(self):
        reviews = [review('APPROVED'), review('COMMENTED')]
        self.assertEqual(gate.gate(PRODUCTION, HEAD, reviews, APPROVER)[0], 0)

    def test_production_with_no_approver_set_is_unreadable(self):
        with self.assertRaises(gate.Unreadable):
            gate.gate(PRODUCTION, HEAD, [review('APPROVED')], '')

    def test_an_untouched_template_counts_as_production(self):
        template = '## Change\n\n- **Type:** <!-- standard -->\n'
        self.assertEqual(gate.gate(template, HEAD, [], APPROVER)[0], 1)

    def test_head_read_later_differs_from_the_event_fails(self):
        # The event's head is approved, but the pull request read has a newer push.
        code, message = gate.gate(PRODUCTION, HEAD, [review('APPROVED')], APPROVER,
                                  read_head=OLDER)
        self.assertEqual(code, 1)
        self.assertIn("not the event's", message)

    def test_approval_of_the_live_head_but_not_the_event_head_fails(self):
        reviews = [review('APPROVED', commit=OLDER)]
        self.assertEqual(gate.gate(PRODUCTION, HEAD, reviews, APPROVER, read_head=HEAD)[0], 1)


class OperatorPullRequestTest(unittest.TestCase):
    """The default gates the operator's pull requests (fail closed); option A of
    merge-gate decision 8 (answered A) is behind --operator-prs pass."""

    def own(self, author_id=int(APPROVER), head_ref='fix/dns', operator_prs='pass', **kwargs):
        return gate.gate(PRODUCTION, HEAD, [], APPROVER, author_id=author_id,
                         head_ref=head_ref, operator_prs=operator_prs, **kwargs)

    def test_the_default_is_gate(self):
        self.assertEqual(gate.OPERATOR_PRS_DEFAULT, 'gate')

    def test_operators_own_pull_request_is_gated_by_default(self):
        code, _ = gate.gate(PRODUCTION, HEAD, [], APPROVER, author_id=int(APPROVER),
                            head_ref='fix/dns')
        self.assertEqual(code, 1)

    def test_operators_own_pull_request_passes_without_a_review(self):
        code, message = self.own()
        self.assertEqual(code, 0)
        self.assertIn("operator's own change", message)

    def test_operators_own_pull_request_passes_with_no_reviews_read(self):
        code, _ = gate.gate(PRODUCTION, HEAD, None, APPROVER, author_id=int(APPROVER),
                            head_ref='fix/dns', operator_prs='pass')
        self.assertEqual(code, 0)

    def test_operators_pull_request_from_an_agent_branch_is_gated(self):
        self.assertEqual(self.own(head_ref='agent/fix-dns')[0], 1)

    def test_someone_elses_pull_request_outside_agent_is_gated(self):
        self.assertEqual(self.own(author_id=2002)[0], 1)

    def test_unknown_author_is_gated(self):
        self.assertEqual(self.own(author_id=None)[0], 1)

    def test_unknown_branch_is_gated(self):
        self.assertEqual(self.own(head_ref=None)[0], 1)

    def test_gate_mode_requires_an_approval(self):
        self.assertEqual(self.own(operator_prs='gate')[0], 1)

    def test_gate_mode_passes_with_an_approval(self):
        code, _ = gate.gate(PRODUCTION, HEAD, [review('APPROVED')], APPROVER,
                            author_id=int(APPROVER), head_ref='fix/dns', operator_prs='gate')
        self.assertEqual(code, 0)

    def test_an_unknown_mode_is_unreadable(self):
        with self.assertRaises(gate.Unreadable):
            self.own(operator_prs='skip')

    def test_operators_pull_request_still_needs_an_approver_set(self):
        with self.assertRaises(gate.Unreadable):
            gate.gate(PRODUCTION, HEAD, [], '', author_id=int(APPROVER), head_ref='fix/dns')

    def test_a_newer_head_than_the_events_still_fails(self):
        self.assertEqual(self.own(read_head=OLDER)[0], 1)

    def test_a_string_author_id_is_not_the_operator(self):
        _, _, _, author_id, _ = gate.read_pull(pull(PRODUCTION, author_id=None) |
                                               {'user': {'id': APPROVER}})
        self.assertIsNone(author_id)


class ProductionPathsTest(unittest.TestCase):
    """Merge-gate decision 6, option A: the pattern matching."""

    def test_a_matching_path_is_production_whatever_the_body_says(self):
        code, message = gate.gate(NOT_PRODUCTION, HEAD, [], APPROVER,
                                  files=['.github/workflows/ci.yml'], patterns=PATTERNS)
        self.assertEqual(code, 1)
        self.assertIn('.github/workflows/ci.yml matches', message)

    def test_a_deleted_change_heading_does_not_escape_the_paths(self):
        self.assertEqual(gate.gate('## Summary\n\nTidy.\n', HEAD, [], APPROVER,
                                   files=['renovate/default.json'], patterns=PATTERNS)[0], 1)

    def test_a_matching_path_approved_at_the_head_passes(self):
        self.assertEqual(gate.gate(NOT_PRODUCTION, HEAD, [review('APPROVED')], APPROVER,
                                   files=['scripts/lib/common.sh'], patterns=PATTERNS)[0], 0)

    def test_no_matching_path_and_a_not_production_body_passes(self):
        self.assertEqual(gate.gate(NOT_PRODUCTION, HEAD, [], APPROVER,
                                   files=['docs/overview.md'], patterns=PATTERNS)[0], 0)

    def test_the_body_still_adds_production_when_no_path_matches(self):
        self.assertEqual(gate.gate(PRODUCTION, HEAD, [], APPROVER,
                                   files=['docs/overview.md'], patterns=PATTERNS)[0], 1)

    def test_star_stays_within_one_segment(self):
        self.assertEqual(gate.production_paths(['scripts/lib/sub/x.sh'], PATTERNS), [])

    def test_patterns_without_files_are_unreadable(self):
        with self.assertRaises(gate.Unreadable):
            gate.gate(NOT_PRODUCTION, HEAD, [], APPROVER, patterns=PATTERNS)

    def test_a_file_with_no_patterns_is_unreadable(self):
        with self.assertRaises(gate.Unreadable):
            gate.read_patterns('# only a comment\n\n')

    def test_a_rename_out_of_a_production_path_counts(self):
        files = gate.read_files([[{'filename': 'old/ci.yml',
                                   'previous_filename': '.github/workflows/ci.yml'}]], 1)
        self.assertTrue(gate.production_paths(files, PATTERNS))

    def test_fewer_files_read_than_changed_files_is_unreadable(self):
        # GitHub's file list stops at 3000; a longer pull request lists only part of it.
        page = [{'filename': f'docs/file-{n}.md'} for n in range(3000)]
        with self.assertRaises(gate.Unreadable):
            gate.read_files([page], 3001)

    def test_no_changed_files_count_is_unreadable(self):
        with self.assertRaises(gate.Unreadable):
            gate.read_files([[{'filename': 'docs/overview.md'}]], None)

    def matches(self, text, path):
        return gate.deciding_pattern(path, gate.read_patterns(text)) is not None

    def test_a_pattern_without_a_slash_matches_at_any_depth(self):
        for path in ('main.tf', 'modules/vpc/main.tf', 'a/b/c/main.tf'):
            with self.subTest(path=path):
                self.assertTrue(self.matches('main.tf\n', path))
        self.assertTrue(self.matches('vpc\n', 'modules/vpc/main.tf'))  # a folder of that name
        self.assertFalse(self.matches('main.tf\n', 'modules/main.tf.bak'))

    def test_a_leading_slash_anchors_to_the_root(self):
        self.assertTrue(self.matches('/tools/\n', 'tools/x.py'))
        self.assertFalse(self.matches('/tools/\n', 'docs/tools/x.md'))
        self.assertTrue(self.matches('/main.tf\n', 'main.tf'))
        self.assertFalse(self.matches('/main.tf\n', 'modules/main.tf'))

    def test_a_middle_slash_anchors_to_the_root(self):
        self.assertTrue(self.matches('scripts/lib\n', 'scripts/lib/common.sh'))
        self.assertFalse(self.matches('scripts/lib\n', 'old/scripts/lib/common.sh'))

    def test_a_trailing_slash_matches_a_folder_only(self):
        self.assertTrue(self.matches('docs/\n', 'docs/overview.md'))
        self.assertTrue(self.matches('docs/\n', 'modules/docs/x.md'))  # no inner slash: any depth
        self.assertFalse(self.matches('docs/\n', 'docs'))  # a file named docs
        self.assertTrue(self.matches('docs\n', 'docs'))

    def test_star_and_question_mark_stay_within_one_segment(self):
        self.assertTrue(self.matches('/scripts/*.sh\n', 'scripts/a.sh'))
        self.assertFalse(self.matches('/scripts/*.sh\n', 'scripts/lib/a.sh'))
        self.assertTrue(self.matches('/v?.tf\n', 'v1.tf'))
        self.assertFalse(self.matches('/v?.tf\n', 'v10.tf'))
        self.assertFalse(self.matches('/a?b\n', 'a/b'))

    def test_double_star_forms(self):
        self.assertTrue(self.matches('**/main.tf\n', 'main.tf'))
        self.assertTrue(self.matches('**/main.tf\n', 'a/b/main.tf'))
        self.assertTrue(self.matches('renovate/**\n', 'renovate/a/b.json'))
        self.assertFalse(self.matches('renovate/**\n', 'renovate'))
        self.assertTrue(self.matches('a/**/b\n', 'a/b'))
        self.assertTrue(self.matches('a/**/b\n', 'a/x/y/b'))
        self.assertFalse(self.matches('a/**/b\n', 'c/a/x/b'))
        self.assertFalse(self.matches('/a**b\n', 'a/x/b'))  # any other ** is a *

    def test_negation_and_the_last_matching_pattern_wins(self):
        self.assertFalse(self.matches('*.tf\n!main.tf\n', 'modules/main.tf'))
        self.assertTrue(self.matches('!main.tf\n*.tf\n', 'modules/main.tf'))
        self.assertTrue(self.matches('*.tf\n!main.tf\nmodules/\n', 'modules/main.tf'))
        self.assertTrue(self.matches('*.tf\n!main.tf\n', 'modules/vars.tf'))

    def test_escaped_hash_and_bang_are_literal(self):
        self.assertTrue(self.matches('\\#notes\n', '#notes'))
        self.assertTrue(self.matches('\\!x\n', '!x'))

    def test_a_list_of_negations_only_is_unreadable(self):
        with self.assertRaises(gate.Unreadable):
            gate.read_patterns('!docs/\n!*.md\n')

    def test_a_pattern_that_names_nothing_is_unreadable(self):
        for text in ('/\n', '!\n', '!/\n'):
            with self.subTest(text=text), self.assertRaises(gate.Unreadable):
                gate.read_patterns(text)

    def test_the_infra_style_list_every_path_but_docs_and_markdown(self):
        # Merge-gate decision 6 A for russetleaf-infra and russetleaf-gitops.
        patterns = gate.read_patterns('# every path but docs/ and Markdown\n*\n!docs/\n!*.md\n')
        production = ['main.tf', 'modules/vpc/main.tf', '.github/workflows/ci.yml',
                      'platform/kyverno/policy.yaml', 'docs.tf', 'README.mdx']
        other = ['docs/overview.md', 'docs/diagram.png', 'docs/a/b/c.svg', 'README.md',
                 'modules/vpc/README.md']
        self.assertEqual([path for path, _ in gate.production_paths(production, patterns)],
                         production)
        self.assertEqual(gate.production_paths(other, patterns), [])
        self.assertEqual(gate.production_paths(['main.tf'], patterns), [('main.tf', '*')])

    def test_changed_files_count_from_an_event(self):
        self.assertEqual(gate.changed_files_count({'pull_request': pull('', changed_files=4)}), 4)
        self.assertIsNone(gate.changed_files_count(pull('', changed_files=None)))


class MainTest(unittest.TestCase):
    def run_main(self, pull_text, reviews_text=None, approver=APPROVER, env=None, api=None,
                 repo=REPO, args=()):
        with tempfile.TemporaryDirectory() as folder:
            pull_path = Path(folder) / 'pull.json'
            pull_path.write_text(pull_text, encoding='utf-8')
            argv = ['--pull', str(pull_path)]
            if reviews_text is not None:
                reviews_path = Path(folder) / 'reviews.json'
                reviews_path.write_text(reviews_text, encoding='utf-8')
                argv += ['--reviews', str(reviews_path)]
            if approver is not None:
                argv += ['--approver', approver]
            if repo is not None:
                argv += ['--repo', repo]
            argv += list(args)
            out, err = io.StringIO(), io.StringIO()
            with mock.patch.dict('os.environ', env or {}, clear=True), \
                    mock.patch.object(gate, 'gh_api', api or FakeApi()), \
                    redirect_stdout(out), redirect_stderr(err):
                code = gate.main(argv)
        return code, out.getvalue() + err.getvalue()

    def test_api_pull_and_paginated_reviews_pass(self):
        pages = json.dumps([review('APPROVED', commit=OLDER)]) + '\n' + json.dumps([review('APPROVED')])
        code, output = self.run_main(json.dumps(pull(PRODUCTION)), pages)
        self.assertEqual(code, 0, output)

    def test_event_payload_is_read(self):
        event = {'action': 'submitted', 'pull_request': pull(PRODUCTION), 'review': {}}
        code, _ = self.run_main(json.dumps(event), json.dumps([]))
        self.assertEqual(code, 1)

    def test_combined_object_is_read(self):
        combined = {'body': PRODUCTION, 'head_sha': HEAD, 'reviews': [review('APPROVED')],
                    'number': 7, 'base_ref': BASE_REF, 'changed_files': 1}
        self.assertEqual(self.run_main(json.dumps(combined))[0], 0)

    def test_approver_from_the_environment(self):
        code, _ = self.run_main(json.dumps(pull(PRODUCTION)), json.dumps([review('APPROVED')]),
                                approver=None, env={'MERGE_GATE_APPROVER': APPROVER})
        self.assertEqual(code, 0)

    def test_operators_own_pull_request_from_an_event_is_gated_by_default(self):
        event = {'action': 'opened',
                 'pull_request': pull(PRODUCTION, author_id=int(APPROVER), head_ref='fix/dns')}
        code, output = self.run_main(json.dumps(event), json.dumps([]))
        self.assertEqual(code, 1, output)

    def test_operators_own_pull_request_from_an_event_passes_with_operator_prs_pass(self):
        event = {'action': 'opened',
                 'pull_request': pull(PRODUCTION, author_id=int(APPROVER), head_ref='fix/dns')}
        code, output = self.run_main(json.dumps(event), json.dumps([]),
                                     args=['--operator-prs', 'pass'])
        self.assertEqual(code, 0, output)

    def test_operators_own_pull_request_in_a_combined_object_passes_with_operator_prs_pass(self):
        combined = {'body': PRODUCTION, 'head_sha': HEAD, 'reviews': [],
                    'author_id': int(APPROVER), 'head_ref': 'fix/dns',
                    'number': 7, 'base_ref': BASE_REF, 'changed_files': 1}
        self.assertEqual(self.run_main(json.dumps(combined),
                                       args=['--operator-prs', 'pass'])[0], 0)

    def test_operators_own_pull_request_with_operator_prs_gate_fails(self):
        own = pull(PRODUCTION, author_id=int(APPROVER), head_ref='fix/dns')
        code, output = self.run_main(json.dumps(own), json.dumps([]),
                                     args=['--operator-prs', 'gate'])
        self.assertEqual(code, 1, output)

    def test_agent_branch_from_an_event_is_gated(self):
        event = {'pull_request': pull(PRODUCTION, author_id=int(APPROVER),
                                      head_ref='agent/fix-dns')}
        self.assertEqual(self.run_main(json.dumps(event), json.dumps([]),
                                       args=['--operator-prs', 'pass'])[0], 1)

    def test_event_head_sha_differing_from_the_read_head_fails(self):
        code, output = self.run_main(json.dumps(pull(PRODUCTION, head=HEAD)),
                                     json.dumps([review('APPROVED', commit=HEAD)]),
                                     args=['--head-sha', OLDER])
        self.assertEqual(code, 1, output)

    def test_file_count_differing_from_changed_files_fails_closed(self):
        code, output = self.run_main(json.dumps(pull(NOT_PRODUCTION, changed_files=3001)),
                                     json.dumps([]))
        self.assertEqual(code, 2)
        self.assertIn('3000', output)

    def test_files_without_a_changed_files_count_fail_closed(self):
        code, _ = self.run_main(json.dumps(pull(NOT_PRODUCTION, changed_files=None)),
                                json.dumps([]))
        self.assertEqual(code, 2)

    def test_null_body_is_not_production(self):
        self.assertEqual(self.run_main(json.dumps(pull(None)), approver=None)[0], 0)

    def test_unreadable_json_fails_closed(self):
        code, output = self.run_main('{not json', json.dumps([]))
        self.assertEqual(code, 2)
        self.assertIn('fail closed', output)

    def test_empty_input_fails_closed(self):
        self.assertEqual(self.run_main('', json.dumps([]))[0], 2)

    def test_missing_body_fails_closed(self):
        self.assertEqual(self.run_main(json.dumps({'head': {'sha': HEAD}}), json.dumps([]))[0], 2)

    def test_missing_head_commit_fails_closed(self):
        self.assertEqual(self.run_main(json.dumps({'body': PRODUCTION}), json.dumps([]))[0], 2)

    def test_bad_head_sha_argument_fails_closed(self):
        with redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
            self.assertEqual(gate.main(['--head-sha', 'nope', '--pull', '/nonexistent']), 2)

    def test_reviews_that_are_not_a_list_fail_closed(self):
        self.assertEqual(self.run_main(json.dumps(pull(PRODUCTION)), '{"state": "APPROVED"}')[0], 2)

    def test_unreadable_reviews_fail_closed(self):
        self.assertEqual(self.run_main(json.dumps(pull(PRODUCTION)), '[{')[0], 2)

    def test_unreadable_files_fail_closed(self):
        code, _ = self.run_main(json.dumps(pull(NOT_PRODUCTION)), json.dumps([]),
                                api=FakeApi(files_text='[{"x": 1}]'))
        self.assertEqual(code, 2)

    def test_production_without_reviews_reads_every_page_through_the_api(self):
        pages = (json.dumps([review('APPROVED')]) + '\n'
                 + json.dumps([review('CHANGES_REQUESTED')]))
        api = FakeApi(reviews_text=pages)
        code, output = self.run_main(json.dumps(pull(PRODUCTION)), api=api)
        self.assertEqual(code, 1, output)  # the request for changes is on the second page
        self.assertIn('requested changes', output)
        self.assertIn((f'repos/{REPO}/pulls/7/reviews?per_page=100', True), api.calls)

    def test_reviews_read_through_the_api_can_pass(self):
        api = FakeApi(reviews_text=json.dumps([review('APPROVED')]))
        self.assertEqual(self.run_main(json.dumps(pull(PRODUCTION)), api=api)[0], 0)

    def test_a_failed_reviews_read_fails_closed(self):
        code, output = self.run_main(json.dumps(pull(PRODUCTION)),
                                     api=FakeApi(reviews_text=None))
        self.assertEqual(code, 2, output)

    def test_reviews_are_not_read_when_not_needed(self):
        api = FakeApi(reviews_text=None)
        self.assertEqual(self.run_main(json.dumps(pull(NOT_PRODUCTION)), api=api)[0], 0)
        self.assertFalse([path for path, _ in api.calls if '/reviews' in path])

    def test_reviews_given_are_not_read_again(self):
        api = FakeApi(reviews_text=None)
        code, _ = self.run_main(json.dumps(pull(PRODUCTION)), json.dumps([review('APPROVED')]),
                                api=api)
        self.assertEqual(code, 0)
        self.assertFalse([path for path, _ in api.calls if '/reviews' in path])

    def test_missing_pull_file_fails_closed(self):
        out, err = io.StringIO(), io.StringIO()
        with redirect_stdout(out), redirect_stderr(err):
            code = gate.main(['--pull', '/nonexistent/pull.json', '--approver', APPROVER])
        self.assertEqual(code, 2)


class BasePathsListTest(unittest.TestCase):
    """Merge-gate decision 6, option A: the list from the base branch through the API, the
    changed files with pagination, and the body able only to add."""

    run_main = MainTest.run_main

    def files(self, *names):
        return FakeApi(files_text=json.dumps([{'filename': name} for name in names]))

    def test_a_matching_path_is_production(self):
        code, output = self.run_main(json.dumps(pull(NOT_PRODUCTION)), json.dumps([]),
                                     api=self.files('tools/claude_guard_hook.py'))
        self.assertEqual(code, 1, output)
        self.assertIn('tools/claude_guard_hook.py matches the production path tools/', output)

    def test_a_matching_path_approved_at_the_head_passes(self):
        code, output = self.run_main(json.dumps(pull(NOT_PRODUCTION)),
                                     json.dumps([review('APPROVED')]),
                                     api=self.files('renovate/default.json'))
        self.assertEqual(code, 0, output)

    def test_no_matching_path_with_a_not_production_body_passes(self):
        code, output = self.run_main(json.dumps(pull(NOT_PRODUCTION)), json.dumps([]),
                                     api=self.files('docs/overview.md'))
        self.assertEqual(code, 0, output)
        self.assertIn('not a production change', output)

    def test_the_body_adds_production_when_no_path_matches(self):
        code, output = self.run_main(json.dumps(pull(PRODUCTION)), json.dumps([]),
                                     api=self.files('docs/overview.md'))
        self.assertEqual(code, 1, output)
        self.assertIn('the Change section is filled', output)

    def test_the_body_cannot_remove_production(self):
        for body in (NOT_PRODUCTION, '## Summary\n\nTidy.\n', ''):
            with self.subTest(body=body):
                code, _ = self.run_main(json.dumps(pull(body)), json.dumps([]),
                                        api=self.files('.github/workflows/ci.yml'))
                self.assertEqual(code, 1)

    def test_the_list_itself_is_on_the_list(self):
        code, _ = self.run_main(json.dumps(pull(NOT_PRODUCTION)), json.dumps([]),
                                api=self.files(gate.PATHS_FILE))
        self.assertEqual(code, 1)

    def test_a_missing_list_fails_closed(self):
        code, output = self.run_main(json.dumps(pull(NOT_PRODUCTION)), json.dumps([]),
                                     api=FakeApi(lists={}))
        self.assertEqual(code, 2)
        self.assertIn('fail closed', output)

    def test_an_unreadable_list_fails_closed(self):
        for reply in ('{not json', json.dumps({'type': 'dir'}),
                      json.dumps({'type': 'file', 'encoding': 'none', 'content': ''}),
                      contents_reply('# only a comment\n\n'),
                      json.dumps({'type': 'file', 'encoding': 'base64', 'content': '//4A'})):
            with self.subTest(reply=reply):
                code, _ = self.run_main(json.dumps(pull(NOT_PRODUCTION)), json.dumps([]),
                                        api=FakeApi(lists={BASE_REF: reply}))
                self.assertEqual(code, 2)

    def test_the_list_is_read_from_the_base_not_the_head(self):
        # The head branch carries a list that would let the change through; the base's is used.
        api = FakeApi(lists={BASE_REF: contents_reply(BASE_LIST),
                             'agent/weaken': contents_reply('nothing-here/\n'),
                             HEAD: contents_reply('nothing-here/\n')},
                      files_text=json.dumps([{'filename': gate.PATHS_FILE},
                                             {'filename': 'tools/check_merge_gate.py'}]))
        code, _ = self.run_main(json.dumps(pull(NOT_PRODUCTION, changed_files=2,
                                                head_ref='agent/weaken')),
                                json.dumps([]), api=api)
        self.assertEqual(code, 1)
        list_reads = [path for path, _ in api.calls if gate.PATHS_FILE in path]
        self.assertEqual(list_reads,
                         [f'repos/{REPO}/contents/{gate.PATHS_FILE}?ref={BASE_REF}'])

    def test_the_base_ref_is_quoted_in_the_path(self):
        api = FakeApi(lists={'release%2F1.0': contents_reply(BASE_LIST)})
        code, output = self.run_main(json.dumps(pull(NOT_PRODUCTION, base_ref='release/1.0')),
                                     json.dumps([]), api=api)
        self.assertEqual(code, 0, output)

    def test_no_base_branch_fails_closed(self):
        code, _ = self.run_main(json.dumps(pull(NOT_PRODUCTION, base_ref=None)), json.dumps([]))
        self.assertEqual(code, 2)

    def test_no_number_fails_closed(self):
        value = pull(NOT_PRODUCTION)
        del value['number']
        self.assertEqual(self.run_main(json.dumps(value), json.dumps([]))[0], 2)

    def test_no_repository_fails_closed(self):
        code, output = self.run_main(json.dumps(pull(NOT_PRODUCTION)), json.dumps([]), repo=None)
        self.assertEqual(code, 2)
        self.assertIn('no repository', output)

    def test_repository_from_the_environment(self):
        code, output = self.run_main(json.dumps(pull(NOT_PRODUCTION)), json.dumps([]), repo=None,
                                     env={'GITHUB_REPOSITORY': REPO})
        self.assertEqual(code, 0, output)

    def test_the_changed_files_are_read_with_pagination(self):
        pages = (json.dumps([{'filename': 'docs/a.md'}]) + '\n'
                 + json.dumps([{'filename': 'tools/x.py'}]))
        api = FakeApi(files_text=pages)
        code, _ = self.run_main(json.dumps(pull(NOT_PRODUCTION, changed_files=2)),
                                json.dumps([]), api=api)
        self.assertEqual(code, 1)  # the match is on the second page
        self.assertIn((f'repos/{REPO}/pulls/7/files?per_page=100', True), api.calls)

    def test_a_failed_files_read_fails_closed(self):
        api = FakeApi()

        def failing(path, paginate=False):
            if '/files' in path:
                raise gate.Unreadable('the API read failed (HTTP 502)')
            return api(path, paginate)
        self.assertEqual(self.run_main(json.dumps(pull(NOT_PRODUCTION)), json.dumps([]),
                                       api=failing)[0], 2)


class GhApiTest(unittest.TestCase):
    """gh_api runs `gh api` without a shell and fails closed; nothing is run for real."""

    def test_paginated_read_passes_the_flag(self):
        done = subprocess.CompletedProcess([], 0, stdout='[]', stderr='')
        with mock.patch.object(gate.subprocess, 'run', return_value=done) as run:
            self.assertEqual(gate.gh_api('repos/o/r/pulls/1/files', paginate=True), '[]')
        command = run.call_args.args[0]
        self.assertEqual(command[:2], ['gh', 'api'])
        self.assertIn('--paginate', command)
        self.assertEqual(command[-1], 'repos/o/r/pulls/1/files')

    def test_a_failed_read_is_unreadable(self):
        failed = subprocess.CompletedProcess([], 1, stdout='', stderr='HTTP 404: Not Found\n')
        with mock.patch.object(gate.subprocess, 'run', return_value=failed):
            with self.assertRaises(gate.Unreadable) as raised:
                gate.gh_api('repos/o/r/contents/x')
        self.assertIn('404', str(raised.exception))

    def test_gh_missing_is_unreadable(self):
        with mock.patch.object(gate.subprocess, 'run', side_effect=FileNotFoundError('gh')):
            with self.assertRaises(gate.Unreadable):
                gate.gh_api('repos/o/r/contents/x')


if __name__ == '__main__':
    unittest.main()
