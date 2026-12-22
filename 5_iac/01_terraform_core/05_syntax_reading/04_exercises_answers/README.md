# Ответы — Чтение синтаксиса Terraform и OpenTofu

Все ответы соответствуют упражнениям из
[`../03_exercises/README.md`](../03_exercises/README.md).

---

## 01 — VPC, подсети и cidrsubnet (`01_vpc_subnets/main.tf`)

### Построчный разбор

```hcl
1:  variable "vpc_cidr" {
2:    type    = string
3:    default = "10.100.0.0/16"
4:  }
5:  
6:  variable "azs" {
7:    type    = list(string)
8:    default = ["eu-central-1a", "eu-central-1b", "eu-central-1c"]
9:  }
10: 
11: locals {
12:   az_subnets = {
13:     for idx, az in var.azs : az => {
14:       public_cidr  = cidrsubnet(var.vpc_cidr, 8, idx + 1)
15:       private_cidr = cidrsubnet(var.vpc_cidr, 8, idx + 11)
16:     }
17:   }
18: }
19: 
20: resource "aws_vpc" "main" {
21:   cidr_block           = var.vpc_cidr
22:   enable_dns_hostnames = true
23:   tags = {
24:     Name = "eks-vpc"
25:   }
26: }
27: 
28: resource "aws_subnet" "private" {
29:   for_each          = local.az_subnets
30:   vpc_id            = aws_vpc.main.id
31:   cidr_block        = each.value.private_cidr
32:   availability_zone = each.key
33: 
34:   tags = merge(
35:     {
36:       Name                              = "private-${each.key}"
37:       "kubernetes.io/role/internal-elb" = "1"
38:       "karpenter.sh/discovery"          = "eks-cluster"
39:     }
40:   )
41: }
42: 
43: output "private_subnet_ids" {
44:   value = { for k, s in aws_subnet.private : k => s.cidr_block }
45: }
```

### Ответы на вопросы

1. **Расчет CIDR через `cidrsubnet`:**
   - Базовая сеть: `10.100.0.0/16`. Параметр `newbits = 8` превращает
     маску `/16` в `/24` ($16 + 8 = 24$).
   - Для `public_cidr`: netnum равен `idx + 1` (1, 2, 3):
     - `eu-central-1a`: `10.100.1.0/24`
     - `eu-central-1b`: `10.100.2.0/24`
     - `eu-central-1c`: `10.100.3.0/24`
   - Для `private_cidr`: netnum равен `idx + 11` (11, 12, 13):
     - `eu-central-1a`: `10.100.11.0/24`
     - `eu-central-1b`: `10.100.12.0/24`
     - `eu-central-1c`: `10.100.13.0/24`
2. **`for_each` vs `count`:**
   - При `count` адреса ресурсов в state привязаны к числовым индексам:
     `aws_subnet.private[0]`, `aws_subnet.private[1]`, `[2]`.
   - Если удалить первый элемент (`eu-central-1a`), элемент `1b` сместится
     на индекс `[0]`, а `1c` — на индекс `[1]`. Terraform посчитает, что
     параметры существующих подсетей изменились, и попытается уничтожить
     и пересоздать подсети с потерей IP-адресов и активных подов.
   - С `for_each` адресом является строковый ключ
     `aws_subnet.private["eu-central-1a"]`. Удаление одной зоны удалит
     только эту конкретную подсеть, не затронув остальные.
3. **Вывод `output "private_subnet_ids"`:**
   - Генератор словаря вернет маппинг зон на CIDR:

```text
{
  "eu-central-1a" = "10.100.11.0/24"
  "eu-central-1b" = "10.100.12.0/24"
  "eu-central-1c" = "10.100.13.0/24"
}
```

### How to say it out loud

> *"In this configuration, `cidrsubnet` dynamically splits a slash-16 VPC
> into slash-24 public and private subnets across availability zones. We
> iterate over subnets using `for_each` keyed by availability zone, which
> avoids the destructive cascading rebuild problem associated with
> numeric `count` indexing when an element is removed."*

---

## 02 — Динамические блоки и coalesce (`02_security_group_dynamic/main.tf`)

### Построчный разбор

```hcl
1:  variable "custom_rules" {
2:    type = list(object({
3:      port        = number
4:      protocol    = optional(string, "tcp")
5:      cidr_blocks = optional(list(string))
6:      desc        = optional(string)
7:    }))
8:    default = [
9:      { port = 443, desc = "HTTPS" },
10:     { port = 80,  desc = "HTTP redirect" },
11:     { port = 8080, protocol = "tcp", cidr_blocks = ["10.0.0.0/8"] }
12:   ]
13: }
14: 
15: locals {
16:   default_cidr = ["0.0.0.0/0"]
17: }
18: 
19: resource "aws_security_group" "alb" {
20:   name        = "app-alb-sg"
21:   description = "ALB ingress rules"
22: 
23:   dynamic "ingress" {
24:     for_each = var.custom_rules
25:     content {
26:       description = coalesce(ingress.value.desc, "port-${ingress.value.port}")
27:       from_port   = ingress.value.port
28:       to_port     = ingress.value.port
29:       protocol    = try(ingress.value.protocol, "tcp")
30:       cidr_blocks = coalesce(ingress.value.cidr_blocks, local.default_cidr)
31:     }
32:   }
33: 
34:   egress {
35:     from_port   = 0
36:     to_port     = 0
37:     protocol    = "-1"
38:     cidr_blocks = ["0.0.0.0/0"]
39:   }
40: }
```

