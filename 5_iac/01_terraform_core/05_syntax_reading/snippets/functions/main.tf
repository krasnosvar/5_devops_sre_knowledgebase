terraform {
  required_version = ">= 1.5.0"
}

locals {
  # merge: right overwrites left
  tags = merge(
    { Environment = "dev", ManagedBy = "terraform" },
    { Environment = "prod", CostCenter = "billing" }
  )

  # lookup: safe map access with fallback
  instance_types = { dev = "t3.small", prod = "m6i.large" }
  selected_type  = lookup(local.instance_types, "staging", "t3.medium")

  # flatten: nested lists into 1D list
  raw_subnets = [["subnet-1a", "subnet-1b"], ["subnet-2a"]]
  all_subnets = flatten(local.raw_subnets)

  # zipmap: pair keys list with values list
  keys   = ["eu-central-1a", "eu-central-1b"]
  cidrs  = ["10.0.1.0/24", "10.0.2.0/24"]
  az_map = zipmap(local.keys, local.cidrs)

  # try vs coalesce
  raw_input       = "not_a_number"
  port            = try(tonumber(local.raw_input), 8080)
  active_endpoint = coalesce("", null, "https://api.internal", "https://backup.internal")

  # cidrsubnet: prefix calculation
  base_cidr = "10.0.0.0/16"
  subnets = {
    web = cidrsubnet(local.base_cidr, 8, 1) # 10.0.1.0/24
    app = cidrsubnet(local.base_cidr, 8, 2) # 10.0.2.0/24
    db  = cidrsubnet(local.base_cidr, 8, 3) # 10.0.3.0/24
  }

  # for expressions
  raw_servers = {
    web1 = { role = "web", ip = "10.0.1.10", active = true }
    web2 = { role = "web", ip = "10.0.1.11", active = false }
    db1  = { role = "db",  ip = "10.0.2.10", active = true }
  }
  active_ips = [for s in local.raw_servers : s.ip if s.active]
  grouped_by_role = {
    for k, s in local.raw_servers : s.role => k...
  }
}

output "tags" {
  value = local.tags
}

output "selected_type" {
  value = local.selected_type
}

output "all_subnets" {
  value = local.all_subnets
}

output "az_map" {
  value = local.az_map
}

output "port" {
  value = local.port
}

output "active_endpoint" {
  value = local.active_endpoint
}

output "subnets" {
  value = local.subnets
}

output "active_ips" {
  value = local.active_ips
}

output "grouped_by_role" {
  value = local.grouped_by_role
}
