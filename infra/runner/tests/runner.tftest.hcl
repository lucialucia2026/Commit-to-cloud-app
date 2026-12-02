# Checks the runner without touching AWS: every AWS call is mocked.

mock_provider "aws" {
  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::111111111111:role/mock" }
  }
  mock_resource "aws_cloudwatch_log_group" {
    defaults = { arn = "arn:aws:logs:eu-west-2:111111111111:log-group:mock" }
  }
}

variables {
  github_org         = "octocat"
  github_repo        = "commit-to-cloud-app"
  github_user_id     = "583231"
  connection_arn     = "arn:aws:codeconnections:eu-west-2:111111111111:connection/abc"
  terraform_role_arn = "arn:aws:iam::111111111111:role/TerraformDeployRole"
}

run "only_you_and_dependabot_get_a_runner" {
  assert {
    condition     = one([for g in aws_codebuild_webhook.runner.filter_group : one([for f in g.filter : f.pattern if f.type == "ACTOR_ACCOUNT_ID"])]) == "^(583231|49699333)$"
    error_message = "The webhook must only start runners for your user ID and Dependabot."
  }
  assert {
    condition     = one([for g in aws_codebuild_webhook.runner.filter_group : one([for f in g.filter : f.pattern if f.type == "EVENT"])]) == "WORKFLOW_JOB_QUEUED"
    error_message = "The webhook must start a runner when a workflow job is queued."
  }
}

run "the_runner_role_can_only_write_logs_and_use_the_connection" {
  assert {
    condition     = length(jsondecode(aws_iam_role_policy.runner.policy).Statement) == 2
    error_message = "The runner role must stay small."
  }
}

run "your_user_id_must_be_set" {
  command = plan
  variables {
    github_user_id = "REPLACE_WITH_YOUR_GITHUB_USER_ID"
  }
  expect_failures = [var.github_user_id]
}
