# Ответы к упражнениям по синтаксису GitHub Actions

Разбор 3 упражнений на чтение боевых конфигураций GitHub Actions.
Каждый ответ содержит краткую суть воркфлоу для интервью,
построчный разбор критических полей и поведение раннеров.

---

## Упражнение 1 — Матричные тесты (`01_build_matrix_test.yml`)

### Как объяснить на собеседовании (English):
> "This workflow optimizes PR test runs by filtering changed paths and
> canceling stale executions using a concurrency group. It executes a
> matrix across Ubuntu and macOS on Node 18 and 20, explicitly excluding
> an unnecessary macOS Node 18 combination and disabling fail-fast to
> collect full test results."

### Построчный разбор:
- `paths: ['src/**', 'package*.json']`: Воркфлоу запускается только если
  в коммите PR изменен исходный код или зависимости проекта.
- `concurrency: group: ${{ github.workflow }}-${{ github.ref }}` +
  `cancel-in-progress: true`:
  - При повторном пуше в ту же ветку PR предыдущий запущенный прогон
    мгновенно прерывается, освобождая пул раннеров.
- `strategy.fail-fast: false`:
  - Если одна комбинация (например, `macos + node 20`) упадет из-за
    платформо-зависимой ошибки, тесты на `ubuntu` НЕ БУДУТ отменены,
    а завершатся в штатном режиме.
- `matrix`:
  - Исходная сетка: `[ubuntu, macos]` x `[18, 20]` = 4 джобы.
  - `exclude: [{os: macos-latest, node-version: 18}]`: Исключает одну
    джоба, сокращая матрицу до 3 параллельных задач.
- `uses: actions/setup-node@v4` with `cache: 'npm'`:
  - Автоматически кеширует каталог `~/.npm` на серверах GitHub на
    основе хеша `package-lock.json`, ускоряя `npm ci`.

---

## Упражнение 2 — Reusable Workflows (`02_reusable_workflow_caller.yml`)

### Как объяснить на собеседовании (English):
> "This release pipeline triggers on semver tags. It runs a preliminary
> security audit job and, upon success, invokes a reusable deployment
> workflow passing structured inputs, OIDC permissions, and inheriting
> secrets."

### Построчный разбор:
- `'on': push: tags: ['v*.*.*']`: Пайплайн активируется исключительно
  при создании Git-тега версионирования (релиза).
- `call-deploy: needs: [audit]`:
  - Джоба деплоя стартует строго после успешного завершения шага
    `npm audit`. Если аудит выявит уязвимости высокой критичности,
    вызов шаблона деплоя будет отменен.
- `permissions: id-token: write`:
  - Вызывающая джоба обязана явно объявить разрешение `id-token: write`,
    чтобы вложенный переиспользуемый воркфлоу смог выпустить OIDC токен.
- `uses: ./.github/workflows/deploy-template.yml`:
  - Вызов переиспользуемого воркфлоу (`workflow_call`).
- `with: target-environment: production, image-tag: ${{ github.ref_name }}`:
  - Передача входных параметров шаблону (`inputs`).
- `secrets: inherit`:
  - Все зашифрованные секреты репозитория безопасно пробрасываются в
    шаблон без необходимости перечислять каждый секрет вручную.

---

## Упражнение 3 — AWS OIDC Деплой (`03_aws_oidc_deploy.yml`)

### Как объяснить на собеседовании (English):
> "This deployment workflow authenticates to AWS without static keys by
> exchanging an OpenID Connect token with AWS STS for short-lived IAM
> credentials, subsequently applying a Helm release to a production EKS
> cluster under an audited GitHub environment."

### Построчный разбор:
- `permissions: id-token: write`:
  - Критическое поле. Без него экшен `configure-aws-credentials` упадет
    с ошибкой `Unable to get OIDC token`.
- `environment: name: production, url: https://api.example.com`:
  - Включает Environment Protection Rules (ручной аппрув тимлидом,
    защиту от запуска из неавторизованных веток).
  - Ссылка `url` отображается в UI коммита для быстрого перехода к
    развернутому сервису.
- `uses: aws-actions/configure-aws-credentials@v4`:
  - Запрашивает подписанный JWT-токен у GitHub OIDC провайдера.
  - Обращается к AWS STS с запросом `AssumeRoleWithWebIdentity` для
    роли `arn:aws:iam::123456789012:role/github-oidc-deployer`.
  - Получает временные ключи AWS на 1 час и выставляет их в переменные
    окружения раннера (`AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`,
    `AWS_SESSION_TOKEN`).
- `aws eks update-kubeconfig` + `helm upgrade --install`:
  - Конфигурирует локальный `~/.kube/config` и обновляет Helm-релиз
    в кластере EKS.
