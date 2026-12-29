#!/usr/bin/env bats
# shellcheck source-path=SCRIPTDIR
#
# prune-final-snapshots.bats
#
# Tests for prune-final-snapshots.sh. A stub aws command answers describe-db-snapshots
# from STUB_SNAPSHOTS (in the order given, which is not the order of time) and records
# every call in aws.log, so nothing reaches AWS.
#
# This program is licensed under the terms of the GNU General Public License v3.0.

# shellcheck source=SCRIPTDIR/../../lib/bats-helpers.bash
source "${BATS_TEST_DIRNAME}/../../lib/bats-helpers.bash"

# "run !" checks that a command fails, which needs bats 1.5.0
bats_require_minimum_version 1.5.0

SCRIPT="${BATS_TEST_DIRNAME}/../prune-final-snapshots.sh"

function setup() {
  make_isolated_bin
  ln -s "$(command -v sort)" "${BIN}/sort"
  LOG="${BATS_TEST_TMPDIR}/aws.log"
  export LOG
  # Five final snapshots out of order, plus names the pattern must never match: another
  # instance's, a manual copy with a suffix, and an upper-case time.
  export STUB_SNAPSHOTS="rl-aws-wordpress-final-20261203t150000z rl-aws-wordpress-final-20261227t150000z
rl-aws-wordpress-final-20261101t090000z rl-aws-other-final-20261228t150000z
rl-aws-wordpress-final-20261220t150000z rl-aws-wordpress-final-20261227t150000z-copy
rl-aws-wordpress-final-20261215t150000z rl-aws-wordpress-final-20261229T150000Z"
  # The stub records its command line, then answers describe-db-snapshots.
  # Its body is written for the stub, so nothing in it expands here.
  # shellcheck disable=SC2016
  stub_script aws '
echo "$*" >>"${LOG}"
case "$*" in
  *describe-db-snapshots*) echo ${STUB_SNAPSHOTS} ;;
esac
'
}

@test "--help shows the options and exit codes, and exits 0" {
  run "${SCRIPT}" --help
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"Usage: prune-final-snapshots.sh"* ]]
  [[ "${output}" == *"--dry-run"* ]]
  [[ "${output}" == *"Exit codes:"* ]]
}

@test "an unknown option exits 64" {
  run "${SCRIPT}" --bogus
  [ "${status}" -eq 64 ]
  [[ "${output}" == *"invalid option: --bogus"* ]]
}

@test "an option missing its value exits 64" {
  run "${SCRIPT}" --region
  [ "${status}" -eq 64 ]
  [[ "${output}" == *"--region needs a value"* ]]
}

@test "--keep must be a whole number of at least 1, or it exits 64" {
  for value in 0 -1 two 1.5; do
    run "${SCRIPT}" --keep "${value}"
    [ "${status}" -eq 64 ]
    [[ "${output}" == *"--keep must be a whole number of at least 1"* ]]
  done
}

@test "--apply and --dry-run together exit 64" {
  run "${SCRIPT}" --apply --dry-run
  [ "${status}" -eq 64 ]
  [[ "${output}" == *"--apply and --dry-run"* ]]
}

@test "it lists only available manual snapshots, in us-east-1 by default" {
  run_isolated "${SCRIPT}" --no-color
  [ "${status}" -eq 0 ]
  run grep -c 'describe-db-snapshots' "${LOG}"
  [ "${output}" -eq 1 ]
  grep -q -- '--region us-east-1 --output text rds describe-db-snapshots --snapshot-type manual' "${LOG}"
  grep -q -- "--query DBSnapshots\[?Status=='available'\].DBSnapshotIdentifier" "${LOG}"
  run ! grep -q -- '--profile' "${LOG}"
}

@test "--profile and --region are passed to every call" {
  run_isolated "${SCRIPT}" --no-color --profile rl-aws-admin --region us-west-2 --apply
  [ "${status}" -eq 0 ]
  run grep -vc -- '^--profile rl-aws-admin --region us-west-2 ' "${LOG}"
  [ "${output}" -eq 0 ]
}

