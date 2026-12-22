# Синтаксис Terraform и OpenTofu — справочник для чтения кода

Справочник для чтения реального HCL-кода (Terraform v1.5+ и OpenTofu
v1.6+). Сфокусирован на конструкциях, которые чаще всего показывают на
собеседованиях: сложные выражения, преобразования данных, управление
графом ресурсов и жизненным циклом. Все конструкции проверены
`terraform validate`, `tofu validate` и в `terraform console`.

Рабочие примеры лежат в каталоге [`snippets/`](./snippets/).

## Содержание
1. [Модель выполнения HCL: фазы evaluation](#1-модель-выполнения-hcl-фазы-evaluation)
2. [`count` против `for_each`](#2-count-против-for_each)
3. [Выражения `for` (Comprehensions)](#3-выражения-for-comprehensions)
4. [Динамические блоки (`dynamic`)](#4-динамические-блоки-dynamic)
5. [Условные операторы и тернарные выражения](#5-условные-операторы-и-тернарные-выражения)
6. [Блок `locals` и техники нормализации данных](#6-блок-locals-и-техники-нормализации-данных)
7. [Валидация переменных (`validation`)](#7-валидация-переменных-validation)
8. [Блок `lifecycle` и управление состоянием](#8-блок-lifecycle-и-управление-состоянием)
9. [Рефакторинг без простоя: `moved` и `import`](#9-рефакторинг-без-простоя-moved-и-import)
10. [Функции трансформации данных](#10-функции-трансформации-данных)
11. [Шаблонизация: `templatefile` и директивы HCL](#11-шаблонизация-templatefile-и-директивы-hcl)
12. [Алгоритм чтения незнакомого Terraform-манифеста](#12-алгоритм-чтения-незнакомого-terraform-манифеста)
13. [How to say it out loud](#13-how-to-say-it-out-loud)

---

## 1. Модель выполнения HCL: фазы evaluation

HCL — декларативный язык графа зависимостей (Directed Acyclic Graph).
Выполнение делится на две ключевые фазы:

1. **Static / Compile-time evaluation (до обращения к облаку):**
   вычисляются `count`, `for_each`, имена ресурсов, провайдеры,
   статические функции. Значения должны быть известны до вызова API.
2. **Dynamic / Apply-time evaluation (после ответа провайдера):**
   атрибуты, генерируемые облаком (`id`, `arn`, назначенные IP). Они
   представлены маркером `(known after apply)`.

- ⚠️ Если передать значение `(known after apply)` в `for_each` или
  `count`, Terraform завершится с фатальной ошибкой:
  `The "for_each" value depends on resource attributes that cannot
  be determined until apply`.

---

## 2. `count` против `for_each`

Оба механизма создают несколько экземпляров одного ресурса или модуля.

```hcl
# count: индексация по целочисленному счетчику [0], [1], ...
resource "aws_instance" "web" {
  count         = var.enable_web ? 2 : 0
  ami           = "ami-12345678"
  instance_type = "t3.micro"
  tags          = { Name = "web-${count.index}" }
}

# for_each: адресация по строковому ключу ["az1"], ["az2"], ...
resource "aws_subnet" "app" {
  for_each          = toset(["eu-central-1a", "eu-central-1b"])
  vpc_id            = aws_vpc.main.id
  availability_zone = each.key
  cidr_block        = each.value == "eu-central-1a" ? "10.0.1.0/24" : "10.0.2.0/24"
}
```

| Критерий | `count` | `for_each` |
| :--- | :--- | :--- |
| Тип коллекции | целое число или `bool ? 1 : 0` | `map` или `set(string)` |
| Адрес в state | `aws_instance.web[0]` | `aws_subnet.app["eu-central-1a"]` |
| Доступ к итератору | `count.index` | `each.key`, `each.value` |
| Удаление из середины | Сдвигает все индексы, пересоздает хвост | Удаляет только целевой ресурс |

- ⚠️ `count` идеален для условного включения ресурса (`count = var.enabled
  ? 1 : 0`). Для списков ресурсов всегда выбирайте `for_each`.
- ⚠️ Если на вход `for_each` подаётся список строк, его обязательно
  приводить через `toset(["a", "b"])`, иначе возникнет ошибка типизации.

---

## 3. Выражения `for` (Comprehensions)

В Terraform нет императивных циклов (`for (i=0; i<n; i++)`), поэтому
для фильтрации и преобразования данных используются выражения `for`
(аналог list/dict comprehensions в Python).

### Главное правило: тип скобок определяет результат

Что бы ни было на входе (список или словарь), тип скобок задает то, что
получится на выходе:
- **Квадратные скобки `[...]`** $\rightarrow$ на выходе всегда **список
  (`list`)**.
- **Фигурные скобки `{...}`** $\rightarrow$ на выходе всегда **словарь
  (`map`)**, и внутри обязательно разделение ключа и значения через
  стрелку `=>`.

---

### Сквозной пример на реальных данных

Представьте, что на входе у нас список серверов:

```hcl
variable "servers" {
  default = [
    { name = "web-1", ip = "10.0.1.10", env = "prod", active = true  },
    { name = "web-2", ip = "10.0.1.11", env = "dev",  active = false },
    { name = "api-1", ip = "10.0.2.10", env = "prod", active = true  }
  ]
}
```

#### 1. Получить плоский список (List comprehension)
**Задача:** достать только IP-адреса активных серверов.

```hcl
active_ips = [for s in var.servers : s.ip if s.active]
# Результат: ["10.0.1.10", "10.0.2.10"]
```
*Как читать:* «Взять каждый элемент `s` из `servers`. Если `s.active`
истина, положить в результирующий список значение `s.ip`».

#### 2. Превратить список в словарь (Map comprehension)
**Задача:** проиндексировать серверы по их имени (`name => ip`), чтобы
обращаться к ним по ключу `var.server_by_name["web-1"]`.

```hcl
server_by_name = {for s in var.servers : s.name => s.ip}
# Результат:
# {
#   "web-1" = "10.0.1.10"
#   "web-2" = "10.0.1.11"
#   "api-1" = "10.0.2.10"
# }
```
*Как читать:* «Для каждого `s` сформировать пару `ключ => значение`,
где ключом будет `s.name`, а значением `s.ip`».

#### 3. Группировка одинаковых ключей через `...` (Group-by)
**Задача:** сгруппировать серверы по окружению (`env => [имена]`).

Если написать `{for s in var.servers : s.env => s.name}`, Terraform
упадет с ошибкой планирования:
`Duplicate object key: Two different items produced the key "prod"`.
Словарь не может содержать два одинаковых ключа. Чтобы объединить
повторяющиеся ключи в список, в конце значения ставят троеточие `...`:

```hcl
servers_by_env = {for s in var.servers : s.env => s.name...}
# Результат:
# {
#   "prod" = ["web-1", "api-1"]
#   "dev"  = ["web-2"]
# }
```

#### 4. Итерация по словарю (пара ключ-значение)
Если на входе словарь, в цикле указывают два итератора: `k, v`.

```hcl
tags = { Environment = "production", Tier = "backend" }

# Переводим ключи в lower, а значения в upper:
normalized_tags = {for k, v in var.tags : lower(k) => upper(v)}
# Результат: { "environment" = "PRODUCTION", "tier" = "BACKEND" }
```

---

### Ловушки (`⚠️`)

- ⚠️ Стрелка `=>` допустима **только** внутри фигурных скобок `{}`.
  Попытка написать `[for s in list : s.id => s.name]` вызовет синтаксическую
  ошибку `Unexpected symbol "=>"`.
- ⚠️ Если ключи при формировании словаря `{}` могут дублироваться,
  троеточие `...` обязательно, иначе сборка упадет с `Duplicate key`.
- ⚠️ Фильтр `if` ставится строго в самом конце выражения:
  `[for item in list : output if condition]`.

---

## 4. Динамические блоки (`dynamic`)

Генерируют повторяющиеся вложенные конфигурационные блоки внутри
ресурса (например, `ingress` в security group или `setting` в
autoscaling group).

```hcl
resource "aws_security_group" "alb" {
  name        = "alb-sg"
  description = "ALB rules"

  dynamic "ingress" {
    for_each = var.rules
    iterator = rule # опционально; по умолчанию имя совпадает с блоком (ingress)
    content {
      description = rule.value.description
      from_port   = rule.value.port
      to_port     = rule.value.port
      protocol    = "tcp"
      cidr_blocks = rule.value.cidrs
    }
  }
}
```

- ⚠️ `dynamic` нельзя использовать для генерации ресурсов верхнего
  уровня (`resource`, `module`) — только для вложенных блоков аргументов.
- ⚠️ Если передан пустой список `for_each = []`, блок `dynamic` не
  генерирует ни одного элемента.
- ⚠️ По умолчанию итератор называется именем блока (`ingress.value`,
  `ingress.key`). При вложенных `dynamic` блоках обязательно задавайте
  разные `iterator = ...`, чтобы избежать коллизии имен.

---

## 5. Условные операторы и тернарные выражения

Тернарный оператор: `condition ? true_val : false_val`.

```hcl
instance_type = var.env == "prod" ? "m6i.large" : "t3.small"
subnets       = var.create_subnets ? aws_subnet.new[*].id : var.existing_subnets
```

- ⚠️ Оба выражения (`true_val` и `false_val`) должны возвращать
  значения совместимых типов. Конструкция `var.x ? "string" : 123`
  упадет с ошибкой несовпадения типов.
- ⚠️ В HCL до версии 1.6 тернарный оператор вычислял обе ветки, даже
  если условие было ложным. Начиная с 1.6+ поддерживается короткое
  замыкание (short-circuit evaluation).

---

## 6. Блок `locals` и техники нормализации данных

Блок `locals` служит для вычисления промежуточных значений, устранения
дублирования и сглаживания сложных структур перед передачей в ресурсы.

```hcl
locals {
  common_tags = {
    Environment = var.environment
    ManagedBy   = "Terraform"
  }

  # Безопасное слияние с приоритетом правого операнда
  resource_tags = merge(local.common_tags, var.extra_tags)
}
```

- ⚠️ Локальные переменные нельзя переопределить через CLI-аргументы или
  `.tfvars` (в отличие от `variable`). Они строго детерминированы кодом.
- ⚠️ Циклические зависимости между `locals` (A зависит от B, B от A)
  приводят к ошибке построения графа `Cycle in local values`.

---

## 7. Валидация переменных (`validation`)

Блок `validation` внутри `variable` проверяет корректность входных
параметров до выполнения планирования (`terraform plan`).

```hcl
variable "cluster_name" {
  type        = string
  description = "EKS cluster identifier"

  validation {
    condition     = can(regex("^(dev|stage|prod)-eks-[0-9]{2}$", var.cluster_name))
    error_message = "Cluster name must match pattern: <env>-eks-<two-digits> (e.g. prod-eks-01)."
  }
}
```

- ⚠️ Функция `can(...)` обязательна при использовании функций, которые
  могут выбросить исключение (например, `regex` падает с ошибкой при
  отсутствии совпадения). `can` перехватывает ошибку и возвращает
  `false`.
- ⚠️ Текст `error_message` должен быть грамматически законченным
  предложением и заканчиваться точкой.
- Начиная с Terraform 1.9+ в `validation` разрешено использовать
  ссылки на другие переменные (cross-variable validation).

---

## 8. Блок `lifecycle` и управление состоянием

Блок `lifecycle` управляет поведением движка Terraform при обновлении
и уничтожении ресурсов.

```hcl
resource "aws_security_group" "app" {
  name = "app-sg"

  lifecycle {
    create_before_destroy = true
    prevent_destroy       = true
    ignore_changes        = [tags, tags_all]

    precondition {
      condition     = var.env != "prod" || var.enable_encryption == true
      error_message = "Encryption is strictly required for production."
    }

    postcondition {
      condition     = self.arn != ""
      error_message = "Resource ARN must be returned by the cloud API."
    }
  }
}
```

- `create_before_destroy = true`: сначала создает новый ресурс, меняет
  ссылки и только затем удаляет старый (критично для zero-downtime).
- `prevent_destroy = true`: Terraform отклонит `plan`/`apply`, если он
  приведет к удалению ресурса (защита баз данных и KMS-ключей).
- `ignore_changes = [tags]`: игнорирует дрейф конкретных полей, если их
  меняют внешние системы (например, mutating webhook в k8s или AWS
  AutoScaling).
- `precondition` vs `postcondition`:
  - `precondition` проверяет аргументы ДО создания ресурса.
  - `postcondition` проверяет результат ПОСЛЕ создания через ключевое
    слово `self`.

---

## 9. Рефакторинг без простоя: `moved` и `import`

Позволяют изменять структуру кода без удаления и повторного создания
реальных ресурсов в облаке.

```hcl
# Переименование или перемещение ресурса в модуль
moved {
  from = aws_security_group.legacy_sg
  to   = aws_security_group.app
}

moved {
  from = aws_subnet.public[0]
  to   = aws_subnet.public["eu-central-1a"]
}

# Декларативный импорт существующей инфраструктуры в state (TF 1.5+)
import {
  to = aws_security_group.app
  id = "sg-0123456789abcdef0"
}
```

- ⚠️ Блок `moved` читается движком при `plan` и обновляет адреса в
  state-файле «на лету» без каких-либо изменений в облаке.
- ⚠️ Блок `import` избавляет от необходимости вручную вызывать CLI
  команду `terraform import`.

---

## 10. Функции трансформации данных

Ниже представлены самые частые функции на собеседованиях с точными
значениями, проверенными в `terraform console`.

### `merge`
Объединяет несколько словарей. При совпадении ключей правый словарь
перезаписывает левый.

```hcl
merge({a = 1, b = 2}, {b = 99, c = 3})
# Результат: { "a" = 1, "b" = 99, "c" = 3 }
```

### `lookup`
Безопасное извлечение значения из словаря по ключу со значением по
умолчанию (fallback), если ключ отсутствует.

```hcl
lookup({env = "prod", tier = "app"}, "region", "eu-central-1")
# Результат: "eu-central-1"
```

### `flatten`
Преобразует многомерные вложенные списки в плоский одномерный список.
Незаменим при обработке Декартова произведения (например, объединение
групп нод и зон доступности).

```hcl
flatten([["a", "b"], ["c"], ["d", "e"]])
# Результат: ["a", "b", "c", "d", "e"]
```

### `zipmap`
Создает словарь из двух отдельных списков: список ключей и список
значений. Списки должны быть строго одинаковой длины.

```hcl
zipmap(["subnet_a", "subnet_b"], ["10.0.1.0/24", "10.0.2.0/24"])
# Результат: { "subnet_a" = "10.0.1.0/24", "subnet_b" = "10.0.2.0/24" }
```

### `try` vs `coalesce`
- `try(expr1, expr2, ...)`: вычисляет выражения по очереди и возвращает
  первое, которое завершилось **без ошибки execution/syntax**.
- `coalesce(val1, val2, ...)`: возвращает первое значение, которое
  **не равно null и не является пустой строкой `""`**.

```hcl
try(tonumber("abc"), 0)                                   # Результат: 0
coalesce("", null, "first-non-empty", "second")          # Результат: "first-non-empty"
```

### `cidrsubnet`
Вычисляет адрес подсети внутри заданного диапазона CIDR.
Сигнатура: `cidrsubnet(prefix, newbits, netnum)`.
- `prefix`: базовый диапазон сети (например, `"10.0.0.0/16"`).
- `newbits`: сколько дополнительных бит добавить к маске сети. При
  маске `/16` и `newbits = 8` результирующая маска станет `/24`
  ($16 + 8$).
- `netnum`: порядковый номер подсети.

```hcl
cidrsubnet("10.0.0.0/16", 8, 1) # Результат: "10.0.1.0/24"
cidrsubnet("10.0.0.0/16", 8, 2) # Результат: "10.0.2.0/24"
```

---

## 11. Шаблонизация: `templatefile` и директивы HCL

Функция `templatefile(path, vars)` читает внешний файл и рендерит его
с использованием строковых шаблонов HCL.

Внутри файла шаблона поддерживаются директивы:
- Интерполяция: `${variable_name}`
- Экранирование для Bash: `$${BASH_VAR}` (превращается в `${BASH_VAR}`)
- Условия: `%{ if condition } ... %{ else } ... %{ endif }`
- Циклы: `%{ for item in list } ... %{ endfor }`
- Удаление пробелов и переводов строк: `%{ for ... ~}` (тильда `~`
  справа или слева убирает лишние пробельные символы).

```hcl
# main.tf
user_data = templatefile("${path.module}/init.sh.tftpl", {
  cluster_name = "eks-prod"
  labels       = { env = "prod", tier = "backend" }
})
```

```bash
# init.sh.tftpl
#!/bin/bash
CLUSTER="${cluster_name}"
%{ for k, v in labels ~}
echo "label: ${k}=${v}"
%{ endfor ~}
```

---

## 12. Алгоритм чтения незнакомого Terraform-манифеста

1. **`terraform` и `provider` блоки:** версии, регион, алиасы
   провайдеров (`aws.useast1`).
2. **`variables`:** типы, дефолты и ограничения в `validation`.
3. **`locals`:** как преобразуются входные структуры (поиск `flatten`,
   `for`, `merge`).
4. **Ресурсы:**
   - Есть ли `count` или `for_each`?
   - Используются ли `dynamic` блоки?
   - Заданы ли параметры в `lifecycle` (`create_before_destroy`,
     `ignore_changes`)?
5. **Связи (Graph edges):** откуда берутся параметры (явные
   `depends_on` или неявные `aws_vpc.main.id`).
6. **Рефакторинг:** наличие блоков `moved` или `import`.

---

## 13. How to say it out loud

Фразы для объяснения кода на техническом интервью:

- *"Here we use a `for` expression with a filter condition to extract
  only active IP addresses from our server map."*
- *"This resource uses `for_each` over a map instead of `count`, which
  guarantees that removing an element from the middle of the collection
  won't trigger unnecessary resource recreations."*
- *"We use `flatten` to perform a Cartesian product over the node pools
  and availability zones, turning a nested structure into a flat list
  suitable for `for_each`."*
- *"The `dynamic ingress` block iterates over the list of custom rules,
  using `coalesce` to fall back to a default CIDR block when none is
  explicitly provided."*
- *"This `moved` block informs Terraform that the resource address has
  changed from `legacy_sg` to `alb`, so Terraform updates the state
  in-place during plan without destroying the existing security group."*

> Проверка: `terraform validate` (v1.17.0) и `tofu validate` (v1.12.3)
> на `snippets/functions/`, `snippets/aws_constructs/` и всех 5
> упражнениях каталога `03_exercises/`; точные результаты функций
> проверены в `terraform console`.
