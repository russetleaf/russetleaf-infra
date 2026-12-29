# This program is licensed under the terms of the GNU General Public License v3.0.
"""Tests for tools/demo_cost_report.py, on Cost Explorer fixtures and a mocked AWS CLI."""
import copy
import datetime
import io
import json
import sys
import unittest
from decimal import Decimal
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import demo_cost_report as dc  # noqa: E402

FIXTURES = Path(__file__).resolve().parent / "fixtures"
COST = json.loads((FIXTURES / "ce-cost.json").read_text())
USAGE = json.loads((FIXTURES / "ce-usage.json").read_text())

EXPECTED = ("Last demo: $3.95 for 5.5 hours ($0.72/hour), 2026-12-26 to 2026-12-27 UTC; "
            "estimate $0.70/hour (+3%). Always-on edge on the same days: $0.24. "
            "Tagged Stack=demo on days without the cluster: $0.05 (a final snapshot's storage, "
            "or a leftover: run tools/demo_stack.py leftovers). "
            "Cost Explorer marks some of these figures as estimated.")


def fake_aws(cost=COST, usage=USAGE, calls=None):
    """Return the cost or usage fixture by the query's metric."""
    def run(args):
        if calls is not None:
            calls.append(args)
        metric = args[args.index("--metrics") + 1]
        return copy.deepcopy(cost if metric == dc.METRIC_COST else usage)
    return run


def run_main(argv, aws=None):
    out, err = io.StringIO(), io.StringIO()
    with mock.patch.object(dc, "aws", aws or fake_aws()), \
            mock.patch("sys.stdout", out), mock.patch("sys.stderr", err):
        code = dc.main(argv)
    return code, out.getvalue(), err.getvalue()


class Parsing(unittest.TestCase):
    def test_costs_by_day_keeps_site_aws_only(self):
        costs, estimated = dc.costs_by_day(COST["ResultsByTime"])
        self.assertEqual(costs["2026-12-26"], {"demo": Decimal("1.4"), "edge": Decimal("0.12")})
        self.assertEqual(costs["2026-12-22"], {"demo": Decimal(0), "edge": Decimal("0.12")})
        self.assertTrue(estimated)

    def test_hours_count_the_eks_cluster_usage_type_only(self):
        hours = dc.hours_by_day(USAGE["ResultsByTime"])
        self.assertEqual(hours["2026-12-26"], Decimal("2"))
        self.assertEqual(hours["2026-12-27"], Decimal("3.5"))
        self.assertEqual(hours["2026-12-24"], Decimal(0))

    def test_pages_are_followed(self):
        pages = [{"ResultsByTime": [1], "NextPageToken": "t"}, {"ResultsByTime": [2]}]
        calls = []

        def aws(args):
            calls.append(args)
            return pages[len(calls) - 1]
        with mock.patch.object(dc, "aws", aws):
            self.assertEqual(dc.get_cost_and_usage(["ce"]), [1, 2])
        self.assertEqual(calls[1][-2:], ["--next-page-token", "t"])


class LastDemo(unittest.TestCase):
    hours = dc.hours_by_day(USAGE["ResultsByTime"])

    def test_reported_after_two_whole_days_without_hours(self):
        block = dc.last_demo(self.hours, datetime.date(2026, 12, 30), force=False)
        self.assertEqual(block, ["2026-12-26", "2026-12-27"])

    def test_not_reported_again_the_next_day(self):
        self.assertEqual(dc.last_demo(self.hours, datetime.date(2026, 12, 31), False), [])
        self.assertEqual(dc.last_demo(self.hours, datetime.date(2026, 12, 31), True),
                         ["2026-12-26", "2026-12-27"])

    def test_not_reported_after_one_day_without_hours(self):
        # Yesterday's figures may still be estimated or incomplete
        self.assertEqual(dc.last_demo(self.hours, datetime.date(2026, 12, 29), False), [])

    def test_not_reported_while_a_day_after_it_is_missing(self):
        hours = dict(self.hours)
        del hours["2026-12-29"]
        self.assertEqual(dc.last_demo(hours, datetime.date(2026, 12, 30), False), [])
        hours = dict(self.hours)
        del hours["2026-12-28"]
        self.assertEqual(dc.last_demo(hours, datetime.date(2026, 12, 30), False), [])

    def test_not_reported_while_the_demo_may_still_run(self):
        self.assertEqual(dc.last_demo(self.hours, datetime.date(2026, 12, 28), False), [])

    def test_no_demo(self):
        self.assertEqual(dc.last_demo({}, datetime.date(2026, 12, 29), True), [])


