#!/usr/bin/env bats
# shellcheck source-path=SCRIPTDIR
#
# delete-default-vpcs.bats
#
# Tests for delete-default-vpcs.sh. A stub aws command answers the describe calls
# from STUB_REGIONS, STUB_VPC, STUB_ENIS, STUB_IGWS and STUB_SUBNETS, and records every call in
# aws.log, so nothing reaches AWS.
#
# This program is licensed under the terms of the GNU General Public License v3.0.

# shellcheck source=SCRIPTDIR/../../lib/bats-helpers.bash
source "${BATS_TEST_DIRNAME}/../../lib/bats-helpers.bash"

# "run !" checks that a command fails, which needs bats 1.5.0
bats_require_minimum_version 1.5.0

SCRIPT="${BATS_TEST_DIRNAME}/../delete-default-vpcs.sh"

function setup() {
  make_isolated_bin
  LOG="${BATS_TEST_TMPDIR}/aws.log"
  export LOG
  export STUB_REGIONS="us-east-1 us-west-2 eu-west-1" STUB_VPC="vpc-0abc" STUB_ENIS="0" STUB_IGWS="igw-1" STUB_SUBNETS="subnet-a subnet-b"
  # The stub records its profile, Region and command, then answers the describe calls.
  # Its body is written for the stub, so nothing in it expands here.
  # shellcheck disable=SC2016
  stub_script aws '
profile="" region="" args=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --profile) profile="$2"; shift 2 ;;
    --region) region="$2"; shift 2 ;;
    --output) shift 2 ;;
    *) args+=("$1"); shift ;;
  esac
done
echo "${profile} ${region} ${args[*]}" >>"${LOG}"
case "${args[1]}" in
  describe-regions) echo "${STUB_REGIONS}" ;;
  describe-vpcs) echo "${STUB_VPC}" ;;
  describe-network-interfaces) echo "${STUB_ENIS}" ;;
  describe-internet-gateways) echo "${STUB_IGWS}" ;;
  describe-subnets) echo "${STUB_SUBNETS}" ;;
esac
'
}

@test "--help shows the options and exit codes, and exits 0" {
  run "${SCRIPT}" --help
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"Usage: delete-default-vpcs.sh"* ]]
  [[ "${output}" == *"Exit codes:"* ]]
}

@test "an unknown option exits 64" {
  run "${SCRIPT}" --bogus
  [ "${status}" -eq 64 ]
  [[ "${output}" == *"invalid option: --bogus"* ]]
}

@test "an option missing its value exits 64" {
  run "${SCRIPT}" --profile
  [ "${status}" -eq 64 ]
  [[ "${output}" == *"--profile needs a value"* ]]
}

@test "by default it looks in every enabled Region of all seven accounts' admin profiles" {
  STUB_VPC="" run_isolated "${SCRIPT}" --no-color
  [ "${status}" -eq 0 ]
  [ "$(grep -c 'describe-regions' "${LOG}")" -eq 7 ]
  [ "$(grep -c 'describe-vpcs' "${LOG}")" -eq 21 ]
  for profile in rl-mgmt-admin rl-backup-admin rl-logs-admin rl-onprem-admin rl-policytest-admin \
    rl-security-admin rl-shared-admin; do
    grep -q "^${profile} us-east-1 ec2 describe-regions" "${LOG}"
    for region in us-east-1 us-west-2 eu-west-1; do
      grep -q "^${profile} ${region} ec2 describe-vpcs" "${LOG}"
    done
  done
}

@test "--region replaces the enabled Regions, which are then not listed" {
  STUB_VPC="" run_isolated "${SCRIPT}" --no-color --profile p --region r1 --region r2
  [ "${status}" -eq 0 ]
  run ! grep -q 'describe-regions' "${LOG}"
  [ "$(grep -c 'describe-vpcs' "${LOG}")" -eq 2 ]
}

@test "with no default VPC it reports so and deletes nothing" {
  STUB_VPC="" run_isolated "${SCRIPT}" --no-color --profile p --region r --apply
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"No default VPC."* ]]
  run ! grep -q 'delete-\|detach-' "${LOG}"
}

@test "without --apply it reports what it would delete and deletes nothing" {
  run_isolated "${SCRIPT}" --no-color --profile p --region r
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"report only"* ]]
  [[ "${output}" == *"Would delete vpc-0abc: 1 internet gateway(s) igw-1, 2 subnet(s) subnet-a subnet-b"* ]]
  run ! grep -q 'delete-\|detach-' "${LOG}"
}

@test "with --apply it deletes the subnets, then detaches and deletes the gateway, then the VPC" {
  run_isolated "${SCRIPT}" --no-color --profile p --region r --apply
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"Deleted vpc-0abc, 1 internet gateway(s) and 2 subnet(s)."* ]]
  run grep -o 'detach-internet-gateway.*\|delete-.*' "${LOG}"
  [ "${lines[0]}" == "delete-subnet --subnet-id subnet-a" ]
  [ "${lines[1]}" == "delete-subnet --subnet-id subnet-b" ]
  [ "${lines[2]}" == "detach-internet-gateway --internet-gateway-id igw-1 --vpc-id vpc-0abc" ]
  [ "${lines[3]}" == "delete-internet-gateway --internet-gateway-id igw-1" ]
  [ "${lines[4]}" == "delete-vpc --vpc-id vpc-0abc" ]
}

@test "a default VPC with network interfaces is left alone, and it exits 65" {
  STUB_ENIS="2" run_isolated "${SCRIPT}" --no-color --profile p --region r --apply
  [ "${status}" -eq 65 ]
  grep -q 'describe-network-interfaces --include-managed-resources' "${LOG}"
  [[ "${output}" == *"vpc-0abc has 2 network interface(s)"* ]]
  run ! grep -q 'delete-\|detach-' "${LOG}"
}

@test "a VPC with no gateways or subnets is still deleted" {
  STUB_IGWS="" STUB_SUBNETS="" run_isolated "${SCRIPT}" --no-color --profile p --region r --apply
  [ "${status}" -eq 0 ]
  grep -q 'delete-vpc --vpc-id vpc-0abc' "${LOG}"
  run ! grep -q 'delete-subnet\|internet-gateway --' "${LOG}"
}

@test "a failed AWS call stops the script with that call's exit code" {
  stub_script aws 'exit 255'
  run_isolated "${SCRIPT}" --no-color --profile p --region r --apply
  [ "${status}" -eq 255 ]
}
