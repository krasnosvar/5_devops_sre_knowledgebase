terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region                      = "eu-central-1"
  skip_credentials_validation = true
  skip_requesting_account_id  = true
}

variable "environment" {
  type    = string
  default = "staging"
  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "Environment must be one of: dev, staging, prod."
  }
}

variable "ingress_ports" {
  type = list(object({
    port        = number
    description = string
  }))
  default = [
    { port = 80,  description = "HTTP" },
    { port = 443, description = "HTTPS" }
  ]
}

resource "aws_security_group" "alb" {
  name        = "${var.environment}-alb-sg"
  description = "Application load balancer security group"

  dynamic "ingress" {
    for_each = var.ingress_ports
    iterator = rule
    content {
      description = rule.value.description
      from_port   = rule.value.port
      to_port     = rule.value.port
      protocol    = "tcp"
      cidr_blocks = ["0.0.0.0/0"]
    }
  }

  lifecycle {
    create_before_destroy = true
    ignore_changes        = [tags]
    precondition {
      condition     = length(var.ingress_ports) > 0
      error_message = "At least one ingress port must be configured."
    }
  }
}

moved {
  from = aws_security_group.legacy_alb
  to   = aws_security_group.alb
}

import {
  to = aws_security_group.alb
  id = "sg-0123456789abcdef0"
}
