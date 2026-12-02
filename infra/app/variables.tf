variable "env_name" {
  description = "The environment to deploy: dev or prod."
  type        = string

  validation {
    condition     = contains(["dev", "prod"], var.env_name)
    error_message = "env_name must be dev or prod."
  }
}

variable "app_version" {
  description = "Shown by GET / so you can see which commit is deployed. The pipeline passes the commit SHA."
  type        = string
  default     = "local"
}

variable "run_id" {
  description = "The GitHub run ID. It goes in the TerraformDeployRole session name, so CloudTrail links every change to the run."
  type        = string
  default     = "local"
}

variable "terraform_role_arn" {
  description = "The role Terraform uses: TerraformDeployRole to deploy, TerraformPlanRole for a read-only plan."
  type        = string
}
