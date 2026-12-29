# This program is licensed under the terms of the GNU General Public License v3.0.
"""Tests for tools/prowler_summary.py, with sample JSON-OCSF findings."""
import datetime
import io
import json
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import prowler_summary as ps  # noqa: E402

# Made-up account IDs, never a real one
ID_SHARED = "111122223333"
ID_OTHER = "444455556666"
TODAY = datetime.date(2027, 1, 4)

CIS5 = {"CIS-5.0": ["1.1"]}
CIS7 = {"CIS-7.0": ["2.1"]}
FSBP = {"AWS-Foundational-Security-Best-Practices": ["S3.1"]}


def finding(check, account="shared", status="FAIL", severity="High", resource="r1", compliance=None):
    return {
        "metadata": {"event_code": check},
        "status_code": status,
        "severity": severity,
        "cloud": {"account": {"uid": account}, "region": "us-east-1"},
        "resources": [{"uid": resource}],
        "unmapped": {"compliance": compliance if compliance is not None else {}},
    }


class Redact(unittest.TestCase):
    def test_account_id_becomes_code(self):
        text = f'{{"uid": "{ID_SHARED}", "arn": "arn:aws:iam::{ID_SHARED}:role/x"}}'
        out = ps.redact_text(text, {ID_SHARED: "shared"})
        self.assertNotIn(ID_SHARED, out)
        self.assertEqual(out, '{"uid": "shared", "arn": "arn:aws:iam::shared:role/x"}')

    def test_leftover_twelve_digits_found(self):
        self.assertEqual(ps.leftover_lines(f"a\nprincipal {ID_OTHER}\n"), [2])

    def test_longer_and_shorter_numbers_are_not_ids(self):
        self.assertEqual(ps.leftover_lines("time 1767225600 ms 1767225600000 x1234567890123"), [])

    def test_tree_redacts_files_and_names(self):
        with tempfile.TemporaryDirectory() as tmp:
            src, dst = Path(tmp, "out"), Path(tmp, "redacted")
            (src / "compliance").mkdir(parents=True)
            (src / "prowler-shared.ocsf.json").write_text(json.dumps([{"uid": ID_SHARED}]))
            (src / "compliance" / f"prowler-{ID_SHARED}.csv").write_text(f"{ID_SHARED};x\n")
            problems = ps.redact_tree(src, dst, {ID_SHARED: "shared"})
            self.assertEqual(problems, [])
            self.assertEqual(json.loads((dst / "prowler-shared.ocsf.json").read_text()), [{"uid": "shared"}])
            self.assertEqual((dst / "compliance" / "prowler-shared.csv").read_text(), "shared;x\n")

    def test_tree_with_leftover_id_fails_and_keeps_nothing(self):
        with tempfile.TemporaryDirectory() as tmp:
            src, dst = Path(tmp, "out"), Path(tmp, "redacted")
            src.mkdir()
            (src / "prowler-shared.html").write_text(f"<td>{ID_SHARED}</td>\n<td>{ID_OTHER}</td>\n")
            problems = ps.redact_tree(src, dst, {ID_SHARED: "shared"})
            self.assertEqual(problems, ["prowler-shared.html: line 2 holds a 12-digit number"])
            self.assertFalse(dst.exists())
            self.assertNotIn(ID_OTHER, " ".join(problems))

    def test_main_redact_exit_codes_and_no_id_printed(self):
        with tempfile.TemporaryDirectory() as tmp:
            src = Path(tmp, "out")
            src.mkdir()
            (src / "prowler-shared.ocsf.json").write_text(f'["{ID_OTHER}"]')
            err = io.StringIO()
            with redirect_stderr(err):
                code = ps.main(["redact", "--account", f"shared={ID_SHARED}",
                                "--input", str(src), "--output", str(Path(tmp, "r"))])
            self.assertEqual(code, 1)
            self.assertNotIn(ID_OTHER, err.getvalue())
            self.assertNotIn(ID_SHARED, err.getvalue())
            (src / "prowler-shared.ocsf.json").write_text(f'["{ID_SHARED}"]')
            self.assertEqual(ps.main(["redact", "--account", f"shared={ID_SHARED}",
                                      "--input", str(src), "--output", str(Path(tmp, "r"))]), 0)

    def test_bad_account_argument_is_refused(self):
        with self.assertRaises(SystemExit):
            with redirect_stderr(io.StringIO()):
                ps.main(["redact", "--account", "shared=123", "--input", "x", "--output", "y"])


class Accepted(unittest.TestCase):
    def test_entry_without_reason_or_review_is_refused(self):
        with self.assertRaises(ValueError):
            ps.check_accepted([{"check": "c", "account": "shared", "resource": "r1", "review": "2027-06-01"}])
        with self.assertRaises(ValueError):
            ps.check_accepted([{"check": "c", "account": "shared", "resource": "r1", "reason": "why"}])

    def test_valid_entry_passes(self):
        entries = ps.check_accepted([{"check": "c", "account": "shared", "resource": "r1",
                                      "reason": "why", "review": "2027-06-01"}])
        self.assertEqual(entries[0]["review"], datetime.date(2027, 6, 1))


