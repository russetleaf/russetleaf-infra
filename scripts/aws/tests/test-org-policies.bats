#!/usr/bin/env bats
# shellcheck source-path=SCRIPTDIR
#
# test-org-policies.bats
#
# Tests for test-org-policies.sh. A stub aws command answers every call the script
# makes with the values a correctly configured account returns; STUB_BREAK makes one
# answer wrong, and every call is recorded in aws.log, so nothing reaches AWS.
#
# This program is licensed under the terms of the GNU General Public License v3.0.

# shellcheck source=SCRIPTDIR/../../lib/bats-helpers.bash
source "${BATS_TEST_DIRNAME}/../../lib/bats-helpers.bash"

# "run !" checks that a command fails, which needs bats 1.5.0
bats_require_minimum_version 1.5.0

SCRIPT="${BATS_TEST_DIRNAME}/../test-org-policies.sh"

function setup() {
  make_isolated_bin
  # The script also uses these, beyond the helpers' isolated set
  local util
  for util in cut jq sort tr; do
    ln -s "$(command -v "${util}")" "${BIN}/${util}"
  done
  LOG="${BATS_TEST_TMPDIR}/aws.log"
  export LOG
  export STUB_ACCOUNT_NAME="russetleaf-policy-test" STUB_BREAK=""
  # The stub's body is written for the stub, so nothing in it expands here.
  # shellcheck disable=SC2016
  stub_script aws '
args=() region="" action="" resource="" query="" source="" context=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --region) region="$2"; shift 2 ;;
    --query) query="$2"; shift 2 ;;
    --policy-source-arn) source="$2"; shift 2 ;;
    --context-entries) context="$2"; shift 2 ;;
    --profile | --output | --filters | --path-prefix) shift 2 ;;
    --action-names) action="$2"; shift 2 ;;
    --resource-arns) resource="$2"; shift 2 ;;
    --policy-type) args+=("$2"); shift 2 ;;
    --target-id | --account-id) shift 2 ;;
    *) args+=("$1"); shift ;;
  esac
done
echo "${region} ${args[*]} ${action} ${resource} ${context}" >>"${LOG}"
case "${args[1]}" in
  get-caller-identity) echo 111122223333 ;;
  describe-account) echo "${STUB_ACCOUNT_NAME}" ;;
  list-accounts) printf "111122223333\trussetleaf-policy-test\n444455556666\trussetleaf-onprem\n" ;;
  list-roles)
    role="read-only"
    [[ "${query}" == *AWSReservedSSO_admin_* ]] && role="admin"
    echo "arn:aws:iam::111122223333:role/aws-reserved/sso.amazonaws.com/AWSReservedSSO_${role}_abc" ;;
  describe-vpcs)
    if [[ "${region}" == eu-west-1 ]]; then
      [[ "${STUB_BREAK}" == region ]] && exit 0
      echo "An error occurred (UnauthorizedOperation)" >&2; exit 254
    fi
    echo 0 ;;
  simulate-principal-policy)
    if [[ "${action}" == s3:ListAllMyBuckets ]]; then echo "allowed True"
    elif [[ "${STUB_BREAK}" == "${action}" ]]; then echo "allowed True"
    elif [[ "${action}" == cloudtrail:* || "${action}" == guardduty:* || "${action}" == access-analyzer:* ]]; then
      if [[ "${source}" == *_admin_* ]]; then echo "allowed True"; else echo "explicitDeny False"; fi
    elif [[ "${STUB_ACCOUNT_NAME}" == russetleaf-onprem && "${resource}" == *rl-onprem-cluster* ]]; then echo "allowed True"
    else echo "explicitDeny False"; fi ;;
  describe-vpc-block-public-access-options) echo "block-bidirectional allowed declarative-policy" ;;
  get-instance-metadata-defaults) echo "required 2 enabled disabled declarative-policy enabled" ;;
  get-serial-console-access-status) echo "False declarative-policy" ;;
  get-snapshot-block-public-access-state) echo "block-all-sharing declarative-policy" ;;
  get-image-block-public-access-state) echo "block-new-sharing declarative-policy" ;;
  describe-effective-policy)
    if [[ "${args[2]}" == TAG_POLICY ]]; then
      echo "{\"tags\":{\"env\":{\"tag_key\":\"Env\"},\"managedby\":{\"tag_key\":\"ManagedBy\"},\"project\":{\"tag_key\":\"Project\"},\"site\":{\"tag_key\":\"Site\"}}}"
    elif [[ "${STUB_BREAK}" == ai ]]; then echo "{}"
    else echo "{\"services\":{\"default\":{\"opt_out_policy\":\"optOut\"}}}"; fi ;;