### Ответы на вопросы

1. **Количество сгенерированных правил:**
   - Список `var.custom_rules` содержит 3 элемента, поэтому блок
     `dynamic "ingress"` выполнит 3 итерации и сгенерирует ровно 3 блока
     `ingress`.
2. **Значение `description` для порта 8080:**
   - Для порта 8080 поле `desc` не задано (равно `null`).
   - Функция `coalesce` пропускает `null` и возвращает следующий непустой
     аргумент: `"port-${ingress.value.port}"` $\rightarrow$ `"port-8080"`.
3. **Значение `cidr_blocks` для 443 и 80:**
   - В обоих правилах поле `cidr_blocks` равно `null`.
   - `coalesce(ingress.value.cidr_blocks, local.default_cidr)` вернет
     фоллбэк: `["0.0.0.0/0"]`.
4. **`try` vs `coalesce`:**
   - `coalesce` работает со значениями: она ожидает валидные аргументы и
     ищет первое значение, которое не равно `null` и не равно `""`. Если
     передать ей несуществующий атрибут, она упадет с синтаксической
     ошибкой.
   - `try` работает с выражениями: она подавляет ошибки вычисления
     (например, обращение к несуществующему ключу или ошибку
     приведения типов) и возвращает запасной вариант. В строке 29 `try`
     гарантирует возврат `"tcp"`, даже если поле отсутствует.

### How to say it out loud

> *"The `dynamic ingress` block loops over the list of custom rule
> objects. For optional attributes like description and CIDR blocks, it
> uses `coalesce` to smoothly fall back to a generated string or
> `0.0.0.0/0` whenever the input attribute is null."*

---

## 03 — Вложенные циклы и flatten (`03_eks_node_groups_flatten/main.tf`)

### Построчный разбор

```hcl
1:  locals {
2:    pool_zone_pairs = flatten([
3:      for pool_name, pool in var.node_pools : [
4:        for zone in pool.zones : {
5:          id             = "${pool_name}-${zone}"
6:          pool_name      = pool_name
7:          zone           = zone
8:          instance_types = pool.instance_types
9:          min_size       = pool.min_size
10:         max_size       = pool.max_size
11:         labels         = merge(pool.labels, { "topology.kubernetes.io/zone" = zone })
12:       }
13:     ]
14:   ])
15: 
16:   node_groups = {
17:     for item in local.pool_zone_pairs : item.id => item
18:   }
19: }
```

### Ответы на вопросы

1. **Зачем нужен `flatten`:**
   - Внешний цикл `for` обходит 2 пула (`general` и `compute`).
   - Внутренний цикл `for` возвращает список объектов для зон пула.
   - Без `flatten` мы получили бы список списков: `[[{general-1a},
     {general-1b}], [{compute-1a}]]`.
   - Конструкция `for_each` в ресурсах не может принимать двумерные
     списки. `flatten` сглаживает вложенность, превращая ее в плоский
     одномерный список из 3 элементов.
2. **Ключи `local.node_groups` и `total_node_groups`:**
   - Ключами являются уникальные идентификаторы:
     - `"general-eu-central-1a"`
     - `"general-eu-central-1b"`
     - `"compute-eu-central-1a"`
   - `total_node_groups` = 3.
3. **Результат `merge` лейблов:**
   - Пул `general` имеет исходный лейбл `{ work = "general" }`.
   - `merge` объединяет его со специфичным для зоны лейблом.
   - Для `general-eu-central-1b` результирующий словарь labels:

```text
{
  "work"                         = "general"
  "topology.kubernetes.io/zone" = "eu-central-1b"
}
```

### How to say it out loud

> *"Here we generate a Cartesian product of node pools and availability
> zones. The nested `for` comprehension produces a list of lists, so we
> call `flatten` to normalize it into a one-dimensional list, and then
> convert that list into a map keyed by unique pool-zone IDs for use with
> `for_each`."*

---

## 04 — Валидация, lifecycle, moved и import

### Построчный разбор

