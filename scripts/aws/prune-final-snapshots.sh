#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
set -Eeuo pipefail

# prune-final-snapshots.sh
#
# Keeps the newest final snapshots of the demo stack's database and deletes the rest:
# the snapshot housekeeping that runs as the last step of demo-down (Phase 3 step 5.1),
# with the demo apply role, rl-aws-github-demo-apply (Phase 3 step 1.6 spec, decision 4:
# A, "lists the final snapshots matching rl-aws-wordpress-final-*, keeps the newest 3
# and deletes the rest"). A final snapshot is a manual RDS snapshot whose name matches
# the restore logic's pattern in modules/rds-mariadb exactly,
# rl-aws-wordpress-final-<yyyymmddthhmmssz> (decision 1: A); the names sort in time
# order, so the newest are the last by name. Only available snapshots are listed, so
# one still being created is neither counted nor deleted. Without --apply it only
# reports what it would keep and delete.
#
# The listing is read as JSON with jq: with --output text, the AWS CLI applies --query to
# each page of 100 snapshots and prints one line per page, so a read of one line would
# miss every page after the first; with --output json it prints one array of all pages.
# No empty array is expanded under set -u, so it runs on bash 4.0 and later (mapfile),
# not only on 4.4 and later.
#
# Credentials come from the environment (the workflow's OIDC role) or from --profile.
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

  # Exit codes (any other non-zero code is that of a failed command)
  readonly ERR_USAGE=64 # Invalid option or missing argument

  # Global variables
  no_color="false"
  verbose="false"
  apply="false"
  dry_run="false"
  keep="${DEFAULT_KEEP}"
  region="${DEFAULT_REGION}"
  profile=""
}

########################################
# Parse script parameters
# Globals:
#   no_color, verbose, apply, dry_run, keep, region, profile (set)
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
      --apply)
        apply="true"
        ;;
      --dry-run)
        dry_run="true"
        ;;
      --keep | --profile | --region)
        if [[ $# -eq 0 || -z "$1" ]]; then
          die "${ERR_USAGE}" "${param} needs a value (see ${SCRIPT_NAME} --help)"
        fi
        case "${param}" in
          --keep) keep="$1" ;;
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
  if [[ "${apply}" == "true" && "${dry_run}" == "true" ]]; then
    die "${ERR_USAGE}" "--apply and --dry-run cannot be given together"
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
Usage: ${SCRIPT_NAME} [-h|--help] [--apply|--dry-run] [--keep N] [--profile PROFILE]
       [--region REGION] [-n|--no-color] [-v|--verbose]

Keeps the newest N final snapshots of the demo database (rl-aws-wordpress-final-*)
and deletes the rest. Without --apply it only reports what it would keep and delete.
Needs bash 4.0 or later, the AWS CLI and jq.

Available options:
  -h|--help          Display help
  --apply            Delete; without it, report only
  --dry-run          Report only (the default; cannot be given with --apply)
  --keep N           How many of the newest final snapshots to keep (default: ${DEFAULT_KEEP})
  --profile PROFILE  The AWS CLI profile to use (default: the credentials in the
                     environment, such as the workflow's OIDC role)
  --region REGION    The Region of the snapshots (default: ${DEFAULT_REGION})
  -n|--no-color      Turn off text colors (also off when NO_COLOR is set, or the
                     output is not a terminal)
  -v|--verbose       Trace every command

Exit codes:
  0    Success: no more than N final snapshots are left (or, without --apply, the
       report is done)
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
  # Two calls rather than an array that may be empty, which set -u refuses before bash 4.4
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

  # Assigned first, so a failed call stops the script (a process substitution would hide it)
  listed="$(aws_run rds describe-db-snapshots --snapshot-type manual \
    --query "DBSnapshots[?Status=='available'].DBSnapshotIdentifier")"
  # One array of every page's names; jq fails on anything else, which stops the script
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
# Keep the newest final snapshots and delete (or, without --apply, report) the rest
# Globals:
#   apply, keep (read)
# Arguments:
#   None
# Outputs:
#   Writes what it finds and does to stdout
########################################
function prune_final_snapshots() {
  local listed name count index
  local -a finals=()

  log_step "Final snapshots in ${region}"
  # Assigned first, so a failed listing stops the script (a process substitution would hide it)
  listed="$(list_final_snapshots)"
  if [[ -n "${listed}" ]]; then
    mapfile -t finals <<<"${listed}"
  fi
  count=${#finals[@]}
  if [[ ${count} -eq 0 ]]; then
    log_ok "No final snapshot found."
    return 0
  fi

  for ((index = count - 1; index >= 0 && index >= count - keep; index--)); do
    printf 'Keep %s\n' "${finals[index]}"
  done
  if [[ ${count} -le ${keep} ]]; then
    log_ok "Nothing to delete: ${count} final snapshot(s), keeping up to ${keep}."
    return 0
  fi

  for ((index = 0; index < count - keep; index++)); do
    name="${finals[index]}"
    if [[ "${apply}" != "true" ]]; then
      printf 'Would delete %s\n' "${name}"
      continue
    fi
    aws_run rds delete-db-snapshot --db-snapshot-identifier "${name}" >/dev/null
    printf 'Deleted %s\n' "${name}"
  done
  if [[ "${apply}" == "true" ]]; then
    log_ok "Deleted $((count - keep)) final snapshot(s), kept ${keep}."
  fi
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

  if [[ "${apply}" != "true" ]]; then
    log_warn "dry run: run with --apply to delete"
  fi
  prune_final_snapshots
}

########################################
# Invoke main function
########################################
main "$@"
