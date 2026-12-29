#!/usr/bin/env python3
# This program is licensed under the terms of the GNU General Public License v3.0.
"""Redact Prowler's output and summarize its findings (Phase 1 step 7.5 spec).

Two commands:

  redact   copies a folder of Prowler output (file contents and names), with each
           account ID given by `--account <code>=<id>` replaced by its account code,
           and fails (exit 1, the copy removed) if any 12-digit number is still in
           it, since the repository's run logs and artifacts are public. Problems
           name the file and line only, never the number.
  summary  reads the redacted JSON-OCSF findings of every account and writes one
           Markdown table: failed findings by severity per account, for every check,
           for CIS AWS Foundations 5.0 (the version Security Hub runs) and for AWS
           Foundational Security Best Practices; then the failures only newer CIS
           versions map; then the accepted findings with their reasons. It prints
           the counts, the only part the public run publishes until the spec's
           decision 4 is answered: `passed=<n>`, `failed=<n>` (not accepted),
           `accepted=<n>`, and the failed critical and high findings not accepted,
           `critical=<n>` and `high=<n>`, for the Slack message; and it fails
           (exit 1, after writing the summary) when an expected account has no
           findings or an input still holds an account ID.

The accepted findings (`--accepted <file>`, YAML or JSON) are a list of entries
with `check` (Prowler's check ID), `account` (the account code), `resource` (the
resource's UID as the finding gives it), `reason` and `review` (a date); an entry
without a reason or a review date is refused. An entry past its review date is
listed as overdue and its finding counts as failed again. Where the file lives is
the step's decision 1, still pending.

The framework keys inside a finding's `unmapped.compliance` are matched loosely
(`CIS-5.0` and `cis_5.0_aws` both match CIS 5.0), since no page documents them;
the summary warns when no finding maps to a framework, which the first run checks.
"""
import argparse
import datetime
import json
import re
import shutil
import sys
from pathlib import Path

SEVERITIES = ("critical", "high", "medium", "low", "informational")
ID_RE = re.compile(r"(?<![0-9])[0-9]{12}(?![0-9])")
CODE_RE = re.compile(r"^[a-z][a-z0-9-]*$")

# (label, normalized key prefix): the normalized key keeps letters, digits and dots
FRAMEWORKS = (("CIS 5.0", "cis5.0"), ("AWS FSBP", "awsfoundationalsecuritybestpractices"))
NEWER_CIS = ("cis6.", "cis7.", "cis8.")


def norm(key):
    return re.sub(r"[^a-z0-9.]", "", key.lower())


# --- Redaction ---

def redact_text(text, accounts):
    for account_id, code in accounts.items():
        text = text.replace(account_id, code)
    return text


def leftover_lines(text):
    return [n for n, line in enumerate(text.splitlines(), 1) if ID_RE.search(line)]


def redact_tree(src, dst, accounts):
    """Copy src to dst redacted; return the problems, with dst removed if any."""
    src, dst = Path(src), Path(dst)
    problems = []
    for path in sorted(p for p in src.rglob("*") if p.is_file()):
        rel = redact_text(str(path.relative_to(src)), accounts)
        if ID_RE.search(rel):
            problems.append(f"a file name under {src.name} holds a 12-digit number")
            continue
        try:
            text = redact_text(path.read_text(encoding="utf-8"), accounts)
        except UnicodeDecodeError:
            problems.append(f"{rel}: not UTF-8 text, so it cannot be checked")
            continue
        problems += [f"{rel}: line {n} holds a 12-digit number" for n in leftover_lines(text)]
        out = dst / rel
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_text(text, encoding="utf-8")
    if problems and dst.exists():
        shutil.rmtree(dst)
    return problems


# --- Accepted findings ---

def check_accepted(entries):
    checked = []
    for n, entry in enumerate(entries or [], 1):
        missing = [k for k in ("check", "account", "resource", "reason", "review") if not entry.get(k)]
        if missing:
            raise ValueError(f"accepted finding {n}: missing {', '.join(missing)}")
        review = entry["review"]
        if not isinstance(review, datetime.date):
            review = datetime.date.fromisoformat(str(review))
        checked.append({**entry, "review": review})
    return checked


def load_accepted(path):
    text = Path(path).read_text(encoding="utf-8")
    if Path(path).suffix in (".yaml", ".yml"):
        import yaml  # only needed for a YAML file
        return check_accepted(yaml.safe_load(text))
    return check_accepted(json.loads(text))


# --- Summary ---

def fields(f):
    return {
        "check": f.get("metadata", {}).get("event_code", "?"),
        "account": str(f.get("cloud", {}).get("account", {}).get("uid", "?")),
        "resource": ((f.get("resources") or [{}])[0]).get("uid", "?"),
        "severity": str(f.get("severity", "")).lower(),
        "status": f.get("status_code"),
        "failed": f.get("status_code") == "FAIL",
        "frameworks": [norm(k) for k in (f.get("unmapped", {}).get("compliance") or {})],
        "raw_frameworks": sorted((f.get("unmapped", {}).get("compliance") or {})),
    }


def in_framework(item, prefix):
    return any(k.startswith(prefix) for k in item["frameworks"])


