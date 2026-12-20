#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
set -Eeuo pipefail

# test-org-policies.sh
#
# Read-only tests of the Organization's policies in one member account (Phase 1 step
# 2.0; by default russetleaf-policy-test, in Policy Staging, where every policy
# change is tested first). It changes nothing: a deny that would be dangerous to try
# live (leaving the Organization, deleting Identity Center's SAML provider) is checked
# with the IAM policy simulator, which evaluates SCPs but not RCPs. The tests that
# create resources (the RCPs, the tag policy, root credentials, the Suspended OU) are
# in the AWS policy test guide.
#
# Signed in through IAM Identity Center first (aws sso login --sso-session
# russetleaf), with the profiles of the AWS management account setup guide, Part 3.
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
  readonly REGIONS=(us-east-1 us-west-2)
  # A Region the RestrictRegions SCP denies
  readonly DENIED_REGION="eu-west-1"
  readonly SSO_ROLE_PATH="/aws-reserved/sso.amazonaws.com/"

  # Exit codes (any other non-zero code is that of a failed command)
  readonly ERR_USAGE=64  # Invalid option or missing argument
  readonly ERR_FAILED=65 # At least one test failed

  # Global variables
  no_color="false"
  verbose="false"
  profile="rl-policytest-admin"
  management_profile="rl-mgmt-admin"
  all_accounts="false"
  failures=0
}

########################################
# Parse script parameters
# Globals:
#   no_color, verbose, profile, management_profile, all_accounts (set)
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
      --all-accounts)
        all_accounts="true"
        ;;
      -n | --no-color)
        no_color="true"
        ;;
      --profile | --management-profile)
        if [[ $# -eq 0 || -z "$1" ]]; then
          die "${ERR_USAGE}" "${param} needs a value (see ${SCRIPT_NAME} --help)"
        fi
        if [[ "${param}" == "--profile" ]]; then
          profile="$1"
        else
          management_profile="$1"
        fi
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
Usage: ${SCRIPT_NAME} [-h|--help] [--profile PROFILE] [--management-profile PROFILE]
       [--all-accounts] [-n|--no-color] [-v|--verbose]

Tests the Organization's policies in one member account, read-only: the Region
restriction, the SCPs' denies (through the IAM policy simulator), the declarative
policy for EC2, the default VPCs, the AI services opt-out and the tag policy. In
russetleaf-onprem, the on-premises cluster's users are expected to be allowed.

Available options:
  -h|--help                     Display help
  --profile PROFILE             The member account's admin profile (default:
                                rl-policytest-admin)
  --management-profile PROFILE  The management account's profile, for the
                                effective policies (default: rl-mgmt-admin)
  --all-accounts                Check the AI services opt-out in every account,
                                the management account included, once the policy
                                is attached to the root
  -n|--no-color                 Turn off text colors (also off when NO_COLOR is
                                set, or the output is not a terminal)
  -v|--verbose                  Trace every command

Exit codes:
  0    Every test passed
  64   Invalid option or missing argument
  65   At least one test failed
  Any other non-zero code is that of the command that failed.
EOF
}

########################################
# Record one test's result
# Globals:
#   failures (set)
# Arguments:
#   $1 (required): What was tested
#   $2 (required): The expected value
#   $3 (required): The actual value
# Outputs:
#   Writes PASS or FAIL with the test to stdout
########################################
function check() {
  local name="$1" expected="$2" actual="$3"

  if [[ "${actual}" == "${expected}" ]]; then
    log_ok "PASS ${name}"
  else
    printf 'FAIL %s: expected "%s", got "%s"\n' "${name}" "${expected}" "${actual}"
    failures=$((failures + 1))
  fi
}

########################################
# Run the AWS CLI with text output
# Arguments:
#   $1 (required): Profile
#   $2 (required): Region
#   $@ (required): The aws command and its options
# Outputs:
#   Writes the command's output to stdout
########################################
function aws_in() {
  local in_profile="$1" region="$2"
  shift 2

  aws --profile "${in_profile}" --region "${region}" --output text "$@"
}

