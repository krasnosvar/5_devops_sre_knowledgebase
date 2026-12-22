# Синтаксис GitHub Actions — справочник для чтения воркфлоу

Справочник для чтения и аудита `.github/workflows/*.yml`: триггеры,
управление параллелизмом (`concurrency`), построение графа DAG
(`needs`), матричные сборки (`strategy.matrix`), переиспользуемые
воркфлоу (`workflow_call`) и беспарольная авторизация в AWS через OIDC.

## Содержание
1. [Триггеры и отмена устаревших сборок: `concurrency`](#1-триггеры-и-отмена-устаревших-сборок-concurrency)
2. [Граф зависимостей `needs` и передача данных между джобами](#2-граф-зависимостей-needs-и-передача-данных-между-джобами)
3. [Матричные сборки: `strategy.matrix`, `include` и `exclude`](#3-матричные-сборки-strategymatrix-include-и-exclude)
4. [Переиспользуемые воркфлоу (`workflow_call`) против Composite Actions](#4-переиспользуемые-воркфлоу-workflow_call-против-composite-actions)
5. [Безопасность: OIDC-аутентификация в AWS без долгоживущих ключей](#5-безопасность-oidc-аутентификация-в-aws-без-долгоживущих-ключей)
6. [Управление окружениями: `environment` и ручные подтверждения](#6-управление-окружениями-environment-и-ручные-подтверждения)
7. [How to say it out loud](#7-how-to-say-it-out-loud)

---

## 1. Триггеры и отмена устаревших сборок: `concurrency`

### Что пишется в конфиге:
```yaml
'on':
  pull_request:
    paths:
      - 'src/**'
      - 'package*.json'

concurrency:
  group: ${{ github.workflow }}-${{ github.ref }}
  cancel-in-progress: true
```

### Что конкретно делает GitHub Actions Cloud:
```text
1. Фильтр paths:
   - Воркфлоу создается ТОЛЬКО если в коммите PR изменены файлы в src/
     или package.json. Изменение документации (docs/README.md)
     НЕ ЗАПУСКАЕТ дорогостоящую сборку, экономя минуты раннеров.

2. concurrency с cancel-in-progress: true:
   - Сценарий: разработчик сделал 'git push' в ветку PR. Стартовал
     воркфлоу #1.
   - Спустя 20 секунд разработчик замечает опечатку и делает новый
     'git push' в ту же ветку.
   - GitHub вычисляет ключ concurrency:
     'test-workflow-refs/pull/42/merge'.
   - Так как ключ совпал, GitHub Actions НЕМЕДЛЕННО ПРЕРЫВАЕТ
     выполнение воркфлоу #1 (Cancel) и запускает свежий воркфлоу #2.
   - Это предотвращает образование очередей из устаревших коммитов.
```

---

## 2. Граф зависимостей `needs` и передача данных между джобами

По умолчанию все джобы в блоке `jobs:` запускаются **одновременно и
параллельно**.

### Что пишется в конфиге:
```yaml
jobs:
  build:
    runs-on: ubuntu-latest
    outputs:
      image_tag: ${{ steps.meta.outputs.tag }}
    steps:
      - id: meta
        run: echo "tag=v1.4.2" >> "$GITHUB_OUTPUT"

  deploy:
    needs: [build]
    runs-on: ubuntu-latest
    steps:
      - run: echo "Deploying image ${{ needs.build.outputs.image_tag }}"
```

### Что конкретно происходит между раннерами:
```text
1. Джоба 'deploy' блокируется и ожидает успешного завершения 'build'.
2. Передача выходных параметров (Outputs):
   - Шаг meta записывает пару ключ-значение в специальный файл окружения
     "$GITHUB_OUTPUT".
   - Секция outputs джобы 'build' экспортирует значение на уровень воркфлоу.
   - Джоба 'deploy' получает доступ к значению через контекст
     ${{ needs.build.outputs.image_tag }}.
3. ⚠️ Если 'build' завершится с ошибкой (failed), джоба 'deploy'
   автоматически перейдет в статус 'skipped' (пропущена), если только
   у нее не задано условие 'if: always()'.
```

---

## 3. Матричные сборки: `strategy.matrix`, `include` и `exclude`

### Что пишется в конфиге:
```yaml
jobs:
  test:
    runs-on: ${{ matrix.os }}
    strategy:
      fail-fast: false
      matrix:
        os: [ubuntu-latest, macos-latest]
        node-version: [18, 20]
        exclude:
          - os: macos-latest
            node-version: 18
        include:
          - os: ubuntu-latest
            node-version: 22
            experimental: true
```

### Что конкретно генерирует планировщик GitHub:
```text
1. Базовое Декартово произведение: 2 OS x 2 Node = 4 джобы.
2. Секция exclude:
   - Удаляет комбинацию (macos-latest + node 18). Остается 3 джобы.
3. Секция include:
   - Добавляет дополнительную джобу (ubuntu-latest + node 22) с
     флагом experimental=true.
4. Итого запускаются 4 параллельных раннера:
   - [ubuntu-latest, node 18]
   - [ubuntu-latest, node 20]
   - [macos-latest, node 20]
   - [ubuntu-latest, node 22, experimental=true]
5. fail-fast: false:
   - По умолчанию (fail-fast: true), если одна джоба падает, GitHub
     отменяет все остальные джобы матрицы.
   - fail-fast: false отключает этот механизм: все остальные тесты
     доработают до конца, позволяя собрать полную картину ошибок.
```

---

## 4. Переиспользуемые воркфлоу (`workflow_call`) против Composite Actions

| Критерий | Reusable Workflow | Composite Action |
| :--- | :--- | :--- |
| Уровень | Воркфлоу с джобами (`jobs:`) | Шаги одной джобы (`steps:`) |
| Изоляция | Свои отдельные раннеры | Раннер вызывающей джобы |
| Матрицы | Да, поддерживает свои матрицы | Нет, только линейные шаги |
| Секреты | `secrets: inherit` / явные | Окружение вызывающего шага |

### Пример вызова переиспользуемого воркфлоу:
```yaml
jobs:
  call-security:
    uses: company/shared-workflows/.github/workflows/trivy.yml@v2
    with:
      scan-severity: HIGH,CRITICAL
    secrets: inherit
```

---

## 5. Безопасность: OIDC-аутентификация в AWS без долгоживущих ключей

Самый важный архитектурный стандарт безопасности в облачном CI/CD.

### Что пишется в конфиге:
```yaml
permissions:
  id-token: write # Обязательно для генерации JWT-токена OIDC!
  contents: read

jobs:
  deploy:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4

      - name: Authenticate to AWS
        uses: aws-actions/configure-aws-credentials@v4
        with:
          role-to-assume: arn:aws:iam::123456789012:role/gh-deployer
          aws-region: eu-central-1
```

### Что конкретно происходит под капотом (протокол OIDC + AWS STS):
```text
1. Раннер GitHub запрашивает у сервиса токенов GitHub криптографически
   подписанный JWT токен (JSON Web Token), содержащий метаданные:
   репозиторий, ветку, коммит, sha-хеш.
2. Экшен configure-aws-credentials отправляет этот JWT токен в сервис
   AWS STS (Security Token Service), вызывая операцию:
   AssumeRoleWithWebIdentity.
3. Сервер AWS STS валидирует подпись JWT через публичные ключи GitHub
   (https://token.actions.githubusercontent.com) и проверяет IAM Trust
   Policy роли (разрешен ли доступ для репозитория 'myorg/myapp' и
   ветки 'refs/heads/main').
4. AWS STS возвращает раннеру ВРЕМЕННЫЕ учетные данные AWS
   (AccessKeyId, SecretAccessKey, SessionToken), действующие 1 час.
5. ИТОГ: В секретах репозитория НЕТ постоянных AWS ключей! При компрометации
   репозитория злоумышленник не получит постоянный доступ к облаку.
```

---

## 6. Управление окружениями: `environment` и ручные подтверждения

### Что пишется в конфиге:
```yaml
jobs:
  deploy_prod:
    runs-on: ubuntu-latest
    environment:
      name: production
      url: https://api.example.com
    steps:
      - run: ./deploy-k8s.sh
```

### Что конкретно делает GitHub:
```text
1. Перед стартом джобы GitHub проверяет правила защиты окружения
   (Environment Protection Rules), настроенные в интерфейсе репозитория:
   - Required reviewers: ставит джобу на паузу (Waiting) и отправляет
     уведомление назначенным аппруверам (Senior SRE / Team Lead).
   - Deployment branches: запрещает запуск джобы с веток, отличных от main.
2. Только после нажатия кнопки "Approve and deploy" джоба выделяет
   раннер и приступает к выполнению шагов.
3. В интерфейсе коммита появляется официальный бейдж деплоя со ссылкой
   на https://api.example.com.
```

---

## 7. How to say it out loud

Фразы для объяснения воркфлоу GitHub Actions на собеседовании:

- *"The `concurrency` group with `cancel-in-progress: true` automatically
  terminates outdated CI runs whenever a developer pushes new commits to
  the same pull request branch."*
- *"We construct a multi-job DAG using `needs`, passing dynamic outputs
  such as the computed Docker image tag between stages via
  `GITHUB_OUTPUT`."*
- *"The matrix build runs tests concurrently across multiple Node
  versions and operating systems, using `fail-fast: false` to ensure a
  single failing test does not abort the remaining matrix legs."*
- *"We authenticate to AWS using OpenID Connect (OIDC) and
  `AssumeRoleWithWebIdentity`, eliminating the need to store long-lived
  AWS static access keys in GitHub repository secrets."*
- *"The deployment job targets a protected `environment`, enforcing
  mandatory team reviews and auditing deployment history in the GitHub
  UI."*

> Проверка: синтаксис всех воркфлоу валидирован линтером `yamllint`
> на соответствие схеме GitHub Actions.