```hcl
1:  variable "cluster_name" {
2:    type    = string
3:    default = "prod-eks-01"
4:  
5:    validation {
6:      condition     = can(regex("^(dev|stage|prod)-eks-[0-9]{2}$", var.cluster_name))
7:      error_message = "Cluster name must match pattern: <env>-eks-<two-digits>."
8:    }
9:  }
10: 
11: resource "aws_kms_key" "cluster" {
12:   description             = "EKS secret encryption key for ${var.cluster_name}"
13:   deletion_window_in_days = 30
14:   enable_key_rotation     = var.enable_rotation
15: 
16:   lifecycle {
17:     prevent_destroy = true
18:     ignore_changes  = [tags]
19: 
20:     precondition {
21:       condition     = var.environment == "prod" ? var.enable_rotation : true
22:       error_message = "Key rotation must be enabled in production."
23:     }
24: 
25:     postcondition {
26:       condition     = self.key_id != ""
27:       error_message = "Key ID must be populated after creation."
28:     }
29:   }
30: }
31: 
32: moved {
33:   from = aws_kms_key.secrets
34:   to   = aws_kms_key.cluster
35: }
36: 
37: import {
38:   to = aws_kms_key.cluster
39:   id = "12345678-1234-1234-1234-123456789012"
40: }
```

### Ответы на вопросы

1. **Валидация regex и функция `can()`:**
   - `test-eks-1` отклонится: префикс `test` не входит в
     `(dev|stage|prod)`, и цифра одна вместо двух.
   - `stage-eks-05` успешно пройдет валидацию.
   - Функция `regex()` выбрасывает фатальную ошибку, если строка не
     соответствует регулярному выражению. Функция `can()` перехватывает
     эту ошибку и возвращает булево `false`, позволяя блоку `validation`
     корректно отобразить `error_message`.
2. **Поведение `prevent_destroy`:**
   - При попытке выполнить `terraform destroy` Terraform прервет операцию
     с ошибкой: `Instance aws_kms_key.cluster cannot be destroyed under
     the current configuration due to prevent_destroy = true`.
   - Это защита от случайного удаления критичных ресурсов (ключей
     шифрования, баз данных). Чтобы удалить ресурс, флаг нужно сначала
     явно убрать из кода и сделать `apply`.
3. **`precondition` vs `postcondition`:**
   - `precondition` вычисляется ДО выполнения действия над ресурсом и
     проверяет входные переменные/контекст.
   - `postcondition` вычисляется ПОСЛЕ применения ресурса и проверяет
     атрибуты, возвращенные облаком (доступные через ключевое слово
     `self`).
4. **Блок `moved`:**
   - При `terraform plan` движок видит, что ресурс `aws_kms_key.secrets`
     был переименован в `aws_kms_key.cluster`.
   - Terraform обновит запись в `.tfstate` на лету. **Ресурс в AWS не
     будет удален и не будет пересоздан**.
5. **Блок `import`:**
   - Декларативно привязывает существующий в AWS ресурс (с ID
     `12345678...`) к блоку конфигурации в коде при следующем `apply`,
     избавляя от ручного запуска CLI команды `terraform import`.

### How to say it out loud

> *"The KMS key resource is heavily safeguarded: `prevent_destroy` prevents
> accidental deletion, while `ignore_changes` suppresses tag drift. The
> `moved` block handles an in-state rename from `secrets` to `cluster`
> without tearing down the existing AWS KMS key, and the `import` block
> brings an existing key under Terraform management declaratively."*

---

## 05 — Шаблонизация user_data (`05_user_data_template/`)

### Ответы на вопросы

1. **Экранирование переменных `$${VAR}`:**
   - Функция `templatefile` интерпретирует любой `${...}` как переменную
     HCL/Terraform.
   - Чтобы передать нативную переменную Bash в итоговый скрипт
     (`${CLUSTER_NAME}`, `${NODE_LABELS%,}`), используется двойной
     доллар `$${...}`. Terraform заменяет `$${` на одиночный `${`.
2. **Тильда `~` в директивах HCL:**
   - Тильда `%{ for ... ~}` и `%{ endfor ~}` «съедает» символы переноса
     строк и пробелы, следующие сразу за директивой. Без тильды каждая
     итерация цикла оставляла бы пустые строки в bash-скрипте.
3. **Генерация `NODE_LABELS`:**
   - Для входных данных `{ role = "ingress", tier = "infra" }` цикл
     сгенерирует:
     `NODE_LABELS="${NODE_LABELS}role=ingress,"`
     `NODE_LABELS="${NODE_LABELS}tier=infra,"`
     `NODE_LABELS="${NODE_LABELS%,}"` (Bash срезает завершающую запятую).
4. **Условие `%{ if enable_gpu ~}`:**
   - Поскольку `enable_gpu = false`, блок условия не выполнится, и строка
     `/usr/bin/nvidia-smi` будет полностью исключена из итогового
     рендера скрипта.

### How to say it out loud

> *"In the `templatefile` template, we use double dollar signs to escape
> native Bash variables so Terraform doesn't evaluate them as HCL
> variables. The tilde modifiers inside the template directives strip
> unwanted whitespace, ensuring a clean, valid shell script is
> generated."*
