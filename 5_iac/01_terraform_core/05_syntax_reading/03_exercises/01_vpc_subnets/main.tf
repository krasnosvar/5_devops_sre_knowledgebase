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

variable "vpc_cidr" {
  type    = string
  default = "10.100.0.0/16"
}

variable "azs" {
  type    = list(string)
  default = ["eu-central-1a", "eu-central-1b", "eu-central-1c"]
}

locals {
  az_subnets = {
    for idx, az in var.azs : az => {
      public_cidr  = cidrsubnet(var.vpc_cidr, 8, idx + 1)
      private_cidr = cidrsubnet(var.vpc_cidr, 8, idx + 11)
    }
  }
}

resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_hostnames = true
  tags = {
    Name = "eks-vpc"
  }
}

resource "aws_subnet" "private" {
  for_each          = local.az_subnets
  vpc_id            = aws_vpc.main.id
  cidr_block        = each.value.private_cidr
  availability_zone = each.key

  tags = merge(
    {
      Name                                        = "private-${each.key}"
      "kubernetes.io/role/internal-elb"           = "1"
      "karpenter.sh/discovery"                    = "eks-cluster"
    }
  )
}

output "private_subnet_ids" {
  value = { for k, s in aws_subnet.private : k => s.cidr_block }
}