########################################
# Simulate one action for one role, with the account's SCPs. The request is in an
# allowed Region (aws:RequestedRegion), so RestrictRegions does not deny it and each
# deny comes from the SCP under test; the simulator does not say which SCP matched.
# Arguments:
#   $1 (required): Role ARN
#   $2 (required): Action
#   $3 (required): Resource ARN
# Outputs:
#   Writes "<EvalDecision> <AllowedByOrganizations>" to stdout
########################################
function simulate() {
  local role="$1" action="$2" resource="$3"

  aws_in "${profile}" us-east-1 iam simulate-principal-policy --policy-source-arn "${role}" \
    --action-names "${action}" --resource-arns "${resource}" \
    --context-entries "ContextKeyName=aws:RequestedRegion,ContextKeyValues=us-east-1,ContextKeyType=string" \
    --query 'EvaluationResults[0].[EvalDecision,OrganizationsDecisionDetail.AllowedByOrganizations]' |
    tr '\t' ' '
}

########################################
# Look up the account's Identity Center role for a permission set
# Arguments:
#   $1 (required): Permission set name (admin, read-only)
# Outputs:
#   Writes the role's ARN to stdout
########################################
function sso_role_arn() {
  aws_in "${profile}" us-east-1 iam list-roles --path-prefix "${SSO_ROLE_PATH}" \
    --query "Roles[?starts_with(RoleName, 'AWSReservedSSO_$1_')].Arn"
}

########################################
# The Region restriction: a request outside the allowed Regions is refused
# Globals:
#   failures (set, through check)
# Arguments:
#   None
########################################
function test_regions() {
  local output result="allowed"

  log_step "RestrictRegions"
  if output="$(aws_in "${profile}" "${DENIED_REGION}" ec2 describe-vpcs 2>&1)"; then
    result="allowed"
  elif [[ "${output}" == *UnauthorizedOperation* ]]; then
    result="UnauthorizedOperation"
  else
    result="other error: ${output}"
  fi
  check "ec2:DescribeVpcs in ${DENIED_REGION} is refused" "UnauthorizedOperation" "${result}"
}

########################################
# The SCPs' denies, through the IAM policy simulator
# Globals:
#   failures (set, through check)
# Arguments:
#   $1 (required): The account ID
#   $2 (required): The account name
########################################
function test_scps() {
  local account="$1" account_name="$2" admin read_only action cluster_expected="explicitDeny False"
  local user="arn:aws:iam::${account}:user/rl-policytest-simulated"
  local cluster_user="arn:aws:iam::${account}:user/rl-onprem-cluster/rl-policytest-simulated"
  local saml="arn:aws:iam::${account}:saml-provider/AWSSSO_simulated_DO_NOT_DELETE"

  log_step "SCPs, in the IAM policy simulator"
  admin="$(sso_role_arn admin)"
  read_only="$(sso_role_arn read-only)"
  if [[ -z "${admin}" || -z "${read_only}" ]]; then
    die 1 "the admin and read-only Identity Center roles were not found in ${profile}"
  fi

  # A control: an action no SCP denies is allowed, so the denies below are real
  check "Control: s3:ListAllMyBuckets by admin is allowed" "allowed True" \
    "$(simulate "${admin}" s3:ListAllMyBuckets "*")"
  # The on-premises cluster's users are excepted in russetleaf-onprem only
  if [[ "${account_name}" == "russetleaf-onprem" ]]; then
    cluster_expected="allowed True"
  fi
  for action in iam:CreateUser iam:CreateAccessKey; do
    check "DenyIAMUsers: ${action}" "explicitDeny False" "$(simulate "${admin}" "${action}" "${user}")"
    check "DenyIAMUsers: ${action} under /rl-onprem-cluster/ (excepted only in russetleaf-onprem)" \
      "${cluster_expected}" "$(simulate "${admin}" "${action}" "${cluster_user}")"
  done
  for action in iam:CreateLoginProfile iam:UpdateAccountPasswordPolicy; do
    check "DenyIAMUsers: ${action}" "explicitDeny False" "$(simulate "${admin}" "${action}" "*")"
  done
  for action in iam:DeleteSAMLProvider iam:UpdateSAMLProvider; do
    check "ProtectIdentityCenterSAML: ${action}" "explicitDeny False" "$(simulate "${admin}" "${action}" "${saml}")"
  done
  for action in organizations:LeaveOrganization account:CloseAccount; do
    check "DenyLeaveAndCloseAccount: ${action}" "explicitDeny False" "$(simulate "${admin}" "${action}" "*")"
  done
  for action in cloudtrail:StopLogging guardduty:DeleteDetector access-analyzer:DeleteAnalyzer; do
    check "ProtectSecurityServices: ${action} by read-only" "explicitDeny False" \
      "$(simulate "${read_only}" "${action}" "*")"
    check "ProtectSecurityServices: ${action} by admin (excepted)" "True" \
      "$(simulate "${admin}" "${action}" "*" | cut -d' ' -f2)"
  done
}

