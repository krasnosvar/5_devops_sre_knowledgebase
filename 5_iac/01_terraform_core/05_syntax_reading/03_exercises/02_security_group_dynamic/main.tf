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

variable "custom_rules" {
  type = list(object({
    port        = number
    protocol    = optional(string, "tcp")
    cidr_blocks = optional(list(string))
    desc        = optional(string)
  }))
  default = [
    { port = 443, desc = "HTTPS" },
    { port = 80,  desc = "HTTP redirect" },
    { port = 8080, protocol = "tcp", cidr_blocks = ["10.0.0.0/8"] }
  ]
}

locals {
  default_cidr = ["0.0.0.0/0"]
}

resource "aws_security_group" "alb" {
  name        = "app-alb-sg"
  description = "ALB ingress rules"

  dynamic "ingress" {
    for_each = var.custom_rules
    content {
      description = coalesce(ingress.value.desc, "port-${ingress.value.port}")
      from_port   = ingress.value.port
      to_port     = ingress.value.port
      protocol    = try(ingress.value.protocol, "tcp")
      cidr_blocks = coalesce(ingress.value.cidr_blocks, local.default_cidr)
    }
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}
