terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

variable "load_balancer_arn" {
  description = "ARN of an existing Application Load Balancer."
  type        = string
}

variable "target_group_arn" {
  description = "ARN of an existing target group that routes to IOSetu on port 8080."
  type        = string
}

variable "certificate_arn" {
  description = "ARN of an ACM certificate in the same AWS region as the load balancer."
  type        = string
}

variable "ssl_policy" {
  description = "ALB TLS security policy. Select a policy approved for your organization."
  type        = string
  default     = "ELBSecurityPolicy-TLS13-1-2-2021-06"
}

resource "aws_lb_listener" "iosetu_https" {
  load_balancer_arn = var.load_balancer_arn
  port              = 443
  protocol          = "HTTPS"
  certificate_arn   = var.certificate_arn
  ssl_policy        = var.ssl_policy

  default_action {
    type             = "forward"
    target_group_arn = var.target_group_arn
  }
}

output "https_listener_arn" {
  value = aws_lb_listener.iosetu_https.arn
}
