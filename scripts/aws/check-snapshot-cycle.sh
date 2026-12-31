#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
set -Eeuo pipefail

# check-snapshot-cycle.sh
#
# Checks the demo database's final snapshots, read only: the AWS half of Phase 3 step
# 3.2's test of the snapshot cycle ("After two more demos, only the newest three final
# snapshots exist (aws rds describe-db-snapshots), named by decision 1 of the step 1.6
# spec"). It counts the available manual snapshots named
# rl-aws-wordpress-final-<yyyymmddthhmmssz> (step 1.6 decision 1: A), the pattern of
# modules/rds-mariadb's restore logic and of prune-final-snapshots.sh (step 1.6
# decision 4: A), prints them oldest first and names the newest, which the next
# demo-up restores. It fails when more than --keep (default 3) or fewer than --min
# (default 1) exist. It changes nothing.
#
# Built ahead of the step: the step 3.2 spec scopes the step's build to
# russetleaf-gitops; this script only supports its acceptance check.
#
# PENDING the operator: decision 4 of the step 3.2 spec (the snapshot check in
# russetleaf-infra; scope) decides whether this script is kept and named in the
# spec's scope (A, the recommendation) or dropped with this pull request (B).
#
# The listing is read as JSON with jq, as prune-final-snapshots.sh reads it, so every
# page of the AWS CLI's results is counted.
#
# Credentials come from the environment or from --profile.
#
# See docs/standards/bash.md for the standard this follows.
#
# This program is licensed under the terms of the GNU General Public License v3.0.

########################################
# Initialize constants, exit codes and global variables
# Arguments:
#   None
########################################
function init_script() {
  # Constants
  SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  readonly SCRIPT_DIR
  readonly SCRIPT_NAME="${0##*/}"
  # The final snapshots' names: the instance, then -final- and the time (decision 1)
  readonly SNAPSHOT_PATTERN='^rl-aws-wordpress-final-[0-9]{8}t[0-9]{6}z$'
  readonly DEFAULT_REGION="us-east-1"
  readonly DEFAULT_KEEP=3
  readonly DEFAULT_MIN=1

  # Exit codes (any other non-zero code is that of a failed command)
  readonly ERR_CHECK=1  # The snapshots do not meet the check
  readonly ERR_USAGE=64 # Invalid option or missing argument

  # Global variables
  no_color="false"
  verbose="false"
  keep="${DEFAULT_KEEP}"
  min="${DEFAULT_MIN}"
  region="${DEFAULT_REGION}"
  profile=""
}

########################################
# Parse script parameters
# Globals:
#   no_color, verbose, keep, min, region, profile (set)
# Arguments:
#   $@ (optional): Options passed to the script
########################################
function parse_params() {
  local param

  while [[ $# -gt 0 ]]; do
    param="$1"
    shift
    case "${param}" in
      -h | --help)
        usage
        exit 0
        ;;
      --keep | --min | --profile | --region)
        if [[ $# -eq 0 || -z "$1" ]]; then
          die "${ERR_USAGE}" "${param} needs a value (see ${SCRIPT_NAME} --help)"
        fi
        case "${param}" in
          --keep) keep="$1" ;;
          --min) min="$1" ;;
          --profile) profile="$1" ;;
          --region) region="$1" ;;
        esac
        shift
        ;;
      -n | --no-color)
        no_color="true"
        ;;
      -v | --verbose)
        verbose="true"
        ;;
      *)
        die "${ERR_USAGE}" "invalid option: ${param} (see ${SCRIPT_NAME} --help)"
        ;;
    esac
  done

  if [[ ! "${keep}" =~ ^[1-9][0-9]*$ ]]; then
    die "${ERR_USAGE}" "--keep must be a whole number of at least 1, not ${keep}"
  fi
  if [[ ! "${min}" =~ ^[0-9]+$ ]]; then
    die "${ERR_USAGE}" "--min must be a whole number, not ${min}"
  fi
}

