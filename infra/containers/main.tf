# Everything the optional container modules need: an ECR repository, a DynamoDB table for the app,
# the roles ECS Express Mode uses, an EKS Pod Identity role, and a GitHub role that can push images and deploy.

data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}
data "aws_region" "current" {}

locals {
  account   = data.aws_caller_identity.current.account_id
  partition = data.aws_partition.current.partition
  region    = data.aws_region.current.region

  # The workflows pass this name to the container.
  table_name = "commit-to-cloud-containers"
  # The Kubernetes service account in k8s/serviceaccount.yaml. Pods that use it get the table permissions.
  eks_service_account = "commit-to-cloud"
}

resource "aws_ecr_repository" "hello" {
  #checkov:skip=CKV_AWS_136: ECR encrypts images at rest with AES-256. A customer managed KMS key is out of scope.
  name                 = "commit-to-cloud/hello"
  image_tag_mutability = "IMMUTABLE"
  force_delete         = true

  image_scanning_configuration {
    scan_on_push = true
  }
}

# The same app as the serverless version, so it needs a table for its items.
resource "aws_dynamodb_table" "items" {
  #checkov:skip=CKV_AWS_119: DynamoDB encrypts every table at rest. A customer managed KMS key is out of scope for the workshop.
  name         = local.table_name
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "id"

  attribute {
    name = "id"
    type = "S"
  }

  point_in_time_recovery {
    enabled = true
  }
}

locals {
  # What the app in the container calls: Scan and PutItem on its table.
  use_items_table = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Sid = "UseItemsTable", Effect = "Allow", Action = ["dynamodb:Scan", "dynamodb:PutItem"], Resource = aws_dynamodb_table.items.arn }]
  })
}

