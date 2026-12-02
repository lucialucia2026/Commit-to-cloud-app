# Checks the container resources without touching AWS: every AWS call is mocked.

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
  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::111111111111:role/mock" }
  }
  mock_resource "aws_dynamodb_table" {
    defaults = { arn = "arn:aws:dynamodb:eu-west-2:111111111111:table/commit-to-cloud-containers" }
  }
  mock_resource "aws_ecr_repository" {
    defaults = { arn = "arn:aws:ecr:eu-west-2:111111111111:repository/commit-to-cloud/hello" }
  }
}

variables {
  github_org         = "octocat"
  github_user_id     = "583231"
  github_repo        = "commit-to-cloud-app"
  github_repo_id     = "1296269"
  terraform_role_arn = "arn:aws:iam::111111111111:role/TerraformDeployRole"
  with_eks           = true
}

run "the_container_app_has_its_own_items_table" {
  assert {
    condition     = aws_dynamodb_table.items.name == "commit-to-cloud-containers"
    error_message = "The container app must use the commit-to-cloud-containers table."
  }
}

run "the_ecs_task_role_and_the_eks_pod_role_can_only_use_that_table" {
  assert {
    condition = alltrue([for p in [aws_iam_role_policy.ecs_task.policy, aws_iam_role_policy.eks_pod[0].policy] :
    jsondecode(p).Statement[0].Resource == "arn:aws:dynamodb:eu-west-2:111111111111:table/commit-to-cloud-containers"])
    error_message = "The app roles must only use the containers table."
  }
}

run "the_github_role_only_deploys_from_main" {
  assert {
    condition     = jsondecode(module.github_containers_role.assume_role_policy).Statement[0].Condition.StringLike["token.actions.githubusercontent.com:sub"] == ["repo:octocat@583231/commit-to-cloud-app@1296269:ref:refs/heads/main"]
    error_message = "GitHubContainersRole must only trust the main branch."
  }
}

run "the_github_role_can_only_pass_the_three_ecs_roles" {
  assert {
    condition     = length(one([for s in jsondecode(aws_iam_role_policy.github_containers_role.policy).Statement : s.Resource if s.Sid == "PassOnlyTheEcsRoles"])) == 3
    error_message = "iam:PassRole must be limited to the three ECS roles."
  }
}
