# The GuardDuty protection plans, rolled out through the Policy Staging OU (Phase 1
# step 2.0 spec, "Policy rollout"; Phase 1 step 2.1b spec, decision 4). A plan newly
# enabled in the target policy is first listed in staged_plans: the policy on the root
# keeps it disabled, and a second policy, attached to Policy Staging only, enables it
# there, since a policy attached to an OU overrides an @@assign inherited from the root.
# Once the Policy Staging accounts show the plan as policy-managed, the plan leaves
# staged_plans, the root policy enables it everywhere, and the staging policy goes.

locals {
  target     = jsondecode(var.target_policy)
  enablement = local.target.guardduty.enablement

  # The root's policy: the target, with each staged plan disabled in every Region block
  live = {
    guardduty = {
      enablement = {
        for region, plans in local.enablement : region => {
          for plan, settings in plans : plan => (
            contains(var.staged_plans, plan)
            ? merge(settings, { status = { "@@assign" = "disabled" } })
            : settings
          )
        }
      }
    }
  }

  # A staged plan must be in every Region block and enabled there, or staging it means nothing
  staged_plans_valid = alltrue([
    for pair in setproduct(var.staged_plans, keys(local.enablement)) :
    try(local.enablement[pair[1]][pair[0]].status["@@assign"], "") == "enabled"
  ])
}
