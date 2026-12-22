# Упражнения — Чтение синтаксиса Terraform и OpenTofu

Каждое упражнение содержит реалистичный конфигурационный файл без
комментариев. Ваша задача — проанализировать HCL-код и ответить на
вопросы так, как если бы вам демонстрировали экран на собеседовании.

---

## 01 — VPC, подсети и cidrsubnet (`01_vpc_subnets/main.tf`)

Откройте [`01_vpc_subnets/main.tf`](./01_vpc_subnets/main.tf):

```hcl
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
      Name                              = "private-${each.key}"
      "kubernetes.io/role/internal-elb" = "1"
      "karpenter.sh/discovery"          = "eks-cluster"
    }
  )
}

output "private_subnet_ids" {
  value = { for k, s in aws_subnet.private : k => s.cidr_block }
}
```

**Вопросы для проверки:**
1. Какие конкретно CIDR-диапазоны будут рассчитаны для `public_cidr`
   и `private_cidr` в каждой из трех зон доступности?
2. Почему в ресурсе `aws_subnet.private` используется `for_each =
   local.az_subnets`, а не `count = length(var.azs)`? Что произошло бы
   в state, если бы мы удалили `"eu-central-1a"` из середины списка при
   использовании `count`?
3. Что будет содержать выходная переменная `output "private_subnet_ids"`
   после выполнения `terraform apply`?

---

## 02 — Динамические блоки и coalesce (`02_security_group_dynamic/main.tf`)

Откройте [`02_security_group_dynamic/main.tf`](./02_security_group_dynamic/main.tf):

```hcl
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
```

**Вопросы для проверки:**
1. Сколько правил `ingress` будет сгенерировано внутри Security Group?
2. Какое значение `description` получит правило для порта 8080?
   Как сработает функция `coalesce` в этом случае?
3. Какое значение `cidr_blocks` будет назначено для портов 443 и 80?
4. Чем в строке `protocol = try(ingress.value.protocol, "tcp")` функция
   `try` концептуально отличается от `coalesce`?

---

## 03 — Вложенные циклы и flatten (`03_eks_node_groups_flatten/main.tf`)

Откройте [`03_eks_node_groups_flatten/main.tf`](./03_eks_node_groups_flatten/main.tf):

```hcl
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
```

**Вопросы для проверки:**
1. Какую структуру возвращает внешний список без функции `flatten`?
   Зачем здесь необходим `flatten`?
2. Какие ключи будут содержаться в словаре `local.node_groups`?
   Чему равно значение `total_node_groups`?
3. Какое значение лейбла `topology.kubernetes.io/zone` получит группа
   `general-eu-central-1b`? Как сработала функция `merge`?

---

## 04 — Валидация, lifecycle, moved и import

Откройте [`04_variables_lifecycle_moved/main.tf`](./04_variables_lifecycle_moved/main.tf):

```hcl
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
```

**Вопросы для проверки:**
1. Пройдёт ли валидацию имя кластера `test-eks-1`? А `stage-eks-05`?
   Зачем в `validation` используется функция `can()`?
2. Что произойдёт, если запустить `terraform destroy` для этой
   конфигурации? Как поведёт себя `prevent_destroy`?
3. В чём разница между `precondition` и `postcondition` в блоке
   `lifecycle`? Почему ключевое слово `self` доступно только в
   `postcondition`?
4. Что произойдёт при выполнении `terraform plan` благодаря блоку
   `moved`? Будет ли пересоздан KMS-ключ в AWS?
5. Для чего нужен блок `import` (появившийся в Terraform 1.5+)?

---

## 05 — Шаблонизация user_data (`05_user_data_template/`)

Откройте [`05_user_data_template/main.tf`](./05_user_data_template/main.tf)
и [`template.sh.tftpl`](./05_user_data_template/template.sh.tftpl):

```bash
#!/bin/bash
set -o errexit
set -o nounset
set -o pipefail

CLUSTER_NAME="${cluster_name}"
API_SERVER="${api_endpoint}"
B64_CA="${b64_ca}"

NODE_LABELS=""
%{ for k, v in node_labels ~}
NODE_LABELS="$${NODE_LABELS}${k}=${v},"
%{ endfor ~}
NODE_LABELS="$${NODE_LABELS%,}"

%{ if enable_gpu ~}
/usr/bin/nvidia-smi
%{ endif ~}

/etc/eks/bootstrap.sh "$${CLUSTER_NAME}" \
  --b64-cluster-ca "$${B64_CA}" \
  --apiserver-endpoint "$${API_SERVER}" \
  --kubelet-extra-args "--node-labels=$${NODE_LABELS}"
```

**Вопросы для проверки:**
1. Почему в Bash-скрипте переменные Bash экранированы как
   `$${CLUSTER_NAME}`, а переменные Terraform записаны как
   `${cluster_name}`?
2. Зачем в директивах HCL используется тильда `%{ for ... ~}`?
3. Что будет сгенерировано в строках скрипта для лейблов узла
   (`NODE_LABELS`) с учетом дефолтных значений?
4. Будет ли включена строка `/usr/bin/nvidia-smi` в итоговый скрипт
   при дефолтном значении `enable_gpu = false`?
