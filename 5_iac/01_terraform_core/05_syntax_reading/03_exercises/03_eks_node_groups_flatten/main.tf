terraform {
  required_version = ">= 1.5.0"
}

variable "node_pools" {
  type = map(object({
    instance_types = list(string)
    zones          = list(string)
    min_size       = number
    max_size       = number
    labels         = map(string)
  }))
  default = {
    general = {
      instance_types = ["m6i.large"]
      zones          = ["eu-central-1a", "eu-central-1b"]
      min_size       = 1
      max_size       = 5
      labels         = { work = "general" }
    }
    compute = {
      instance_types = ["c6i.xlarge"]
      zones          = ["eu-central-1a"]
      min_size       = 0
      max_size       = 10
      labels         = { work = "high-cpu" }
    }
  }
}

locals {
  pool_zone_pairs = flatten([
    for pool_name, pool in var.node_pools : [
      for zone in pool.zones : {
        id             = "${pool_name}-${zone}"
        pool_name      = pool_name
        zone           = zone
        instance_types = pool.instance_types
        min_size       = pool.min_size
        max_size       = pool.max_size
        labels         = merge(pool.labels, { "topology.kubernetes.io/zone" = zone })
      }
    ]
  ])

  node_groups = {
    for item in local.pool_zone_pairs : item.id => item
  }
}

output "node_group_keys" {
  value = keys(local.node_groups)
}

output "total_node_groups" {
  value = length(local.node_groups)
}
