#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
set -Eeuo pipefail

# delete-default-vpcs.sh
#
# Deletes the default VPC that AWS creates in every Region of every new account, in
# every Region enabled in each account, the management account included (Phase 1
# step 2.0; AWS's startup security baseline, ACCT.09: "delete them in each Region,
# including Regions where you do not plan to deploy workloads", since they
# "introduce risk of unintended exposure of resources"). For each account profile and Region it finds the VPC AWS marks as the
# default, refuses it if any network interface is in it, those managed by AWS
# services included (something is using it), then deletes its subnets, detaches and
# deletes its internet gateways, and deletes the VPC, in the order of AWS's "Delete
# your VPC" page for the command line. Without --apply it only reports what it would delete.
#
# Signed in through IAM Identity Center first (aws sso login --sso-session
# russetleaf), with the rl-<code>-admin profiles of the AWS management account setup
# guide, Part 3.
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
  readonly DEFAULT_PROFILES=(rl-mgmt-admin rl-backup-admin rl-logs-admin rl-onprem-admin
    rl-policytest-admin rl-security-admin rl-shared-admin)
  # The Region the enabled Regions are listed from
  readonly LIST_REGION="us-east-1"

  # Exit codes (any other non-zero code is that of a failed command)
  readonly ERR_USAGE=64  # Invalid option or missing argument
  readonly ERR_IN_USE=65 # A default VPC has network interfaces, so it was not deleted

  # Global variables
  no_color="false"
  verbose="false"
  apply="false"
  profiles=()
  regions=()
  in_use=0
}

