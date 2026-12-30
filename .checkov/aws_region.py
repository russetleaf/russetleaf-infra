# The repo's Region policy (Phase 3 step 1.9): AWS resources are created in us-east-1,
# and us-west-2 is allowed only in three roots, WEST_ROOTS: envs/dr (the disaster
# recovery root), envs/org and envs/security (the organization's security services in
# every Region the SCP allows: GuardDuty, Security Hub CSPM, Config, IAM Access
# Analyzer, EBS encryption by default; Phase 1 step 2.1b). CKV_RL_2 reads each AWS
# provider block's region; CKV_RL_3 reads the region argument that AWS provider 6 adds
# to each resource. The Region SCP allows both Regions in every account; this policy
# is narrower and catches a wrong Region before the plan.
#
# PENDING THE OPERATOR (step 1.9 spec): decision 4, the three roots against envs/dr
# alone with a checkov:skip on each security resource (option A is built here); and
# decision 5, a resource region that Checkov cannot resolve in the source left
# UNKNOWN, to the saved plan's scan and tools/check_plan.py (option A is built here).
#
# A source file is in one of those roots when its path, from the scanned folder,
# starts with the root and a slash. A saved plan's path says nothing of its root, so a
# plan scan reads the root from RL_CHECKOV_ROOT (such as envs/dr), as CI sets it beside
# --repo-root-for-plan-enrichment.
#
# This program is licensed under the terms of the GNU General Public License v3.0.

from __future__ import annotations

import os
import re
from typing import Any

from checkov.common.models.enums import CheckCategories, CheckResult
from checkov.terraform.checks.provider.base_check import BaseProviderCheck
from checkov.terraform.checks.resource.base_resource_check import BaseResourceCheck

REGION_PATTERN = re.compile(r"[a-z]{2}(-[a-z]+)+-[0-9]")
PRIMARY_REGIONS = frozenset({"us-east-1"})
WEST_REGIONS = frozenset({"us-east-1", "us-west-2"})
WEST_ROOTS = ("envs/dr", "envs/org", "envs/security")
# The check names list the roots, so a report never claims fewer roots than the code allows
WEST_NOTE = f"us-west-2 also in {', '.join(WEST_ROOTS)}"


def in_west_root(entity_path: str) -> bool:
    """Whether the scanned file (the first field of Checkov's entity path) is in a root that may use us-west-2."""
    scanned_file = entity_path.split(":", 1)[0]
    if scanned_file.endswith(".json"):
        root = os.environ.get("RL_CHECKOV_ROOT", "")
        return root.strip("/") in WEST_ROOTS
    path = scanned_file.lstrip("/")
    return any(path.startswith(f"{root}/") for root in WEST_ROOTS)


def region_result(conf: dict[str, Any], entity_path: str, provider: bool) -> CheckResult:
    """The result for a block's region argument.

    PASSED for an allowed Region and FAILED for another. A provider must set a Region
    Checkov can read (a literal, or a variable with a default): FAILED otherwise. A
    resource without the argument PASSES (its provider's Region applies), and one whose
    argument Checkov cannot resolve in the source (such as each.value.region from a
    computed for_each) is UNKNOWN, left to the saved plan's scan and tools/check_plan.py,
    which see the value.
    """
    value = conf.get("region")
    if isinstance(value, list):
        value = value[0] if value else None
    if value is None:
        return CheckResult.FAILED if provider else CheckResult.PASSED
    if not isinstance(value, str) or not REGION_PATTERN.fullmatch(value):
        return CheckResult.FAILED if provider else CheckResult.UNKNOWN
    allowed = WEST_REGIONS if in_west_root(entity_path) else PRIMARY_REGIONS
    return CheckResult.PASSED if value in allowed else CheckResult.FAILED


class AwsProviderRegion(BaseProviderCheck):
    def __init__(self) -> None:
        super().__init__(
            name=f"AWS provider region is us-east-1 ({WEST_NOTE}), set so Checkov can read it",
            id="CKV_RL_2",
            categories=[CheckCategories.GENERAL_SECURITY],
            supported_provider=["aws"],
        )

    def scan_provider_conf(self, conf: dict[str, list[Any]]) -> CheckResult:
        self.evaluated_keys = ["region"]
        # A provider without a region would take it from the environment, which the
        # code cannot show, so the region must be written in the block
        return region_result(conf, self.entity_path, provider=True)


class AwsResourceRegion(BaseResourceCheck):
    def __init__(self) -> None:
        super().__init__(
            name=f"AWS resource region argument is us-east-1 ({WEST_NOTE})",
            id="CKV_RL_3",
            categories=[CheckCategories.GENERAL_SECURITY],
            supported_resources=["aws_*"],
        )

    def scan_resource_conf(self, conf: dict[str, list[Any]]) -> CheckResult:
        self.evaluated_keys = ["region"]
        # Without the argument, the resource is in its provider's Region, which
        # CKV_RL_2 checks
        return region_result(conf, self.entity_path, provider=False)


check_provider = AwsProviderRegion()
check_resource = AwsResourceRegion()
