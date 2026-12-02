variable "github_org" {
  description = "Your GitHub user, e.g. octocat."
  type        = string
}

variable "github_repo" {
  description = "Your repository name, e.g. commit-to-cloud-app."
  type        = string
}

variable "github_user_id" {
  description = "The numeric ID of your GitHub user. Only jobs you trigger get a runner."
  type        = string

  validation {
    condition     = can(regex("^[0-9]+$", var.github_user_id))
    error_message = "Set github_user_id in infra/settings.tfvars to a numeric GitHub ID (see \"Create your repository\")."
  }
}

variable "github_repo_id" {
  description = "The numeric ID of your repository. Not used by the runner: declared so settings.tfvars applies cleanly."
  type        = string
  default     = null
}

variable "connection_arn" {
  description = "ARN of the GitHub connection you created in the console (AWS CodeConnections)."
  type        = string
}

variable "terraform_role_arn" {
  description = "The role Terraform uses to make changes (TerraformDeployRole)."
  type        = string
}

variable "project_name" {
  description = "Name of the runner project. Your workflows use it in runs-on."
  type        = string
  default     = "commit-to-cloud-runner"
}
