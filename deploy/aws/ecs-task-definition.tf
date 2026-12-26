terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

variable "image_uri" {
  description = "Accessible, published IOSetu image URI. Pin a verified version tag."
  type        = string
}
variable "execution_role_arn" {
  description = "Existing ECS execution role with ECR pull, CloudWatch Logs, and license secret read permissions."
  type        = string
}
variable "task_role_arn" {
  description = "Existing least-privilege application task role ARN."
  type        = string
}
variable "license_secret_arn" {
  description = "Secrets Manager secret ARN with the license key in SecretString."
  type        = string
}
variable "cpu" {
  description = "Fargate CPU units; choose a valid memory pair for the selected value."
  type        = string
  default     = "2048"
}
variable "memory" {
  description = "Fargate memory in MiB; must be valid for cpu."
  type        = string
  default     = "4096"
}
variable "log_group_name" {
  description = "Name of an existing CloudWatch log group."
  type        = string
  default     = "/ecs/iosetu"
}

resource "aws_ecs_task_definition" "iosetu_api" {
  family                   = "iosetu-api"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = var.cpu
  memory                   = var.memory
  execution_role_arn       = var.execution_role_arn
  task_role_arn            = var.task_role_arn

  container_definitions = jsonencode([
    {
      name      = "iosetu-api"
      image     = var.image_uri
      essential = true
      portMappings = [
        {
          containerPort = 8080
          protocol      = "tcp"
        },
      ]
      environment = [
        {
          name  = "IOSETU_MODE"
          value = "api"
        },
        {
          name  = "IOSETU_PORT"
          value = "8080"
        },
      ]
      secrets = [
        {
          name      = "IOSETU_LICENSE_KEY"
          valueFrom = var.license_secret_arn
        },
      ]
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          awslogs-group         = var.log_group_name
          awslogs-region        = data.aws_region.current.name
          awslogs-stream-prefix = "iosetu"
        }
      }
    },
  ])
}

data "aws_region" "current" {}

output "task_definition_arn" {
  value = aws_ecs_task_definition.iosetu_api.arn
}