@test "without --apply it reports what it would keep and delete, and deletes nothing" {
  run_isolated "${SCRIPT}" --no-color
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"dry run"* ]]
  [[ "${output}" == *"Keep rl-aws-wordpress-final-20261227t150000z"* ]]
  [[ "${output}" == *"Keep rl-aws-wordpress-final-20261220t150000z"* ]]
  [[ "${output}" == *"Keep rl-aws-wordpress-final-20261215t150000z"* ]]
  [[ "${output}" == *"Would delete rl-aws-wordpress-final-20261203t150000z"* ]]
  [[ "${output}" == *"Would delete rl-aws-wordpress-final-20261101t090000z"* ]]
  run ! grep -q 'delete-db-snapshot' "${LOG}"
}

@test "--dry-run is the same as no --apply" {
  run_isolated "${SCRIPT}" --no-color --dry-run
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"Would delete rl-aws-wordpress-final-20261101t090000z"* ]]
  run ! grep -q 'delete-db-snapshot' "${LOG}"
}

@test "with --apply it keeps the newest 3 by name and deletes the rest, oldest first" {
  run_isolated "${SCRIPT}" --no-color --apply
  [ "${status}" -eq 0 ]
  run grep -o 'delete-db-snapshot.*' "${LOG}"
  [ "${#lines[@]}" -eq 2 ]
  [ "${lines[0]}" == "delete-db-snapshot --db-snapshot-identifier rl-aws-wordpress-final-20261101t090000z" ]
  [ "${lines[1]}" == "delete-db-snapshot --db-snapshot-identifier rl-aws-wordpress-final-20261203t150000z" ]
}

@test "names outside the final-snapshot pattern are never deleted" {
  run_isolated "${SCRIPT}" --no-color --apply --keep 1
  [ "${status}" -eq 0 ]
  run ! grep -q 'delete-db-snapshot.*\(rl-aws-other-final\|-copy\|T150000Z\)' "${LOG}"
  run grep -c 'delete-db-snapshot' "${LOG}"
  [ "${output}" -eq 4 ]
}

@test "--keep changes how many are kept" {
  run_isolated "${SCRIPT}" --no-color --apply --keep 4
  [ "${status}" -eq 0 ]
  run grep -o 'delete-db-snapshot.*' "${LOG}"
  [ "${#lines[@]}" -eq 1 ]
  [ "${lines[0]}" == "delete-db-snapshot --db-snapshot-identifier rl-aws-wordpress-final-20261101t090000z" ]
}

@test "with no more than --keep final snapshots it deletes nothing" {
  STUB_SNAPSHOTS="rl-aws-wordpress-final-20261220t150000z rl-aws-wordpress-final-20261227t150000z" \
    run_isolated "${SCRIPT}" --no-color --apply
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"Nothing to delete"* ]]
  run ! grep -q 'delete-db-snapshot' "${LOG}"
}

@test "with no final snapshot at all it deletes nothing and exits 0" {
  STUB_SNAPSHOTS="None" run_isolated "${SCRIPT}" --no-color --apply
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"No final snapshot"* ]]
  run ! grep -q 'delete-db-snapshot' "${LOG}"
}

@test "a failed AWS call stops the script with that call's exit code" {
  stub_script aws 'exit 255'
  run_isolated "${SCRIPT}" --no-color --apply
  [ "${status}" -eq 255 ]
}

@test "a failed delete stops the script before the next delete" {
  # Its body is written for the stub, so nothing in it expands here.
  # shellcheck disable=SC2016
  stub_script aws '
echo "$*" >>"${LOG}"
case "$*" in
  *describe-db-snapshots*) echo ${STUB_SNAPSHOTS} ;;
  *delete-db-snapshot*) exit 254 ;;
esac
'
  run_isolated "${SCRIPT}" --no-color --apply
  [ "${status}" -eq 254 ]
  run grep -c 'delete-db-snapshot' "${LOG}"
  [ "${output}" -eq 1 ]
}
