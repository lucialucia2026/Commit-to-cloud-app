# AWS CodeBuild-hosted GitHub Actions runner.
#
# When GitHub queues a job whose runs-on starts with codebuild-<project_name>-,
# GitHub calls a webhook and CodeBuild starts a fresh, single-use runner for that job.

locals {
  # Jobs triggered by anyone else, for example a stranger's pull request from a fork, never get a runner.
  dependabot_user_id   = "49699333"
  allowed_github_users = [var.github_user_id, local.dependabot_user_id]
}

resource "aws_cloudwatch_log_group" "runner" {
  #checkov:skip=CKV_AWS_158: Runner logs hold no secrets: GitHub masks them. CloudWatch Logs encrypts them at rest.
  name              = "/aws/codebuild/${var.project_name}"
  retention_in_days = 365
}

# The runner's own role is deliberately small: write logs and use the GitHub connection.
# Jobs still get their AWS permissions by assuming a role with OIDC, exactly as on GitHub-hosted runners.
resource "aws_iam_role" "runner" {
  name        = "codebuild-${var.project_name}-service-role"
  description = "Service role for the ${var.project_name} CodeBuild runner"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "codebuild.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}

resource "aws_iam_role_policy" "runner" {
  name = "RunnerLogsAndConnection"
  role = aws_iam_role.runner.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Sid = "WriteLogs", Effect = "Allow", Action = ["logs:CreateLogStream", "logs:PutLogEvents"], Resource = "${aws_cloudwatch_log_group.runner.arn}:*" },
      {
        Sid    = "UseTheGitHubConnection"
        Effect = "Allow"
        Action = [
          "codeconnections:GetConnection", "codeconnections:GetConnectionToken", "codeconnections:UseConnection",
          "codestar-connections:GetConnection", "codestar-connections:GetConnectionToken", "codestar-connections:UseConnection",
        ]
        Resource = var.connection_arn
      },
    ]
  })
}

resource "aws_codebuild_project" "runner" {
  #checkov:skip=CKV_AWS_316: Privileged mode is required to build container images with Docker on the runner.
  name          = var.project_name
  description   = "GitHub Actions runner for ${var.github_org}/${var.github_repo}"
  service_role  = aws_iam_role.runner.arn
  build_timeout = 60

  source {
    type     = "GITHUB"
    location = "https://github.com/${var.github_org}/${var.github_repo}"
    auth {
      type     = "CODECONNECTIONS"
      resource = var.connection_arn
    }
  }

  artifacts {
    type = "NO_ARTIFACTS"
  }

  environment {
    type         = "LINUX_CONTAINER"
    compute_type = "BUILD_GENERAL1_MEDIUM"
    image        = "aws/codebuild/amazonlinux-x86_64-standard:5.0"
    # Docker builds (optional container modules) need privileged mode.
    privileged_mode = true
  }

  logs_config {
    cloudwatch_logs {
      group_name = aws_cloudwatch_log_group.runner.name
    }
  }

  depends_on = [aws_iam_role_policy.runner]
}

# Start a runner when GitHub queues a workflow job for this project,
# but only if one of the allowed GitHub users triggered it.
resource "aws_codebuild_webhook" "runner" {
  project_name = aws_codebuild_project.runner.name

  filter_group {
    filter {
      type    = "EVENT"
      pattern = "WORKFLOW_JOB_QUEUED"
    }
    filter {
      type    = "ACTOR_ACCOUNT_ID"
      pattern = "^(${join("|", local.allowed_github_users)})$"
    }
  }
}

output "codebuild_project_name" {
  value = aws_codebuild_project.runner.name
}
