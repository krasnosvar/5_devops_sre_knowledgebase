terraform {
  required_version = ">= 1.5.0"
}

variable "cluster_name" {
  type    = string
  default = "prod-eks"
}

variable "api_server" {
  type    = string
  default = "https://123456.gr7.eu-central-1.eks.amazonaws.com"
}

variable "ca_cert" {
  type    = string
  default = "LS0tLS1CRUdJTiBDRVJUSUZJQ0FURS0tLS0tCg=="
}

variable "extra_labels" {
  type    = map(string)
  default = {
    role = "ingress"
    tier = "infra"
  }
}

variable "enable_gpu" {
  type    = bool
  default = false
}

locals {
  user_data = templatefile("${path.module}/template.sh.tftpl", {
    cluster_name = var.cluster_name
    api_endpoint = var.api_server
    b64_ca       = var.ca_cert
    node_labels  = var.extra_labels
    enable_gpu   = var.enable_gpu
  })
}

output "rendered_user_data" {
  value = local.user_data
}
