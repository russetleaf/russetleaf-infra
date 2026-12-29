# The rollout of GuardDuty protection plans through Policy Staging, checked on the
# project's own policy file (envs/security), with no provider and no credentials

variables {
  target_policy = file("../../envs/security/policies/guardduty-protection-plans.json")
}

run "rds_protection_staged" {
  command = plan

  variables {
    staged_plans = ["rds_login_events"]
  }

  assert {
    condition = alltrue([
      for region in ["us-east-1", "us-west-2"] :
      jsondecode(output.root_content).guardduty.enablement[region].rds_login_events.status["@@assign"] == "disabled"
    ])
    error_message = "While RDS Protection is staged, the root's policy must keep it disabled in both Regions."
  }

  assert {
    condition = alltrue([
      for region in ["us-east-1", "us-west-2"] :
      jsondecode(output.staging_content).guardduty.enablement[region].rds_login_events.status["@@assign"] == "enabled"
    ])
    error_message = "While RDS Protection is staged, the Policy Staging policy must enable it in both Regions."
  }

  assert {
    condition = alltrue([
      for region in ["us-east-1", "us-west-2"] : alltrue([
        for plan in ["foundational", "s3_data_events"] :
        jsondecode(output.root_content).guardduty.enablement[region][plan].status["@@assign"] == "enabled"
      ])
    ])
    error_message = "Foundational detection and S3 Protection must stay enabled on the root while another plan is staged."
  }

  assert {
    condition = alltrue([
      for region in ["us-east-1", "us-west-2"] : alltrue([
        for plan in ["eks_audit_logs", "ebs_malware_protection", "lambda_network_logs", "runtime_monitoring", "ai_protection"] :
        jsondecode(output.root_content).guardduty.enablement[region][plan].status["@@assign"] == "disabled" &&
        jsondecode(output.staging_content).guardduty.enablement[region][plan].status["@@assign"] == "disabled"
      ])
    ])
    error_message = "Every plan no decision has turned on must stay disabled in both policies."
  }

  assert {
    condition     = join(",", keys(jsondecode(output.root_content).guardduty.enablement)) == "us-east-1,us-west-2"
    error_message = "The policy must have Region blocks for us-east-1 and us-west-2 only, and no default block."
  }
}

run "rds_protection_rolled_out" {
  command = plan

  variables {
    staged_plans = []
  }

  assert {
    condition = alltrue([
      for region in ["us-east-1", "us-west-2"] :
      jsondecode(output.root_content).guardduty.enablement[region].rds_login_events.status["@@assign"] == "enabled"
    ])
    error_message = "Once rolled out, the root's policy must enable RDS Protection in both Regions."
  }

  assert {
    condition     = output.staging_content == null
    error_message = "With nothing staged, there is no Policy Staging policy."
  }
}

run "staging_a_disabled_plan_is_refused" {
  command = plan

  variables {
    staged_plans = ["lambda_network_logs"]
  }

  expect_failures = [output.root_content]
}

run "staging_foundational_is_refused" {
  command = plan

  variables {
    staged_plans = ["foundational"]
  }

  expect_failures = [var.staged_plans]
}

run "root_enabled_plans_listed" {
  command = plan

  variables {
    staged_plans = ["rds_login_events"]
  }

  assert {
    condition     = join(",", output.root_enabled_plans) == "foundational,s3_data_events"
    error_message = "While RDS Protection is staged, the root enables foundational detection and S3 Protection only."
  }
}