class Summary(unittest.TestCase):
    def setUp(self):
        self.findings = [
            finding("s3_a", severity="Critical", compliance={**CIS5, **FSBP}),
            finding("s3_b", severity="High", compliance=FSBP),
            finding("iam_c", severity="High", resource="r2", compliance=CIS7),
            finding("iam_d", severity="Low", status="PASS", compliance=CIS5),
            finding("ec2_e", account="onprem", severity="Medium", compliance=CIS5),
        ]

    def test_counts_exclude_passes_and_accepted(self):
        accepted = ps.check_accepted([{"check": "s3_b", "account": "shared", "resource": "r1",
                                       "reason": "public by design", "review": "2027-06-01"}])
        md, counts = ps.summarize(self.findings, accepted, ["shared", "onprem"], TODAY)
        self.assertEqual(counts, {"passed": 1, "failed": 3, "accepted": 1, "critical": 1, "high": 1})
        self.assertIn("| shared | CIS 5.0 | 1 | 0 | 0 | 0 | 0 | 0 |", md)
        self.assertIn("| shared | AWS FSBP | 1 | 0 | 0 | 0 | 0 | 1 |", md)
        self.assertIn("| shared | All checks | 1 | 1 | 0 | 0 | 0 | 1 |", md)
        self.assertIn("| onprem | CIS 5.0 | 0 | 0 | 1 | 0 | 0 | 0 |", md)
        self.assertIn("| s3_b | shared | r1 | public by design | 2027-06-01 |", md)

    def test_newer_cis_only_listed(self):
        md, _ = ps.summarize(self.findings, [], ["shared", "onprem"], TODAY)
        newer = md.split("## Newer CIS only")[1].split("##")[0]
        self.assertIn("| iam_c | shared | r2 | High | CIS-7.0 |", newer)
        self.assertNotIn("s3_a", newer)

    def test_overdue_acceptance_counts_as_failed(self):
        accepted = ps.check_accepted([{"check": "s3_b", "account": "shared", "resource": "r1",
                                       "reason": "why", "review": "2026-12-01"}])
        md, counts = ps.summarize(self.findings, accepted, ["shared", "onprem"], TODAY)
        self.assertEqual(counts["high"], 2)
        self.assertIn("review overdue", md)

    def test_missing_account_named(self):
        md, _ = ps.summarize(self.findings, [], ["shared", "onprem", "backup"], TODAY)
        self.assertIn("No findings from: backup", md)

    def test_unknown_framework_keys_warned(self):
        md, _ = ps.summarize([finding("x", compliance={"Other-1.0": ["1"]})], [], ["shared"], TODAY)
        self.assertIn("No finding maps to CIS 5.0", md)

    def test_snake_case_framework_keys_also_match(self):
        f = finding("x", severity="High", compliance={"cis_5.0_aws": ["1"]})
        md, _ = ps.summarize([f], [], ["shared"], TODAY)
        self.assertIn("| shared | CIS 5.0 | 0 | 1 | 0 | 0 | 0 | 0 |", md)

    def test_main_summary_writes_file_and_counts(self):
        with tempfile.TemporaryDirectory() as tmp:
            src = Path(tmp, "prowler-shared.ocsf.json")
            src.write_text(json.dumps(self.findings[:4]))
            out = Path(tmp, "summary.md")
            stdout = io.StringIO()
            with redirect_stdout(stdout):
                code = ps.main(["summary", "--expect", "shared", "--output", str(out), str(src)])
            self.assertEqual(code, 0)
            self.assertEqual(stdout.getvalue(), "passed=1\nfailed=3\naccepted=0\ncritical=1\nhigh=2\n")
            self.assertTrue(out.read_text().startswith("# Prowler summary"))

    def test_main_summary_fails_when_an_account_is_missing(self):
        with tempfile.TemporaryDirectory() as tmp:
            src = Path(tmp, "prowler-shared.ocsf.json")
            src.write_text(json.dumps(self.findings[:1]))
            with redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
                code = ps.main(["summary", "--expect", "shared,onprem",
                                "--output", str(Path(tmp, "s.md")), str(src)])
            self.assertEqual(code, 1)

    def test_main_summary_refuses_unredacted_input(self):
        with tempfile.TemporaryDirectory() as tmp:
            src = Path(tmp, "prowler-shared.ocsf.json")
            src.write_text(json.dumps([finding("x", account=ID_SHARED)]))
            with redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
                code = ps.main(["summary", "--expect", "shared",
                                "--output", str(Path(tmp, "s.md")), str(src)])
            self.assertEqual(code, 1)


if __name__ == "__main__":
    unittest.main()