########################################
# Parse script parameters
# Globals:
#   no_color, verbose, apply, profiles, regions (set)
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
      -n | --no-color)
        no_color="true"
        ;;
      --profile)
        if [[ $# -eq 0 || -z "$1" ]]; then
          die "${ERR_USAGE}" "--profile needs a value (see ${SCRIPT_NAME} --help)"
        fi
        profiles+=("$1")
        shift
        ;;
      --region)
        if [[ $# -eq 0 || -z "$1" ]]; then
          die "${ERR_USAGE}" "--region needs a value (see ${SCRIPT_NAME} --help)"
        fi
        regions+=("$1")
        shift
        ;;
      -v | --verbose)
        verbose="true"
        ;;
      *)
        die "${ERR_USAGE}" "invalid option: ${param} (see ${SCRIPT_NAME} --help)"
        ;;
    esac
  done

  if [[ ${#profiles[@]} -eq 0 ]]; then
    profiles=("${DEFAULT_PROFILES[@]}")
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
Usage: ${SCRIPT_NAME} [-h|--help] [--apply] [--profile PROFILE]... [--region REGION]...
       [-n|--no-color] [-v|--verbose]

Deletes the default VPC, with its subnets and internet gateways, in each account
profile and Region. Without --apply it only reports what it would delete.

Available options:
  -h|--help          Display help
  --apply            Delete; without it, report only
  --profile PROFILE  An AWS CLI profile to work in; repeat for more (default: the
                     seven accounts' admin profiles, rl-mgmt-admin,
                     rl-backup-admin, rl-logs-admin, rl-onprem-admin,
                     rl-policytest-admin, rl-security-admin and rl-shared-admin)
  --region REGION    A Region to work in; repeat for more (default: every Region
                     enabled in the account)
  -n|--no-color      Turn off text colors (also off when NO_COLOR is set, or the
                     output is not a terminal)
  -v|--verbose       Trace every command

Exit codes:
  0    Success: no default VPC is left (or, without --apply, the report is done)
  64   Invalid option or missing argument
  65   A default VPC has network interfaces in it, so it was left alone
  Any other non-zero code is that of the command that failed.
EOF
}

########################################
# Run the AWS CLI in one profile and Region, with text output
# Arguments:
#   $1 (required): Profile
#   $2 (required): Region
#   $@ (required): The aws command and its options, after the profile and Region
# Outputs:
#   Writes the command's output to stdout
########################################
function aws_in() {
  local profile="$1" region="$2"
  shift 2

  aws --profile "${profile}" --region "${region}" --output text "$@"
}

########################################
# Delete (or, without --apply, report) the default VPC in one profile and Region
# Globals:
#   apply (read)
#   in_use (set)
# Arguments:
#   $1 (required): Profile
#   $2 (required): Region
# Outputs:
#   Writes what it finds and does to stdout, and refusals to stderr
########################################
function delete_default_vpc() {
  local profile="$1" region="$2"
  local vpc interfaces gateway subnet
  local -a gateways subnets

  log_step "${profile} in ${region}"
  vpc="$(aws_in "${profile}" "${region}" ec2 describe-vpcs \
    --filters Name=is-default,Values=true --query 'Vpcs[].VpcId')"
  if [[ -z "${vpc}" || "${vpc}" == "None" ]]; then
    log_ok "No default VPC."
    return 0
  fi
  if [[ "${vpc}" == *[[:space:]]* ]]; then
    die 1 "more than one default VPC reported: ${vpc}"
  fi

  interfaces="$(aws_in "${profile}" "${region}" ec2 describe-network-interfaces \
    --include-managed-resources --filters "Name=vpc-id,Values=${vpc}" --query 'length(NetworkInterfaces)')"
  if [[ "${interfaces}" != "0" ]]; then
    log_warn "${vpc} has ${interfaces} network interface(s): something uses it, so it is left alone"
    in_use=$((in_use + 1))
    return 0
  fi

  read -r -a gateways <<<"$(aws_in "${profile}" "${region}" ec2 describe-internet-gateways \
    --filters "Name=attachment.vpc-id,Values=${vpc}" --query 'InternetGateways[].InternetGatewayId')"
  read -r -a subnets <<<"$(aws_in "${profile}" "${region}" ec2 describe-subnets \
    --filters "Name=vpc-id,Values=${vpc}" --query 'Subnets[].SubnetId')"

  if [[ "${apply}" != "true" ]]; then
    printf 'Would delete %s: %d internet gateway(s) %s, %d subnet(s) %s\n' "${vpc}" \
      "${#gateways[@]}" "${gateways[*]}" "${#subnets[@]}" "${subnets[*]}"
    return 0
  fi

  for subnet in "${subnets[@]}"; do
    aws_in "${profile}" "${region}" ec2 delete-subnet --subnet-id "${subnet}"
  done
  for gateway in "${gateways[@]}"; do
    aws_in "${profile}" "${region}" ec2 detach-internet-gateway \
      --internet-gateway-id "${gateway}" --vpc-id "${vpc}"
    aws_in "${profile}" "${region}" ec2 delete-internet-gateway --internet-gateway-id "${gateway}"
  done
  aws_in "${profile}" "${region}" ec2 delete-vpc --vpc-id "${vpc}"
  log_ok "Deleted ${vpc}, ${#gateways[@]} internet gateway(s) and ${#subnets[@]} subnet(s)."
}

########################################
# Main function
# Arguments:
#   $@ (optional): Options passed to the script
########################################
function main() {
  local profile region
  local -a profile_regions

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
    log_warn "report only: run with --apply to delete"
  fi
  for profile in "${profiles[@]}"; do
    if [[ ${#regions[@]} -gt 0 ]]; then
      profile_regions=("${regions[@]}")
    else
      read -r -a profile_regions <<<"$(aws_in "${profile}" "${LIST_REGION}" ec2 describe-regions \
        --query 'Regions[].RegionName')"
    fi
    for region in "${profile_regions[@]}"; do
      delete_default_vpc "${profile}" "${region}"
    done
  done

  if [[ ${in_use} -gt 0 ]]; then
    die "${ERR_IN_USE}" "${in_use} default VPC(s) left alone because they are in use"
  fi
}

########################################
# Invoke main function
########################################
main "$@"
