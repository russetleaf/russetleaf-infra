#!/usr/bin/env python3
# This program is licensed under the terms of the GNU General Public License v3.0.
"""Write the per-demo cost report for aws.russetleaf.dev (Phase 3 step 4.2).

Reads Cost Explorer for the last few days and, once a demo has ended, writes
"Last demo: $X for Y hours ($Z/hour)" with the comparison against the estimate,
for the daily `demo-cost-report` workflow to post to #rl-costs. Two queries, both
with daily granularity (Cost Explorer's data lags about 24 hours, and hourly
granularity is an extra-cost opt-in):

  - the cost, `UnblendedCost` grouped by the `Site` and `Stack` cost allocation
    tags (Cost Explorer returns each group's keys as `Site$aws` and `Stack$demo`);
    the demo is `Site=aws` with `Stack=demo`, the always-on edge `Stack=edge`
  - the hours, `UsageQuantity` for resources tagged `Stack=demo`, grouped by usage
    type: the EKS cluster's usage type (`<Region code>-AmazonEKS-Hours:perCluster`)
    counts the hours the demo's cluster existed, so the hours come from the bill
    itself and need no record kept by the demo workflows

A day with cluster hours is a demo day. A demo is reported once, after two whole
days without cluster hours: when the last demo day is three days before today
(UTC), and the two days after it are both in Cost Explorer's answer with no
cluster hours. Yesterday's figures can still be estimated or missing, so one day
without hours is not taken as proof that the demo has ended. Demos on
consecutive days are reported together, since daily figures cannot separate them.
`--force` reports the latest demo whatever its date (a run started by hand).

Costs tagged `Stack=demo` on days without cluster hours (a final RDS snapshot's
storage, or a leftover) are reported as a separate line, so the report also
points at leftovers.

Output: the message on standard output, or nothing when there is no demo to
report (a note goes to standard error); `--json` prints {"text": ...} instead,
the body of a Slack message. Exit codes: 0 success, 2 the AWS CLI failed or an
argument was invalid.

The Cost Explorer calls use the caller's credentials (in CI, the role the workflow
signs in with; it needs `ce:GetCostAndUsage` only).

Usage: tools/demo_cost_report.py [--today YYYY-MM-DD] [--days N] [--estimate RATE]
                                 [--force] [--json]
"""
import argparse
import datetime
import json
import subprocess
import sys
from decimal import ROUND_HALF_UP, Decimal

SITE = "aws"
DEMO_STACK = "demo"
EDGE_STACK = "edge"
# The EKS cluster-hour usage type ends with this; the Region code before it
# (`USE1-`) depends on the Region. Checked against the first demo's bill.
EKS_HOURS_SUFFIX = "AmazonEKS-Hours:perCluster"
# The design's estimate for the running demo stack (Phase 3 design, step 4.2)
DEFAULT_ESTIMATE = Decimal("0.70")
METRIC_COST = "UnblendedCost"
METRIC_USAGE = "UsageQuantity"
ERR_AWS = 2


class AwsError(Exception):
    """The AWS CLI failed."""


def aws(args):
    """Run the AWS CLI (Cost Explorer is served from us-east-1) and return its JSON."""
    cmd = ["aws", *args, "--region", "us-east-1", "--output", "json"]
    try:
        proc = subprocess.run(cmd, capture_output=True, text=True, check=False)
    except FileNotFoundError as exc:
        raise AwsError("the AWS CLI (aws) is not installed") from exc
    if proc.returncode != 0:
        raise AwsError(f"aws {' '.join(args[:2])} failed: {proc.stderr.strip()}")
    return json.loads(proc.stdout or "{}")


def get_cost_and_usage(args):
    """Call get-cost-and-usage, following NextPageToken, and return all ResultsByTime."""
    results, token = [], None
    while True:
        page = aws(args + (["--next-page-token", token] if token else []))
        results.extend(page.get("ResultsByTime", []))
        token = page.get("NextPageToken")
        if not token:
            return results


def cost_query(start, end):
    return ["ce", "get-cost-and-usage", "--time-period", f"Start={start},End={end}",
            "--granularity", "DAILY", "--metrics", METRIC_COST,
            "--group-by", "Type=TAG,Key=Site", "Type=TAG,Key=Stack"]


def usage_query(start, end):
    flt = json.dumps({"Tags": {"Key": "Stack", "Values": [DEMO_STACK]}})
    return ["ce", "get-cost-and-usage", "--time-period", f"Start={start},End={end}",
            "--granularity", "DAILY", "--metrics", METRIC_USAGE, "--filter", flt,
            "--group-by", "Type=DIMENSION,Key=USAGE_TYPE"]


def costs_by_day(results):
    """Return {day: {"demo": Decimal, "edge": Decimal}} and whether any day is estimated."""
    days, estimated = {}, False
    for result in results:
        day = result["TimePeriod"]["Start"]
        totals = days.setdefault(day, {DEMO_STACK: Decimal(0), EDGE_STACK: Decimal(0)})
        estimated = estimated or bool(result.get("Estimated"))
        for group in result.get("Groups", []):
            keys = group.get("Keys", [])
            if f"Site${SITE}" not in keys:
                continue
            amount = Decimal(group["Metrics"][METRIC_COST]["Amount"])
            for stack in (DEMO_STACK, EDGE_STACK):
                if f"Stack${stack}" in keys:
                    totals[stack] += amount
    return days, estimated


