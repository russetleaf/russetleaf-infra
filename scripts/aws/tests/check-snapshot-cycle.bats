#!/usr/bin/env bats
# shellcheck source-path=SCRIPTDIR
#
# check-snapshot-cycle.bats
#
# Tests for check-snapshot-cycle.sh. A stub aws command answers describe-db-snapshots
# with a JSON array built from STUB_SNAPSHOTS, and records every call in aws.log, so
# nothing reaches AWS. The script runs with the isolated PATH.
#
# This program is licensed under the terms of the GNU General Public License v3.0.

# shellcheck source=SCRIPTDIR/../../lib/bats-helpers.bash
source "${BATS_TEST_DIRNAME}/../../lib/bats-helpers.bash"

SCRIPT="${BATS_TEST_DIRNAME}/../check-snapshot-cycle.sh"

# The stub's answer to describe-db-snapshots: STUB_SNAPSHOTS as a JSON array of strings,
# one per line, as the AWS CLI prints a --query list. Written for the stub, so nothing
# in it expands here.
# shellcheck disable=SC2016
JSON_ANSWER='sep=""; printf "[\n"; for n in ${STUB_SNAPSHOTS}; do printf "%s    \"%s\"" "${sep}" "${n}"; sep=",
"; done; printf "\n]\n"'

function setup() {
  make_isolated_bin
  ln -s "$(command -v sort)" "${BIN}/sort"
  ln -s "$(command -v jq)" "${BIN}/jq"
  LOG="${BATS_TEST_TMPDIR}/aws.log"
  export LOG
  # Three final snapshots out of order, plus names the pattern must never match.
  export STUB_SNAPSHOTS="rl-aws-wordpress-final-20261227t150000z rl-aws-other-final-20261228t150000z
rl-aws-wordpress-final-20261215t150000z rl-aws-wordpress-final-20261227t150000z-copy
rl-aws-wordpress-final-20261220t150000z"
  # The stub's body is single-quoted so that $* and ${LOG} expand when the stub runs,
  # not here; only JSON_ANSWER is spliced in now.
  # shellcheck disable=SC2016
  stub_script aws '
echo "$*" >>"${LOG}"
case "$*" in
  *describe-db-snapshots*) '"${JSON_ANSWER}"' ;;
  *) exit 99 ;;
esac
'
}

@test "--help shows the options and exit codes, and exits 0" {
  run_isolated "${SCRIPT}" --help
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"Usage: check-snapshot-cycle.sh"* ]]
  [[ "${output}" == *"Exit codes:"* ]]
}

@test "an unknown option exits 64" {
  run_isolated "${SCRIPT}" --bogus
  [ "${status}" -eq 64 ]
  [[ "${output}" == *"invalid option: --bogus"* ]]
}

@test "--keep and --min must be whole numbers, or it exits 64" {
  run_isolated "${SCRIPT}" --keep 0
  [ "${status}" -eq 64 ]
  run_isolated "${SCRIPT}" --min two
  [ "${status}" -eq 64 ]
  run_isolated "${SCRIPT}" --region
  [ "${status}" -eq 64 ]
}

@test "three final snapshots pass, and the newest is named" {
  run_isolated "${SCRIPT}" --no-color
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"3 final snapshot(s)"* ]]
  [[ "${output}" == *"Newest: rl-aws-wordpress-final-20261227t150000z"* ]]
  [[ "${output}" != *"rl-aws-other"* ]]
  [[ "${output}" != *"-copy"* ]]
}

@test "more final snapshots than --keep fail with exit 1" {
  STUB_SNAPSHOTS="rl-aws-wordpress-final-20261101t090000z rl-aws-wordpress-final-20261215t150000z
rl-aws-wordpress-final-20261220t150000z rl-aws-wordpress-final-20261227t150000z" \
    run_isolated "${SCRIPT}" --no-color
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"4 final snapshot(s), more than 3"* ]]
  [[ "${output}" != *"failed with exit code"* ]]
}

@test "fewer final snapshots than --min fail with exit 1" {
  run_isolated "${SCRIPT}" --no-color --min 4 --keep 5
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"fewer than 4"* ]]
  [[ "${output}" != *"failed with exit code"* ]]
}

@test "no final snapshot fails by default" {
  STUB_SNAPSHOTS="" run_isolated "${SCRIPT}" --no-color
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"0 final snapshot(s)"* ]]
  [[ "${output}" != *"failed with exit code"* ]]
}

@test "it only reads: one describe call, with the profile and Region given" {
  run_isolated "${SCRIPT}" --no-color --profile demo --region us-west-2
  [ "${status}" -eq 0 ]
  [ "$(grep -c . "${LOG}")" -eq 1 ]
  grep -q -- '--profile demo --region us-west-2 --output json rds describe-db-snapshots --snapshot-type manual' "${LOG}"
}

@test "a failed AWS call stops the script with its code" {
  stub_script aws 'exit 7'
  run_isolated "${SCRIPT}" --no-color
  [ "${status}" -eq 7 ]
}