# Used by the ECS agent to pull the image and write logs.
resource "aws_iam_role" "ecs_execution" {
  name = "CommitToCloudEcsExecutionRole"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "ecs-tasks.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}

resource "aws_iam_role_policy_attachment" "ecs_execution" {
  role       = aws_iam_role.ecs_execution.name
  policy_arn = "arn:${local.partition}:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

# Used by the app in the container: its table, nothing else. No access keys:
# ECS gives the container short-lived credentials for this role.
resource "aws_iam_role" "ecs_task" {
  name = "CommitToCloudEcsTaskRole"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "ecs-tasks.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}

resource "aws_iam_role_policy" "ecs_task" {
  name   = "UseItemsTable"
  role   = aws_iam_role.ecs_task.name
  policy = local.use_items_table
}

# Used by ECS Express Mode to create the load balancer, target groups and scaling for you.
resource "aws_iam_role" "ecs_infrastructure" {
  name = "CommitToCloudEcsInfrastructureRole"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "ecs.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}

resource "aws_iam_role_policy_attachment" "ecs_infrastructure" {
  role       = aws_iam_role.ecs_infrastructure.name
  policy_arn = "arn:${local.partition}:iam::aws:policy/service-role/AmazonECSInfrastructureRoleforExpressGatewayServices"
}

# The role the container workflows assume. Main branch only.
module "github_containers_role" {
  source            = "../modules/github-oidc-role"
  name              = "GitHubContainersRole"
  description       = "Builds and deploys containers from ${var.github_org}/${var.github_repo}"
  oidc_provider_arn = "arn:${local.partition}:iam::${local.account}:oidc-provider/token.actions.githubusercontent.com"
  github            = { org = var.github_org, user_id = var.github_user_id, repo = var.github_repo, repo_id = var.github_repo_id }
  subjects          = ["ref:refs/heads/main"]
}

resource "aws_iam_role_policy" "github_containers_role" {
  #checkov:skip=CKV_AWS_290: ecr:GetAuthorizationToken and the ECS Express Mode APIs don't support resource-level permissions. iam:PassRole is limited to the three ECS roles.
  #checkov:skip=CKV_AWS_355: Same reason as CKV_AWS_290: only those actions use "*".
  name = "BuildAndDeployContainers"
  role = module.github_containers_role.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat([
      # ecr:GetAuthorizationToken and the ECS Express Mode APIs don't support resource-level permissions.
      { Sid = "LogInToEcr", Effect = "Allow", Action = "ecr:GetAuthorizationToken", Resource = "*" },
      {
        Sid    = "PushAndPullTheImage"
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability", "ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer",
          "ecr:CompleteLayerUpload", "ecr:InitiateLayerUpload", "ecr:PutImage", "ecr:UploadLayerPart",
        ]
        Resource = aws_ecr_repository.hello.arn
      },
      {
        Sid    = "DeployEcsExpress"
        Effect = "Allow"
        Action = [
          "ecs:CreateCluster", "ecs:DescribeClusters", "ecs:RegisterTaskDefinition",
          "ecs:CreateExpressGatewayService", "ecs:UpdateExpressGatewayService", "ecs:DescribeExpressGatewayService",
          "ecs:DescribeServices", "ecs:ListServiceDeployments", "ecs:DescribeServiceDeployments",
          "ecs:TagResource", "ecs:UntagResource",
        ]
        Resource = "*"
      },
      {
        Sid      = "PassOnlyTheEcsRoles"
        Effect   = "Allow"
        Action   = "iam:PassRole"
        Resource = [aws_iam_role.ecs_execution.arn, aws_iam_role.ecs_infrastructure.arn, aws_iam_role.ecs_task.arn]
      },
      ], var.with_eks ? [
      { Sid = "ReadEksCluster", Effect = "Allow", Action = "eks:DescribeCluster", Resource = "arn:${local.partition}:eks:${local.region}:${local.account}:cluster/${var.eks_cluster_name}" },
    ] : [])
  })
}

# EKS access entry: Kubernetes permissions for the GitHub role, limited to the "default" namespace.
resource "aws_eks_access_entry" "github" {
  count         = var.with_eks ? 1 : 0
  cluster_name  = var.eks_cluster_name
  principal_arn = module.github_containers_role.arn
  type          = "STANDARD"
}

resource "aws_eks_access_policy_association" "github" {
  count         = var.with_eks ? 1 : 0
  cluster_name  = var.eks_cluster_name
  principal_arn = aws_eks_access_entry.github[0].principal_arn
  policy_arn    = "arn:${local.partition}:eks::aws:cluster-access-policy/AmazonEKSEditPolicy"

  access_scope {
    type       = "namespace"
    namespaces = ["default"]
  }
}

# EKS Pod Identity: pods that run as the commit-to-cloud service account get short-lived
# credentials for this role. Again no access keys, and only this table.
resource "aws_iam_role" "eks_pod" {
  count = var.with_eks ? 1 : 0
  name  = "CommitToCloudEksPodRole"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "pods.eks.amazonaws.com" }, Action = ["sts:AssumeRole", "sts:TagSession"] }]
  })
}

resource "aws_iam_role_policy" "eks_pod" {
  count  = var.with_eks ? 1 : 0
  name   = "UseItemsTable"
  role   = aws_iam_role.eks_pod[0].name
  policy = local.use_items_table
}

resource "aws_eks_pod_identity_association" "app" {
  count           = var.with_eks ? 1 : 0
  cluster_name    = var.eks_cluster_name
  namespace       = "default"
  service_account = local.eks_service_account
  role_arn        = aws_iam_role.eks_pod[0].arn
}

output "github_containers_role_arn" {
  value = module.github_containers_role.arn
}

output "ecr_repository_uri" {
  value = aws_ecr_repository.hello.repository_url
}

output "ecs_execution_role_arn" {
  value = aws_iam_role.ecs_execution.arn
}

output "ecs_infrastructure_role_arn" {
  value = aws_iam_role.ecs_infrastructure.arn
}

output "ecs_task_role_arn" {
  value = aws_iam_role.ecs_task.arn
}

output "containers_table_name" {
  value = aws_dynamodb_table.items.name
}
