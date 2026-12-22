# 01.5. Практика чтения синтаксиса Terraform и OpenTofu

## Зачем
На собеседованиях по инфраструктуре кандидату регулярно показывают
фрагменты реального Terraform/OpenTofu-кода из продакшна и просят устно
разобрать: как вычисляются подсети через `cidrsubnet`, что произойдет
в state при удалении элемента из середины `count` vs `for_each`, как
разворачивается вложенный `dynamic` блок, зачем нужны блоки `moved` и
`import`, и почему `flatten` используется для Декартова произведения.

Этот раздел содержит практические материалы для тренировки навыка
быстрого чтения и объяснения кода на собеседовании.

## Пререквизиты
- [01_theory/terraform_internals.md](../01_theory/terraform_internals.md)
  — базовые понятия графа DAG, состояния (state) и жизненного цикла.
- Базовый опыт работы с AWS VPC, Security Groups и EKS.

## Файлы
- [SYNTAX.md](./SYNTAX.md) — справочник по всем ключевым конструкциям
  HCL, функциям трансформации (`merge`, `flatten`, `zipmap`, `try`,
  `coalesce`, `cidrsubnet`), блокам `lifecycle`, `moved`, `import` и
  шаблонам `templatefile`.
- [snippets/](./snippets/) — валидные конфигурации:
  - [`snippets/functions/`](./snippets/functions/) — вычисления без
    провайдеров для `terraform console`.
  - [`snippets/aws_constructs/`](./snippets/aws_constructs/) — комплексный
    пример с AWS-провайдером, `dynamic`, `lifecycle` и `moved`.
- [03_exercises/](./03_exercises/) — 5 реалистичных конфигураций без
  комментариев (VPC, SG, EKS node groups, KMS lifecycle, user_data).
- [04_exercises_answers/](./04_exercises_answers/) — построчные ответы,
  результаты вычислений и фразы на английском для интервью.

## Как проходить
1. Изучить [SYNTAX.md](./SYNTAX.md).
2. Запустить `terraform console` в [`snippets/functions/`](./snippets/functions/)
   и протестировать вычисление выражений.
3. Открыть упражнения в [03_exercises/README.md](./03_exercises/README.md)
   и разобрать каждый файл без подсказок.
4. Сверить свои рассуждения с ответами в
   [04_exercises_answers/README.md](./04_exercises_answers/README.md).

## Когда двигаться дальше
- Вы можете без колебаний объяснить разницу между `try` и `coalesce`,
  а также почему `count` не стоит использовать для разнородных списков.
- Вы понимаете, как `cidrsubnet("10.0.0.0/16", 8, 2)` вычисляет
  `10.0.2.0/24`.
- Вы можете связно объяснить на английском языке структуру HCL-файла
  интервьюеру.
