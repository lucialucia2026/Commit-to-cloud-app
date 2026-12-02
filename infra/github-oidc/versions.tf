terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.74"
    }
  }

  # State lives in the workshop's state bucket. terraform init adds the bucket name.
  backend "s3" {
    key          = "github-oidc/terraform.tfstate"
    use_lockfile = true
    encrypt      = true
  }
}

# Terraform makes its changes as TerraformDeployRole, never with your own credentials.
provider "aws" {
  assume_role {
    role_arn     = var.terraform_role_arn
    session_name = "terraform-github-oidc"
  }

  default_tags {
    tags = { Project = "commit-to-cloud" }
  }
}
