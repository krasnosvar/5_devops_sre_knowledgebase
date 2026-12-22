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

variable "cluster_name" {
  type    = string
  default = "prod-eks-01"

  validation {
    condition     = can(regex("^(dev|stage|prod)-eks-[0-9]{2}$", var.cluster_name))
    error_message = "Cluster name must match pattern: <env>-eks-<two-digits>."
  }
}

variable "environment" {
  type    = string
  default = "prod"
}

variable "enable_rotation" {
  type    = bool
  default = true
}

resource "aws_kms_key" "cluster" {
  description             = "EKS secret encryption key for ${var.cluster_name}"
  deletion_window_in_days = 30
  enable_key_rotation     = var.enable_rotation

  lifecycle {
    prevent_destroy = true
    ignore_changes  = [tags]

    precondition {
      condition     = var.environment == "prod" ? var.enable_rotation : true
      error_message = "Key rotation must be enabled in production."
    }

    postcondition {
      condition     = self.key_id != ""
      error_message = "Key ID must be populated after creation."
    }
  }
}

moved {
  from = aws_kms_key.secrets
  to   = aws_kms_key.cluster
}

import {
  to = aws_kms_key.cluster
  id = "12345678-1234-1234-1234-123456789012"
}
