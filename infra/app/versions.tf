terraform {
  required_version = ">= 1.11"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.74"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.8"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.9"
    }
  }

  # One state file per environment: terraform init -backend-config=env/dev.s3.tfbackend
  # terraform init also adds the bucket name.
  backend "s3" {
    use_lockfile = true
    encrypt      = true
  }
}

# Terraform makes its changes as TerraformDeployRole (or reads as TerraformPlanRole for pull requests).
provider "aws" {
  assume_role {
    role_arn     = var.terraform_role_arn
    session_name = "terraform-${var.env_name}-${var.run_id}"
  }

  default_tags {
    tags = { Project = "commit-to-cloud", Environment = var.env_name }
  }
}