esac
'
}

@test "--help shows the options and exit codes, and exits 0" {
  run "${SCRIPT}" --help
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"Usage: test-org-policies.sh"* ]]
  [[ "${output}" == *"Exit codes:"* ]]
}

@test "an unknown option exits 64" {
  run "${SCRIPT}" --bogus
  [ "${status}" -eq 64 ]
  [[ "${output}" == *"invalid option: --bogus"* ]]
}

@test "--profile without a value exits 64" {
  run "${SCRIPT}" --profile
  [ "${status}" -eq 64 ]
  [[ "${output}" == *"--profile needs a value"* ]]
}

@test "a correctly configured account passes every test and changes nothing" {
  run_isolated "${SCRIPT}" --no-color
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"Every test passed."* ]]
  run ! grep -q 'FAIL' <<<"${output}"
  run ! grep -qE ' (create|delete|put|update|attach|detach|move)-' "${LOG}"
}

@test "a request in an allowed Region that succeeds fails the Region test" {
  STUB_BREAK="region" run_isolated "${SCRIPT}" --no-color
  [ "${status}" -eq 65 ]
  [[ "${output}" == *"FAIL ec2:DescribeVpcs in eu-west-1 is refused"* ]]
}

@test "an action the SCPs should deny but allow fails its test" {
  STUB_BREAK="organizations:LeaveOrganization" run_isolated "${SCRIPT}" --no-color
  [ "${status}" -eq 65 ]
  [[ "${output}" == *"FAIL DenyLeaveAndCloseAccount: organizations:LeaveOrganization"* ]]
}

@test "every simulation sets aws:RequestedRegion to an allowed Region" {
  run_isolated "${SCRIPT}" --no-color
  [ "${status}" -eq 0 ]
  [ "$(grep -c 'simulate-principal-policy' "${LOG}")" -gt 0 ]
  run ! grep -q 'simulate-principal-policy' <<<"$(grep -v 'ContextKeyName=aws:RequestedRegion,ContextKeyValues=us-east-1,' "${LOG}")"
}

@test "in russetleaf-onprem the cluster's users are expected to be allowed" {
  STUB_ACCOUNT_NAME="russetleaf-onprem" run_isolated "${SCRIPT}" --no-color --profile rl-onprem-admin
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"Testing russetleaf-onprem"* ]]
}

@test "the AI opt-out checks only the account under test, unless --all-accounts" {
  run_isolated "${SCRIPT}" --no-color
  [ "$(grep -c 'AISERVICES_OPT_OUT_POLICY' "${LOG}")" -eq 1 ]
  : >"${LOG}"
  run_isolated "${SCRIPT}" --no-color --all-accounts
  [ "${status}" -eq 0 ]
  [ "$(grep -c 'AISERVICES_OPT_OUT_POLICY' "${LOG}")" -eq 2 ]
}

@test "an account not opted out fails its test" {
  STUB_BREAK="ai" run_isolated "${SCRIPT}" --no-color
  [ "${status}" -eq 65 ]
  [[ "${output}" == *"FAIL russetleaf-policy-test opted out of every AI service"* ]]
}
