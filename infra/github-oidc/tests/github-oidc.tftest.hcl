# Checks the trust policies without touching AWS: every AWS call is mocked.
# Run with: terraform test

mock_provider "aws" {
  override_data {
    target = data.aws_caller_identity.current
    values = { account_id = "111111111111" }
  }
  override_data {
    target = data.aws_partition.current
    values = { partition = "aws" }
  }
  override_data {
    target = data.aws_region.current
    values = { region = "eu-west-2" }
  }
}

variables {
  github_org         = "octocat"
  github_user_id     = "583231"
  github_repo        = "commit-to-cloud-app"
  github_repo_id     = "1296269"
  terraform_role_arn = "arn:aws:iam::111111111111:role/TerraformDeployRole"
}

run "roles_trust_the_repository_by_name_and_numeric_id" {
  assert {
    condition = alltrue([
      for sub in jsondecode(module.github_actions_role.assume_role_policy).Statement[0].Condition.StringLike["token.actions.githubusercontent.com:sub"] :
      startswith(sub, "repo:octocat@583231/commit-to-cloud-app@1296269:")
    ])
    error_message = "GitHubActionsRole must trust repo:OWNER@OWNER_ID/REPO@REPO_ID."
  }

  assert {
    condition = jsondecode(module.pull_request_role.assume_role_policy).Statement[0].Condition.StringLike["token.actions.githubusercontent.com:sub"] == [
      "repo:octocat@583231/commit-to-cloud-app@1296269:pull_request",
    ]
    error_message = "GitHubPullRequestRole must only trust pull requests."
  }
}

run "the_repository_id_must_be_set" {
  command = plan

  variables {
    github_repo_id = "REPLACE_WITH_YOUR_GITHUB_REPO_ID"
  }

  expect_failures = [var.github_repo_id]
}
