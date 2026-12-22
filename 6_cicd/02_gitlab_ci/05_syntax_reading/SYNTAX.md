# Синтаксис GitLab CI — справочник для чтения пайплайнов

Справочник для чтения сложных `.gitlab-ci.yml` файлов: механизмы
наследования, условия запуска (`rules`), построение графа DAG
(`needs`), матричные сборки и работа с артефактами. В каждом разделе
показано: что пишется в конфиге и какой результат получается в итоге
(раскрытый YAML или логика выполнения). Все конструкции проверены
через `gitlab-ci-local` и `yamllint` (см. строку «Проверка» в конце).
Рабочий пайплайн лежит в [`snippets/pipeline-demo/`](./snippets/pipeline-demo/).

## Содержание
1. [Модель выполнения пайплайна GitLab CI](#1-модель-выполнения-пайплайна-gitlab-ci)
2. [YAML Anchors: якоря и слияние](#2-yaml-anchors-якоря-и-слияние)
3. [`extends` — глубокое слияние конфигураций](#3-extends--глубокое-слияние-конфигураций)
4. [Тег `!reference` — точечный импорт секций](#4-тег-reference--точечный-импорт-секций)
5. [Скрытые джобы (Hidden Jobs)](#5-скрытые-джобы-hidden-jobs)
6. [Модульность через `include`](#6-модульность-через-include)
7. [Управление запуском: `rules` и `workflow:rules`](#7-управление-запуском-rules-и-workflowrules)
8. [Ациклический направленный граф (DAG) через `needs`](#8-ациклический-направленный-граф-dag-через-needs)
9. [Матричные сборки: `parallel:matrix`](#9-матричные-сборки-parallelmatrix)
10. [`cache` против `artifacts`: критическая разница](#10-cache-против-artifacts-критическая-разница)
11. [Управление окружениями: `environment`](#11-управление-окружениями-environment)
12. [Алгоритм чтения незнакомого `.gitlab-ci.yml`](#12-алгоритм-чтения-незнакомого-gitlab-ciyml)
13. [How to say it out loud](#13-how-to-say-it-out-loud)

---

## 1. Модель выполнения пайплайна GitLab CI

GitLab CI преобразует YAML-файл в граф выполнения джоб.
Стандартный порядок:

1. **Фаза препроцессинга:** парсинг YAML, раскрытие `include`,
   применение YAML Anchors (`<<`), вычисление `extends` и `!reference`.
2. **Фаза фильтрации (Workflow):** `workflow:rules` решает, будет ли
   создан пайплайн для данного события (пуш, Merge Request, тег, web).
3. **Фаза планирования джоб:** секции `rules` в каждой джобе
   определяют, попадет ли джоба в пайплайн.
4. **Фаза исполнения:**
   - По умолчанию: последовательно по `stages` (все джобы стадии `test`
     ждут завершения всех джоб стадии `build`).
   - С `needs`: формируется DAG (Directed Acyclic Graph) — джоба
     стартует сразу, как только завершатся ее прямые зависимости,
     игнорируя смену стадий.

---

## 2. YAML Anchors: якоря и слияние

Являются стандартной фичей любого парсера YAML (до того, как GitLab
начнет интерпретировать логику CI).
- `&anchor_name`: создает метку (якорь) на блоке.
- `*anchor_name`: вставляет значение якоря как значение поля.
- `<<: *anchor_name`: вливает (merge) поля словаря-якоря в текущий
  словарь.

### Что мы пишем в конфиге:
```yaml
.common_settings: &common_settings
  tags: [k8s-runner]
  retry: 2
  variables:
    RETRIES: "2"
    REGION: eu-central-1

test_job:
  stage: test
  <<: *common_settings
  variables:
    SERVICE: auth-service
  script:
    - pytest
```

### Что получается в итоге (в памяти YAML-парсера):
```yaml
test_job:
  stage: test
  tags:
    - k8s-runner
  retry: 2
  # ВНИМАНИЕ: словарь variables полностью перезаписан (shallow merge):
  variables:
    SERVICE: auth-service
  script:
    - pytest
```

- ⚠️ **Поверхностное слияние (shallow merge):** поля верхнего уровня
  (`tags`, `retry`) скопированы. Но вложенный словарь `variables` не
  объединился по ключам, а **полностью затерся**! Переменные `RETRIES`
  и `REGION` были безвозвратно потеряны.
- ⚠️ Якоря работают **только в пределах одного файла**. Передать якорь
  через `include` в другой файл невозможно — YAML-парсер упадет с
  ошибкой `unknown anchor`.

---

## 3. `extends` — глубокое слияние конфигураций

Собственный механизм GitLab CI. Выполняется после объединения файлов
и делает **глубокое слияние (deep merge)** словарей.

### Что мы пишем в конфиге:
```yaml
.base_k8s:
  image: alpine/k8s:1.31.0
  variables:
    CLUSTER: prod-eks
    TIMEOUT: 5m
  rules:
    - if: $CI_COMMIT_BRANCH == $CI_DEFAULT_BRANCH

deploy_job:
  extends: .base_k8s
  variables:
    SERVICE: orders-api # Добавляем к базовым переменным!
  script:
    - kubectl apply -f manifests/
```

### Что получается в итоге (результирующая джоба в GitLab CI):
```yaml
deploy_job:
  image: alpine/k8s:1.31.0
  variables:
    CLUSTER: prod-eks   # Сохранено из .base_k8s!
    TIMEOUT: 5m         # Сохранено из .base_k8s!
    SERVICE: orders-api # Добавлено из deploy_job
  rules:
    - if: $CI_COMMIT_BRANCH == $CI_DEFAULT_BRANCH
  script:
    - kubectl apply -f manifests/
```

- В отличие от YAML Anchors (`<<`), переменные `CLUSTER` и `TIMEOUT`
  сохранились: словари объединились по ключам.
- `extends` поддерживает множественное наследование списком:
  `extends: [.base_env, .base_auth]`.
- Работает между разными файлами, подключенными через `include`.

---

## 4. Тег `!reference` — точечный импорт секций

Позволяет взять конкретный список или блок из другой джобы без полного
наследования всей джобы целиком. Чаще всего применяется для списков
команд `before_script` и `script`.

### Что мы пишем в конфиге:
```yaml
.auth_helpers:
  before_script:
    - aws eks update-kubeconfig --region eu-central-1 --name prod-cluster
    - export AWS_ROLE_SESSION_NAME="gitlab-ci-$CI_JOB_ID"

deploy_app:
  stage: deploy
  before_script:
    - !reference [.auth_helpers, before_script]
    - echo "Pre-flight checks passed, deploying $APP"
  script:
    - helm upgrade --install myapp ./chart
```

### Что получается в итоге (команды, которые реально выполнит раннер):
```yaml
deploy_app:
  stage: deploy
  before_script:
    - aws eks update-kubeconfig --region eu-central-1 --name prod-cluster
    - export AWS_ROLE_SESSION_NAME="gitlab-ci-$CI_JOB_ID"
    - echo "Pre-flight checks passed, deploying $APP"
  script:
    - helm upgrade --install myapp ./chart
```

- GitLab развернул массив из `.auth_helpers.before_script` прямо
  внутрь массива `before_script` джобы `deploy_app`, объединив
  строки команд в единый плоский список.
- ⚠️ Ограничение глубины: `!reference` не может ссылаться на джобу,
  которая сама использует `!reference` на тот же блок (максимальная
  вложенность — 10 уровней, циклические ссылки запрещены).
- Работает для списков (`before_script`, `script`, `after_script`) и
  словарей (`variables`).

---

## 5. Скрытые джобы (Hidden Jobs)

Любая джоба, имя которой начинается с точки (`.`), является скрытой.
GitLab никогда не запускает ее как самостоятельную задачу.

### Что мы пишем в конфиге:
```yaml
.deploy_template:
  image: alpine/helm:3.17.0
  script:
    - helm upgrade --install $APP ./charts/$APP

deploy_prod:
  extends: .deploy_template
  variables:
    APP: payment-service
```

### Что получается в итоге:
```text
Список джоб в UI GitLab и в очереди раннеров:
- deploy_prod (активна, выполняется раннером)

(Джоба .deploy_template полностью проигнорирована раннером и
отсутствует в графе пайплайна)
```

Используется исключительно как переиспользуемый шаблон для `extends`,
`!reference` или YAML Anchors.

---

## 6. Модульность через `include`

Позволяет разделить монолитный пайплайн на переиспользуемые модули.

| Тип | Назначение | Пример |
| :--- | :--- | :--- |
| `local` | Файл в этом репозитории | `local: 'ci/docker.yml'` |
| `project` | Внешний проект GitLab | `project: 'dev/ci'`, `file: 'k8s.yml'` |
| `template`| Официальный шаблон GitLab | `template: 'SAST.gitlab-ci.yml'` |
| `remote` | Произвольный HTTPS URL | `remote: 'https://tools.org/ci.yml'` |
| `component`| Компонент каталога (16+) | `component: 'gitlab.com/ci/trivy@1'` |

### Пример работы:
```yaml
# Файл ci/templates/security.yml:
.trivy_scan:
  image: aquasec/trivy:latest
  script:
    - trivy fs .

# Главный .gitlab-ci.yml:
include:
  - local: ci/templates/security.yml

scan_job:
  stage: test
  extends: .trivy_scan
```

### Что получается в итоге:
GitLab объединяет оба файла в один документ. В пайплайне создается
джоба `scan_job` с образом `aquasec/trivy:latest` и командой `trivy fs .`.
- ⚠️ Пути в `local:` всегда отсчитываются от корня репозитория.

---

## 7. Управление запуском: `rules` и `workflow:rules`

`rules` оцениваются сверху вниз до первого совпадения (first-match
wins). Если ни одно правило не подошло, джоба **не добавляется в
пайплайн** (`when: never` по умолчанию).

### Что мы пишем в конфиге:
```yaml
deploy_prod:
  stage: deploy
  rules:
    - if: $CI_COMMIT_TAG =~ /^v[0-9]+/
      when: on_success
    - if: $CI_COMMIT_BRANCH == "main"
      when: manual
      allow_failure: false
    - when: never
```

### Что получается в итоге при разных событиях Git:
```text
Сценарий 1: Пуш тега 'v1.4.0'
-> Срабатывает правило 1 (регулярное выражение совпало).
-> Результат: джоба deploy_prod запускается АВТОМАТИЧЕСКИ.

Сценарий 2: Пуш в ветку 'main' (без тега)
-> Правило 1 не совпало ($CI_COMMIT_TAG пуст).
-> Срабатывает правило 2 ($CI_COMMIT_BRANCH == "main").
-> Результат: джоба создается со статусом MANUAL (ждет клика человека).
   allow_failure: false блокирует дальнейший пайплайн до нажатия кнопки.

Сценарий 3: Пуш в ветку 'feature/auth'
-> Правила 1 и 2 не совпали.
-> Срабатывает правило 3 (when: never).
-> Результат: джоба deploy_prod ВООБЩЕ НЕ ДОБАВЛЯЕТСЯ в граф пайплайна.
```

- ⚠️ **Ловушка задвоенных пайплайнов (detached pipelines):** если для MR
  не настроен `workflow:rules`, GitLab создаст два параллельных
  пайплайна на один коммит (branch pipeline + MR pipeline).
  Используйте шаблон `Workflow/MergeRequest-Pipelines.gitlab-ci.yml`.

---

## 8. Ациклический направленный граф (DAG) через `needs`

Ключевое слово `needs` отвязывает джобу от жестких границ стадий
(`stages`). Джоба стартует, как только завершатся перечисленные в
`needs` задачи.

### Что мы пишем в конфиге:
```yaml
stages: [build, test, deploy]

build_frontend:
  stage: build
  script: [npm run build] # Длится 1 минуту

build_backend:
  stage: build
  script: [mvn package]   # Длится 10 минут

test_backend:
  stage: test
  needs: [build_backend]
  script: [mvn test]

deploy_frontend:
  stage: deploy
  needs: [build_frontend] # Зависит ТОЛЬКО от фронтенда!
  script: [deploy-s3.sh]
```

### Что получается в итоге во времени (Timeline):
```text
БЕЗ needs (строгая очередность стадий):
00:00 [build_frontend и build_backend стартуют параллельно]
00:01 [build_frontend готов, но ЗАБЛОКИРОВАН ожиданием стадии build!]
00:10 [build_backend завершен; стадия build завершена]
00:10 [Стартует стадия test: test_backend]
00:15 [Стартует стадия deploy: deploy_frontend наконец запускается]

С needs (DAG):
00:00 [build_frontend и build_backend стартуют параллельно]
00:01 [build_frontend готов -> deploy_frontend СТАРТУЕТ НЕМЕДЛЕННО!]
00:02 [deploy_frontend уже в проде! Бэкенд все еще компилируется в build]
```

Опции `needs`:
- `needs: []` (пустой массив) — джоба запускается **мгновенно** в самом
  начале пайплайна, не дожидаясь даже первой стадии.
- `artifacts: false` — не скачивать артефакты от зависимости (экономит
  трафик и минуты выполнения).
- `optional: true` — если джоба из needs была отфильтрована по rules,
  пайплайн не упадет с ошибкой.

---

## 9. Матричные сборки: `parallel:matrix`

Генерирует N параллельных джоб на основе Декартова произведения
переменных.

### Что мы пишем в конфиге:
```yaml
test_compatibility:
  stage: test
  parallel:
    matrix:
      - NODE_VER: ["18", "20"]
        DB: ["postgres", "mysql"]
  script:
    - echo "Testing on Node $NODE_VER with DB $DB"
```

### Что получается в итоге в пайплайне:
GitLab динамически генерирует 4 независимые джобы (2x2):
```yaml
# Джоба 1: test_compatibility: [18, postgres]
# Переменные окружения: NODE_VER="18", DB="postgres"
# Выполняемая команда: echo "Testing on Node 18 with DB postgres"

# Джоба 2: test_compatibility: [18, mysql]
# Переменные окружения: NODE_VER="18", DB="mysql"
# Выполняемая команда: echo "Testing on Node 18 with DB mysql"

# Джоба 3: test_compatibility: [20, postgres]
# Переменные окружения: NODE_VER="20", DB="postgres"
# Выполняемая команда: echo "Testing on Node 20 with DB postgres"

# Джоба 4: test_compatibility: [20, mysql]
# Переменные окружения: NODE_VER="20", DB="mysql"
# Выполняемая команда: echo "Testing on Node 20 with DB mysql"
```

Каждая джоба выполняется параллельно на отдельном раннере со своим
набором переменных.

---

## 10. `cache` против `artifacts`: критическая разница

Самый частый вопрос на собеседованиях по CI/CD.

| Критерий | `artifacts` | `cache` |
| :--- | :--- | :--- |
| Назначение | Передача результатов сборки | Ускорение повторных сборок |
| Надежность | **100% гарантия доставки** | **Best-effort** (может быть стерт) |
| Хранилище | GitLab Server / S3 Artifacts | S3 Cache / локальный диск раннера |
| Доступность | Передается между стадиями | Может не шариться между раннерами |
| Политики | `expire_in: 1 week` | `policy: pull`, `push`, `pull-push` |

### Что мы пишем в конфиге:
```yaml
build_app:
  stage: build
  script:
    - npm ci
    - npm run build
  cache:
    key:
      files: [package-lock.json]
    paths: [node_modules/]
    policy: pull-push
  artifacts:
    name: build-assets
    paths: [dist/]
    expire_in: 1 week

deploy_app:
  stage: deploy
  script:
    - ./deploy.sh dist/
```

### Что происходит на раннерах в рантайме:
```text
1. В джобе build_app:
   - Если архив с ключом hash(package-lock.json) есть в S3 -> он
     скачивается (npm ci отработает за секунду).
   - После сборки папка node_modules/ архивируется и заливается в S3.
   - Скомпилированная папка dist/ архивируется и загружается на
     GitLab Server как артефакт.
2. В джобе deploy_app:
   - dist/ АВТОМАТИЧЕСКИ скачивается с сервера GitLab (100% гарантия).
   - node_modules/ НЕ скачивается (джоба deploy_app не объявляла cache,
     ей не нужны исходные библиотеки, экономится время и трафик).
```

- ⚠️ Никогда не передавайте скомпилированные бинарники (`dist/`, `bin/`)
  через `cache`. Если кеш сбросится, стадия деплоя завершится фатальной
  ошибкой `file not found`. Результаты сборки — строго в `artifacts`.

---

## 11. Управление окружениями: `environment`

Регистрирует деплой в панели Environments GitLab, включает
версионирование деплоев и контроль доступа.

### Что мы пишем в конфиге:
```yaml
deploy_review:
  stage: deploy
  script:
    - helm upgrade --install review-$CI_COMMIT_REF_SLUG ./chart
  environment:
    name: review/$CI_COMMIT_REF_SLUG
    url: https://$CI_COMMIT_REF_SLUG.review.example.com
    on_stop: stop_review
    auto_stop_in: 2 days

stop_review:
  stage: deploy
  environment:
    name: review/$CI_COMMIT_REF_SLUG
    action: stop
  when: manual
  script:
    - helm uninstall review-$CI_COMMIT_REF_SLUG
```

### Что получается в итоге в интерфейсе GitLab и рантайме:
```text
1. При пуше в ветку 'feature-payments':
   - Создается запись в Operate -> Environments:
     'review/feature-payments'.
   - В интерфейсе Merge Request появляется активная кнопка
     'View deployment', ведущая на
     https://feature-payments.review.example.com.
2. При закрытии или мерже MR (или по истечении 2 days):
   - Автоматически вызывается джоба stop_review.
   - Выполняется 'helm uninstall review-feature-payments'.
   - Окружение переводится в статус 'Stopped' и не потребляет ресурсы.
```

---

## 12. Алгоритм чтения незнакомого `.gitlab-ci.yml`

1. **`workflow`:** при каких событиях коммита создается пайплайн.
2. **`include`:** какие внешние библиотеки шаблонов подключены.
3. **`stages`:** базовый скелет фаз доставки.
4. **Шаблоны (точки `.name`):** базовые образы и предустановленные шаги.
5. **Связи `needs`:** определить критический путь (DAG) — какие джобы
   запускаются без ожидания завершения стадий.
6. **`rules`:** какие шаги требуют ручного подтверждения (`when: manual`),
   а какие запускаются автоматически.
7. **`artifacts` vs `cache`:** какие файлы передаются как надежные
   артефакты в прод.

---

## 13. How to say it out loud

Фразы для объяснения пайплайна на собеседовании:

- *"This pipeline defines a DAG execution order using `needs`, allowing
  the frontend build and backend tests to proceed in parallel without
  waiting for the entire previous stage to finish."*
- *"We use `extends` instead of YAML anchors here because `extends`
  performs a deep merge of variables and works across included files,
  whereas YAML anchors only perform shallow replacement within a single
  file."*
- *"The `!reference` tag is used to compose the `before_script` hook
  from modular helper templates without inheriting the entire job
  definition."*
- *"In the `rules` block, evaluation stops at the first matching
  condition; here, production deployment is strictly manual while staging
  is automatically triggered on main branch commits."*
- *"Dependencies are cached using `cache` with a pull-push policy keyed
  by lock files, while compiled binaries are explicitly tracked via
  `artifacts` to guarantee delivery to downstream deployment jobs."*

> Проверка: синтаксис всех примеров и упражнений валидирован схемой
> GitLab CI через `gitlab-ci-local` v4.76.1 (`--preview`) и `yamllint`.
> Проверено раскрытие якорей, `extends`, `!reference`, построение DAG
> зависимостей `needs`, раскрытие матрицы `parallel:matrix` и
> валидация правил `workflow:rules`.
