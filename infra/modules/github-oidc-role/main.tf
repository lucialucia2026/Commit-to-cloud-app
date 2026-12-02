# An IAM role that GitHub Actions in ONE repository can assume with its OIDC token.
# No access keys anywhere: the job swaps a short-lived, signed token for one-hour credentials.

variable "name" {
  description = "Name of the IAM role, e.g. GitHubActionsRole."
  type        = string
}

variable "description" {
  description = "Description of the IAM role."
  type        = string
}

variable "oidc_provider_arn" {
  description = "ARN of the GitHub OIDC provider in this account."
  type        = string
}

variable "github" {
  description = "Your GitHub user and repository, with their numeric IDs (from settings.tfvars)."
  type = object({
    org     = string
    user_id = string
    repo    = string
    repo_id = string
  })
}

variable "subjects" {
  description = "What comes after the repository in the token's sub claim, e.g. \"*\", \"ref:refs/heads/main\", \"pull_request\" or \"environment:prod\"."
  type        = list(string)
}

locals {
  # The repository part of the sub claim: OWNER@OWNER_ID/REPO@REPO_ID.
  # GitHub puts the numeric IDs in the sub claim of every repository created or renamed after July 15, 2026.
  # The IDs never change, so this trust can't be taken over by someone who later creates a repository with the same name.
  repo = "${var.github.org}@${var.github.user_id}/${var.github.repo}@${var.github.repo_id}"
}

resource "aws_iam_role" "this" {
  name                 = var.name
  description          = var.description
  max_session_duration = 3600

  # The trust policy: which tokens can assume this role.
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = var.oidc_provider_arn }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = { "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com" }
        StringLike   = { "token.actions.githubusercontent.com:sub" = [for s in var.subjects : "repo:${local.repo}:${s}"] }
      }
    }]
  })
}

output "arn" {
  value = aws_iam_role.this.arn
}

output "name" {
  value = aws_iam_role.this.name
}

output "assume_role_policy" {
  description = "The trust policy, so tests can check it."
  value       = aws_iam_role.this.assume_role_policy
}