class Main(unittest.TestCase):
    def test_report(self):
        calls = []
        code, out, _ = run_main(["--today", "2026-12-30"], fake_aws(calls=calls))
        self.assertEqual(code, 0)
        self.assertEqual(out.strip(), EXPECTED)
        self.assertIn("Start=2026-12-23,End=2026-12-30", calls[0])
        self.assertIn("Type=TAG,Key=Site", calls[0])
        self.assertIn("Type=TAG,Key=Stack", calls[0])
        flt = json.loads(calls[1][calls[1].index("--filter") + 1])
        self.assertEqual(flt, {"Tags": {"Key": "Stack", "Values": ["demo"]}})

    def test_json_output(self):
        code, out, _ = run_main(["--today", "2026-12-30", "--json"])
        self.assertEqual(code, 0)
        self.assertEqual(json.loads(out), {"text": EXPECTED})

    def test_estimate_changes_the_comparison(self):
        code, out, _ = run_main(["--today", "2026-12-30", "--estimate", "0.80"])
        self.assertEqual(code, 0)
        self.assertIn("estimate $0.80/hour (-10%)", out)

    def test_nothing_to_report_prints_nothing(self):
        code, out, err = run_main(["--today", "2026-12-31"])
        self.assertEqual((code, out), (0, ""))
        self.assertIn("No demo to report", err)

    def test_no_estimated_note_or_leftover_line_when_clean(self):
        cost = copy.deepcopy(COST)
        for result in cost["ResultsByTime"]:
            result["Estimated"] = False
            if result["TimePeriod"]["Start"] == "2026-12-24":
                result["Groups"] = result["Groups"][1:]
        code, out, _ = run_main(["--today", "2026-12-30"], fake_aws(cost=cost))
        self.assertEqual(code, 0)
        self.assertNotIn("estimated", out)
        self.assertNotIn("without the cluster", out)

    def test_aws_failure_exits_2(self):
        def failing(args):
            raise dc.AwsError("aws ce get-cost-and-usage failed: AccessDenied")
        code, out, err = run_main(["--today", "2026-12-29"], failing)
        self.assertEqual((code, out), (2, ""))
        self.assertIn("AccessDenied", err)

    def test_invalid_arguments(self):
        with mock.patch("sys.stderr", io.StringIO()):
            for argv in (["--days", "3"], ["--estimate", "0"], ["--today", "tomorrow"]):
                with self.assertRaises(SystemExit) as raised:
                    dc.parse_args(argv)
                self.assertEqual(raised.exception.code, 2)


class AwsCli(unittest.TestCase):
    def test_cli_failure_raises(self):
        proc = mock.Mock(returncode=255, stdout="", stderr="An error occurred (AccessDenied)")
        with mock.patch("subprocess.run", return_value=proc) as run:
            with self.assertRaises(dc.AwsError):
                dc.aws(["ce", "get-cost-and-usage"])
        self.assertEqual(run.call_args.args[0][-4:], ["--region", "us-east-1", "--output", "json"])

    def test_missing_cli_raises(self):
        with mock.patch("subprocess.run", side_effect=FileNotFoundError):
            with self.assertRaises(dc.AwsError):
                dc.aws(["ce", "get-cost-and-usage"])


if __name__ == "__main__":
    unittest.main()