########################################
# Usage
# Arguments:
#   None
# Outputs:
#   Writes usage instructions to stdout
########################################
function usage() {
  cat <<EOF
Usage: ${SCRIPT_NAME} [-h|--help] [--keep N] [--min N] [--profile PROFILE]
       [--region REGION] [-n|--no-color] [-v|--verbose]

Checks, read only, that between --min and --keep final snapshots of the demo database
(rl-aws-wordpress-final-*) are available, and names the newest. Needs bash 4.0 or
later, the AWS CLI and jq.

Available options:
  -h|--help          Display help
  --keep N           The most final snapshots allowed (default: ${DEFAULT_KEEP})
  --min N            The fewest final snapshots expected (default: ${DEFAULT_MIN})
  --profile PROFILE  The AWS CLI profile to use (default: the credentials in the
                     environment)
  --region REGION    The Region of the snapshots (default: ${DEFAULT_REGION})
  -n|--no-color      Turn off text colors (also off when NO_COLOR is set, or the
                     output is not a terminal)
  -v|--verbose       Trace every command

Exit codes:
  0    The check passed
  1    More than --keep or fewer than --min final snapshots are available
  64   Invalid option or missing argument
  Any other non-zero code is that of the command that failed.
EOF
}

########################################
# Run the AWS CLI with the chosen profile and Region, with JSON output
# Globals:
#   profile, region (read)
# Arguments:
#   $@ (required): The aws command and its options
# Outputs:
#   Writes the command's output to stdout
########################################
function aws_run() {
  if [[ -n "${profile}" ]]; then
    aws --profile "${profile}" --region "${region}" --output json "$@"
  else
    aws --region "${region}" --output json "$@"
  fi
}

########################################
# List the available final snapshots, oldest first
# Globals:
#   SNAPSHOT_PATTERN (read)
# Arguments:
#   None
# Outputs:
#   Writes one snapshot name per line to stdout
########################################
function list_final_snapshots() {
  local listed names name
  local -a all=() finals=()

  # Assigned first, so a failed call stops the script
  listed="$(aws_run rds describe-db-snapshots --snapshot-type manual \
    --query "DBSnapshots[?Status=='available'].DBSnapshotIdentifier")"
  names="$(jq -r '.[]' <<<"${listed}")"
  if [[ -n "${names}" ]]; then
    mapfile -t all <<<"${names}"
    for name in "${all[@]}"; do
      if [[ "${name}" =~ ${SNAPSHOT_PATTERN} ]]; then
        finals+=("${name}")
      fi
    done
  fi
  if [[ ${#finals[@]} -gt 0 ]]; then
    printf '%s\n' "${finals[@]}" | sort
  fi
}

########################################
# Count the final snapshots against --keep and --min
# Globals:
#   keep, min, region (read)
# Arguments:
#   None
# Returns:
#   0 when the check passes; otherwise exits with ERR_CHECK through die, so the
#   ERR trap does not report the failure a second time
########################################
function check_snapshots() {
  local listed count
  local -a finals=()

  log_step "Final snapshots in ${region}"
  listed="$(list_final_snapshots)"
  if [[ -n "${listed}" ]]; then
    mapfile -t finals <<<"${listed}"
    printf '%s\n' "${finals[@]}"
  fi
  count=${#finals[@]}

  if [[ ${count} -gt ${keep} ]]; then
    die "${ERR_CHECK}" "${count} final snapshot(s), more than ${keep}: the housekeeping did not run"
  fi
  if [[ ${count} -lt ${min} ]]; then
    die "${ERR_CHECK}" "${count} final snapshot(s), fewer than ${min}"
  fi
  if [[ ${count} -gt 0 ]]; then
    printf 'Newest: %s\n' "${finals[count - 1]}"
  fi
  log_ok "${count} final snapshot(s), between ${min} and ${keep}."
}

########################################
# Main function
# Arguments:
#   $@ (optional): Options passed to the script
########################################
function main() {
  init_script
  # shellcheck source=../lib/common.sh
  source "${SCRIPT_DIR}/../lib/common.sh"
  install_traps
  parse_params "$@"
  init_colors "${no_color}"
  if [[ "${verbose}" == "true" ]]; then
    enable_trace
  fi

  check_snapshots
}

########################################
# Invoke main function
########################################
main "$@"