def summarize(findings, accepted, expected, today):
    """Return the Markdown summary and the counts: passed findings, failed ones not
    accepted, accepted ones, and the failed critical and high not accepted."""
    items = [fields(f) for f in findings]
    by_key = {(a["check"], a["account"], a["resource"]): a for a in accepted}
    failed = [i for i in items if i["failed"]]
    for i in failed:
        entry = by_key.get((i["check"], i["account"], i["resource"]))
        i["accepted"] = bool(entry) and entry["review"] >= today

    accounts = list(expected) + sorted({i["account"] for i in items} - set(expected))
    lines = ["# Prowler summary", "",
             f"Failed findings (one per check and resource) by severity, not counting accepted ones, on {today.isoformat()}.", ""]
    missing = [a for a in expected if a not in {i["account"] for i in items}]
    if missing:
        lines += [f"No findings from: {', '.join(missing)}.", ""]
    for label, prefix in FRAMEWORKS:
        if not any(in_framework(i, prefix) for i in items):
            lines += [f"No finding maps to {label}: check the framework keys in `unmapped.compliance`.", ""]

    lines += ["## Failed findings by severity", "",
              "| Account | Checks | Critical | High | Medium | Low | Informational | Accepted |",
              "| --- | --- | --- | --- | --- | --- | --- | --- |"]
    for account in accounts:
        mine = [i for i in failed if i["account"] == account]
        for label, prefix in (("All checks", None),) + FRAMEWORKS:
            rows = [i for i in mine if prefix is None or in_framework(i, prefix)]
            counts = [sum(1 for i in rows if i["severity"] == s and not i["accepted"]) for s in SEVERITIES]
            accepted_n = sum(1 for i in rows if i["accepted"])
            lines.append(f"| {account} | {label} | " + " | ".join(map(str, counts)) + f" | {accepted_n} |")

    newer = [i for i in failed if not in_framework(i, "cis5.0")
             and any(k.startswith(NEWER_CIS) for k in i["frameworks"])]
    lines += ["", "## Newer CIS only", "",
              "Failures that CIS 6.0 or later maps and CIS 5.0 does not (Security Hub runs CIS 5.0).", ""]
    if newer:
        lines += ["| Check | Account | Resource | Severity | Frameworks |", "| --- | --- | --- | --- | --- |"]
        for i in sorted(newer, key=lambda i: (i["account"], i["check"], i["resource"])):
            cis = ", ".join(k for k in i["raw_frameworks"] if norm(k).startswith(NEWER_CIS))
            lines.append(f"| {i['check']} | {i['account']} | {i['resource']} | {i['severity'].capitalize()} | {cis} |")
    else:
        lines.append("None.")

    lines += ["", "## Accepted findings", ""]
    if accepted:
        lines += ["| Check | Account | Resource | Reason | Review by |", "| --- | --- | --- | --- | --- |"]
        for a in accepted:
            due = " (review overdue: counted as failed)" if a["review"] < today else ""
            lines.append(f"| {a['check']} | {a['account']} | {a['resource']} | {a['reason']} | {a['review'].isoformat()}{due} |")
    else:
        lines.append("None.")

    counts = {"passed": sum(1 for i in items if i["status"] == "PASS"),
              "failed": sum(1 for i in failed if not i["accepted"]),
              "accepted": sum(1 for i in failed if i["accepted"])}
    counts.update({s: sum(1 for i in failed if i["severity"] == s and not i["accepted"]) for s in ("critical", "high")})
    return "\n".join(lines) + "\n", counts


# --- Command line ---

def account_arg(value):
    code, _, account_id = value.partition("=")
    if not CODE_RE.match(code) or not re.fullmatch(r"[0-9]{12}", account_id):
        # Never echo the value: it may hold an account ID
        raise argparse.ArgumentTypeError("expected <code>=<12-digit account ID>")
    return code, account_id


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = parser.add_subparsers(dest="command", required=True)
    r = sub.add_parser("redact", help="copy Prowler's output with account IDs replaced by codes")
    r.add_argument("--account", type=account_arg, action="append", required=True, help="<code>=<account ID>")
    r.add_argument("--input", required=True, help="Prowler's output folder")
    r.add_argument("--output", required=True, help="the redacted copy's folder")
    s = sub.add_parser("summary", help="summarize redacted JSON-OCSF findings")
    s.add_argument("--expect", required=True, help="comma-separated account codes that should report")
    s.add_argument("--accepted", help="the accepted findings (YAML or JSON)")
    s.add_argument("--output", required=True, help="the Markdown summary to write")
    s.add_argument("--today", type=datetime.date.fromisoformat, default=datetime.date.today())
    s.add_argument("files", nargs="*", help="the accounts' .ocsf.json files")
    args = parser.parse_args(argv)

    if args.command == "redact":
        problems = redact_tree(args.input, args.output, {i: c for c, i in args.account})
        for p in problems:
            print(f"prowler_summary: {p}", file=sys.stderr)
        print(f"prowler_summary: {len(problems)} problem(s)", file=sys.stderr)
        return 1 if problems else 0

    findings, unredacted = [], []
    for path in args.files:
        text = Path(path).read_text(encoding="utf-8")
        if ID_RE.search(text):
            unredacted.append(Path(path).name)
            continue
        findings += json.loads(text)
    accepted = load_accepted(args.accepted) if args.accepted else []
    expected = [a for a in args.expect.split(",") if a]
    md, counts = summarize(findings, accepted, expected, args.today)
    Path(args.output).write_text(md, encoding="utf-8")
    for k, v in counts.items():
        print(f"{k}={v}")
    present = {fields(f)["account"] for f in findings}
    failed = False
    for name in unredacted:
        print(f"prowler_summary: {name} holds a 12-digit number; run redact first", file=sys.stderr)
        failed = True
    for a in expected:
        if a not in present:
            print(f"prowler_summary: no findings from {a}", file=sys.stderr)
            failed = True
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
