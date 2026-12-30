#!/usr/bin/env python3
# This program is licensed under the terms of the GNU General Public License v3.0.
"""Tests for check_merge_gate.py. Nothing is run or written outside a temporary folder."""
import io
import json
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


def pull(body, head=HEAD, changed_files=1, author_id=None, head_ref=None):
    value = {'number': 7, 'body': body, 'head': {'sha': head}}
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
    """The default gates the operator's pull requests (fail closed); option A of PENDING
    merge-gate decision 8 is behind --operator-prs pass."""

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
    """PENDING merge-gate decision 6."""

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

    def test_changed_files_count_from_an_event(self):
        self.assertEqual(gate.changed_files_count({'pull_request': pull('', changed_files=4)}), 4)
        self.assertIsNone(gate.changed_files_count(pull('', changed_files=None)))


class MainTest(unittest.TestCase):
    def run_main(self, pull_text, reviews_text=None, approver=APPROVER, env=None, extra=None,
                 args=()):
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
            for name, text in (extra or {}).items():
                path = Path(folder) / name
                path.write_text(text, encoding='utf-8')
                argv += [f'--{name}', str(path)]
            argv += list(args)
            out, err = io.StringIO(), io.StringIO()
            with mock.patch.dict('os.environ', env or {}, clear=True), \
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
        combined = {'body': PRODUCTION, 'head_sha': HEAD, 'reviews': [review('APPROVED')]}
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
                    'author_id': int(APPROVER), 'head_ref': 'fix/dns'}
        self.assertEqual(self.run_main(json.dumps(combined),
                                       args=['--operator-prs', 'pass'])[0], 0)

    def test_operators_own_pull_request_with_operator_prs_gate_fails(self):
        with tempfile.TemporaryDirectory() as folder:
            pull_path = Path(folder) / 'pull.json'
            pull_path.write_text(json.dumps(pull(PRODUCTION, author_id=int(APPROVER),
                                                 head_ref='fix/dns')), encoding='utf-8')
            reviews_path = Path(folder) / 'reviews.json'
            reviews_path.write_text(json.dumps([]), encoding='utf-8')
            with redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
                code = gate.main(['--pull', str(pull_path), '--reviews', str(reviews_path),
                                  '--approver', APPROVER, '--operator-prs', 'gate'])
        self.assertEqual(code, 1)

    def test_agent_branch_from_an_event_is_gated(self):
        event = {'pull_request': pull(PRODUCTION, author_id=int(APPROVER),
                                      head_ref='agent/fix-dns')}
        self.assertEqual(self.run_main(json.dumps(event), json.dumps([]),
                                       args=['--operator-prs', 'pass'])[0], 1)

    def test_event_head_sha_differing_from_the_read_head_fails(self):
        with tempfile.TemporaryDirectory() as folder:
            pull_path = Path(folder) / 'pull.json'
            pull_path.write_text(json.dumps(pull(PRODUCTION, head=HEAD)), encoding='utf-8')
            reviews_path = Path(folder) / 'reviews.json'
            reviews_path.write_text(json.dumps([review('APPROVED', commit=HEAD)]), encoding='utf-8')
            with redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
                code = gate.main(['--pull', str(pull_path), '--reviews', str(reviews_path),
                                  '--approver', APPROVER, '--head-sha', OLDER])
        self.assertEqual(code, 1)

    def test_production_paths_from_files(self):
        files = json.dumps([{'filename': '.github/workflows/ci.yml'}])
        code, output = self.run_main(json.dumps(pull(NOT_PRODUCTION)), json.dumps([]),
                                     extra={'production-paths': '.github/workflows/\n',
                                            'files': files})
        self.assertEqual(code, 1, output)

    def test_file_count_differing_from_changed_files_fails_closed(self):
        files = json.dumps([{'filename': 'docs/overview.md'}])
        code, output = self.run_main(json.dumps(pull(NOT_PRODUCTION, changed_files=3001)),
                                     json.dumps([]),
                                     extra={'production-paths': '.github/workflows/\n',
                                            'files': files})
        self.assertEqual(code, 2)
        self.assertIn('3000', output)

    def test_files_without_a_changed_files_count_fail_closed(self):
        files = json.dumps([{'filename': 'docs/overview.md'}])
        code, _ = self.run_main(json.dumps(pull(NOT_PRODUCTION, changed_files=None)),
                                json.dumps([]),
                                extra={'production-paths': '.github/workflows/\n',
                                       'files': files})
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
                                extra={'production-paths': 'renovate/\n', 'files': '[{"x": 1}]'})
        self.assertEqual(code, 2)

    def test_production_without_reviews_fails_closed(self):
        self.assertEqual(self.run_main(json.dumps(pull(PRODUCTION)))[0], 2)

    def test_missing_pull_file_fails_closed(self):
        out, err = io.StringIO(), io.StringIO()
        with redirect_stdout(out), redirect_stderr(err):
            code = gate.main(['--pull', '/nonexistent/pull.json', '--approver', APPROVER])
        self.assertEqual(code, 2)


if __name__ == '__main__':
    unittest.main()