########################################
# The declarative policy for EC2 and the default VPCs, in each Region
# Globals:
#   failures (set, through check)
# Arguments:
#   None
########################################
function test_declarative() {
  local region

  for region in "${REGIONS[@]}"; do
    log_step "Declarative policy for EC2 in ${region}"
    check "VPC Block Public Access" "block-bidirectional allowed declarative-policy" \
      "$(aws_in "${profile}" "${region}" ec2 describe-vpc-block-public-access-options \
        --query 'VpcBlockPublicAccessOptions.[InternetGatewayBlockMode,ExclusionsAllowed,ManagedBy]' | tr '\t' ' ')"
    check "Instance metadata defaults" "required 2 enabled disabled declarative-policy enabled" \
      "$(aws_in "${profile}" "${region}" ec2 get-instance-metadata-defaults \
        --query 'AccountLevel.[HttpTokens,HttpPutResponseHopLimit,HttpEndpoint,InstanceMetadataTags,ManagedBy,HttpTokensEnforced]' |
        tr '\t' ' ')"
    check "Serial console access" "False declarative-policy" \
      "$(aws_in "${profile}" "${region}" ec2 get-serial-console-access-status \
        --query '[SerialConsoleAccessEnabled,ManagedBy]' | tr '\t' ' ')"
    check "Snapshot public access" "block-all-sharing declarative-policy" \
      "$(aws_in "${profile}" "${region}" ec2 get-snapshot-block-public-access-state \
        --query '[State,ManagedBy]' | tr '\t' ' ')"
    check "AMI public access" "block-new-sharing declarative-policy" \
      "$(aws_in "${profile}" "${region}" ec2 get-image-block-public-access-state \
        --query '[ImageBlockPublicAccessState,ManagedBy]' | tr '\t' ' ')"
    check "No default VPC" "0" \
      "$(aws_in "${profile}" "${region}" ec2 describe-vpcs --filters Name=is-default,Values=true \
        --query 'length(Vpcs)')"
  done
}

########################################
# The AI services opt-out in this account (or every account), and the tag policy
# Globals:
#   all_accounts (read)
#   failures (set, through check)
# Arguments:
#   $1 (required): The account ID
#   $2 (required): The account name
########################################
function test_management_policies() {
  local account="$1" account_name="$2" id name content accounts

  if [[ "${all_accounts}" == "true" ]]; then
    log_step "AI services opt-out policy, in every account"
    accounts="$(aws_in "${management_profile}" us-east-1 organizations list-accounts \
      --query 'Accounts[].[Id,Name]' | sort -k2)"
  else
    log_step "AI services opt-out policy"
    accounts="${account} ${account_name}"
  fi
  while read -r id name; do
    content="$(aws_in "${management_profile}" us-east-1 organizations describe-effective-policy \
      --policy-type AISERVICES_OPT_OUT_POLICY --target-id "${id}" --query 'EffectivePolicy.PolicyContent')"
    check "${name} opted out of every AI service" "optOut" \
      "$(jq -r '.services.default.opt_out_policy' <<<"${content}")"
  done <<<"${accounts}"

  log_step "Tag policy, effective in this account"
  content="$(aws_in "${management_profile}" us-east-1 organizations describe-effective-policy \
    --policy-type TAG_POLICY --target-id "${account}" --query 'EffectivePolicy.PolicyContent')"
  check "Tag keys" "Env ManagedBy Project Site" \
    "$(jq -r '[.tags[].tag_key] | sort | join(" ")' <<<"${content}")"
}

########################################
# Main function
# Arguments:
#   $@ (optional): Options passed to the script
########################################
function main() {
  local account account_name

  init_script
  # shellcheck source=../lib/common.sh
  source "${SCRIPT_DIR}/../lib/common.sh"
  install_traps
  parse_params "$@"
  init_colors "${no_color}"
  if [[ "${verbose}" == "true" ]]; then
    enable_trace
  fi

  account="$(aws_in "${profile}" us-east-1 sts get-caller-identity --query Account)"
  account_name="$(aws_in "${management_profile}" us-east-1 organizations describe-account \
    --account-id "${account}" --query Account.Name)"
  log_ok "Testing ${account_name}, through ${profile}."
  test_regions
  test_scps "${account}" "${account_name}"
  test_declarative
  test_management_policies "${account}" "${account_name}"

  if [[ ${failures} -gt 0 ]]; then
    die "${ERR_FAILED}" "${failures} test(s) failed"
  fi
  log_ok "Every test passed."
}

########################################
# Invoke main function
########################################
main "$@"