def hours_by_day(results):
    """Return {day: Decimal hours of EKS cluster time tagged Stack=demo}."""
    hours = {}
    for result in results:
        day = result["TimePeriod"]["Start"]
        hours.setdefault(day, Decimal(0))
        for group in result.get("Groups", []):
            if any(k.endswith(EKS_HOURS_SUFFIX) for k in group.get("Keys", [])):
                hours[day] += Decimal(group["Metrics"][METRIC_USAGE]["Amount"])
    return hours


def last_demo(hours, today, force):
    """Return the sorted days of the demo to report, or [] when there is none yet.

    Without `--force`, the last demo day must be three days before today and the
    two days after it must both be in Cost Explorer's answer with no cluster hours:
    yesterday's figures can still be estimated or missing, so one day without hours
    is not proof that the demo has ended.
    """
    demo_days = sorted(d for d, h in hours.items() if h > 0)
    if not demo_days:
        return []
    last = demo_days[-1]
    if not force:
        after = [(today - datetime.timedelta(days=n)).isoformat() for n in (2, 1)]
        three_days_ago = (today - datetime.timedelta(days=3)).isoformat()
        if last != three_days_ago or any(day not in hours or hours[day] > 0 for day in after):
            return []
    block = [last]
    day = datetime.date.fromisoformat(last)
    while True:
        day -= datetime.timedelta(days=1)
        if hours.get(day.isoformat(), Decimal(0)) > 0:
            block.insert(0, day.isoformat())
        else:
            return block


def money(value):
    return f"${value.quantize(Decimal('0.01'), rounding=ROUND_HALF_UP)}"


def report(costs, estimated, hours, block, estimate):
    """Build the message for the demo on the days in `block`."""
    cost = sum((costs.get(d, {}).get(DEMO_STACK, Decimal(0)) for d in block), Decimal(0))
    demo_hours = sum((hours[d] for d in block), Decimal(0))
    edge = sum((costs.get(d, {}).get(EDGE_STACK, Decimal(0)) for d in block), Decimal(0))
    rate = cost / demo_hours
    diff = ((rate - estimate) / estimate * 100).quantize(Decimal("1"), rounding=ROUND_HALF_UP)
    when = block[0] if len(block) == 1 else f"{block[0]} to {block[-1]}"
    hours_text = demo_hours.quantize(Decimal("0.1"), rounding=ROUND_HALF_UP)
    text = (f"Last demo: {money(cost)} for {hours_text} hours ({money(rate)}/hour), "
            f"{when} UTC; estimate {money(estimate)}/hour ({diff:+}%). "
            f"Always-on edge on the same days: {money(edge)}.")
    between = sum((c[DEMO_STACK] for d, c in costs.items()
                   if d not in block and hours.get(d, Decimal(0)) == 0), Decimal(0))
    if between >= Decimal("0.01"):
        text += (f" Tagged Stack=demo on days without the cluster: {money(between)} "
                 "(a final snapshot's storage, or a leftover: run tools/demo_stack.py leftovers).")
    if estimated:
        text += " Cost Explorer marks some of these figures as estimated."
    return text


def parse_args(argv):
    parser = argparse.ArgumentParser(description="Write the per-demo cost report.")
    parser.add_argument("--today", type=datetime.date.fromisoformat,
                        default=datetime.datetime.now(datetime.timezone.utc).date(),
                        help="the date of the run, UTC (default: today)")
    parser.add_argument("--days", type=int, default=7,
                        help="how many days back to read (default: 7)")
    parser.add_argument("--estimate", type=Decimal, default=DEFAULT_ESTIMATE,
                        help="the estimated cost per demo hour (default: 0.70)")
    parser.add_argument("--force", action="store_true",
                        help="report the latest demo whatever its date")
    parser.add_argument("--json", action="store_true",
                        help='print {"text": ...}, a Slack message body')
    args = parser.parse_args(argv)
    if args.days < 4:
        parser.error("--days must be at least 4")
    if args.estimate <= 0:
        parser.error("--estimate must be above 0")
    return args


def main(argv=None):
    args = parse_args(argv)
    start = (args.today - datetime.timedelta(days=args.days)).isoformat()
    end = args.today.isoformat()
    try:
        costs, estimated = costs_by_day(get_cost_and_usage(cost_query(start, end)))
        hours = hours_by_day(get_cost_and_usage(usage_query(start, end)))
    except AwsError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return ERR_AWS
    block = last_demo(hours, args.today, args.force)
    if not block:
        print(f"No demo to report from {start} to {end} (a demo is reported after two "
              "whole days without cluster hours)", file=sys.stderr)
        return 0
    text = report(costs, estimated, hours, block, args.estimate)
    print(json.dumps({"text": text}) if args.json else text)
    return 0


if __name__ == "__main__":
    sys.exit(main())
