variable "github_org" {
  description = "Your GitHub user, e.g. octocat."
  type        = string
}

variable "github_user_id" {
  description = "The numeric ID of your GitHub user."
  type        = string

  validation {
    condition     = can(regex("^[0-9]+$", var.github_user_id))
    error_message = "Set github_user_id in infra/settings.tfvars to a numeric GitHub ID (see \"Create your repository\")."
  }
}

variable "github_repo" {
  description = "Your repository name, e.g. commit-to-cloud-app."
  type        = string
}

variable "github_repo_id" {
  description = "The numeric ID of your repository."
  type        = string

  validation {
    condition     = can(regex("^[0-9]+$", var.github_repo_id))
    error_message = "Set github_repo_id in infra/settings.tfvars to a numeric GitHub ID (see \"Create your repository\")."
  }
}

variable "terraform_role_arn" {
  description = "The role Terraform uses to make changes (TerraformDeployRole)."
  type        = string
}

variable "with_eks" {
  description = "Also give GitHub and the app access to the EKS Auto Mode cluster (Option 2)."
  type        = bool
  default     = false
}

variable "eks_cluster_name" {
  description = "Name of the pre-provisioned EKS Auto Mode cluster."
  type        = string
  default     = "commit-to-cloud-eks"
}
