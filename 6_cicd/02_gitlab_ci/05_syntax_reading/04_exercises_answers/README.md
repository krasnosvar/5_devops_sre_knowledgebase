# Ответы — Чтение синтаксиса GitLab CI

Все ответы соответствуют упражнениям из
[`../03_exercises/README.md`](../03_exercises/README.md).
Синтаксис и раскрытие шаблонов валидированы утилитой `gitlab-ci-local`.

---

## 01 — Наследование: Anchors, extends и !reference

### Построчный разбор

```yaml
1:  stages:
2:    - test
3:    - deploy
4:  
5:  .common_tags: &common_tags              # YAML Anchor для словаря
6:    tags:
7:      - aws-eks-runner
8:    timeout: 15m
9:  
10: .base_k8s:                              # Скрытая джоба-шаблон
11:   image: alpine/k8s:1.31.0
12:   variables:
13:     KUBECONFIG: /etc/deploy/kubeconfig
14:   before_script:
15:     - kubectl version --client
16: 
17: .auth_scripts:                          # Шаблон фрагментов скрипта
18:   before_script:
19:     - aws eks update-kubeconfig --region eu-central-1 --name orders-cluster
20: 
21: helm_lint:
22:   stage: test
23:   <<: *common_tags                      # Слияние YAML Anchor
24:   image: alpine/helm:3.17.0
25:   script:
26:     - helm lint deploy/chart
27: 
28: deploy_service:
29:   stage: deploy
30:   extends: .base_k8s                    # Глубокое наследование GitLab
31:   <<: *common_tags                      # Слияние тегов и таймаута
32:   variables:
33:     APP_NAME: orders-api
34:     REPLICAS: "3"
35:   before_script:
36:     - !reference [.auth_scripts, before_script] # Точечный импорт шага 1
37:     - !reference [.base_k8s, before_script]     # Точечный импорт шага 2
38:   script:
39:     - helm upgrade --install $APP_NAME deploy/chart --set replicaCount=$REPLICAS
```

### Ответы на вопросы

1. **Теги и таймаут в `helm_lint`:**
   - Благодаря `<<: *common_tags` парсер YAML раскрывает поля в теле
     джобы: `tags: [aws-eks-runner]` и `timeout: 15m`.
2. **Переменные и слияние словарей (`extends` vs `<<`):**
   - Переменная `KUBECONFIG: /etc/deploy/kubeconfig` **сохранится**.
   - Механизм `extends: .base_k8s` выполняет **глубокое слияние (deep
     merge)** словаря `variables`. Итоговый словарь содержит:
     `KUBECONFIG`, `APP_NAME` и `REPLICAS`.
   - Если бы мы использовали YAML Anchor `<<: *base_k8s`, то парсер YAML
     выполнил бы **поверхностное слияние (shallow merge)**: локальный
     блок `variables` полностью затер бы родительский блок, и переменная
     `KUBECONFIG` была бы безвозвратно потеряна.
3. **Порядок выполнения в `before_script`:**
   - Директива `!reference` последовательно вставляет массивы строк:
     1. `aws eks update-kubeconfig --region eu-central-1 --name orders-cluster`
     2. `kubectl version --client`
   - Только после этого стартует блок `script` с `helm upgrade`.
4. **Скрытые джобы:**
   - Все три блока (`.common_tags`, `.base_k8s`, `.auth_scripts`)
     начинаются с точки `.`. GitLab расценивает их как скрытые джобы и
     никогда не создает для них задачи в пайплайне.

### How to say it out loud

> *"The `deploy_service` job uses `extends` to inherit from `.base_k8s`,
> which guarantees a deep merge of environment variables so `KUBECONFIG`
> is preserved alongside job-specific variables. For the prerequisite
> setup, it uses `!reference` tags to stitch together authentication and
> version validation steps into a unified `before_script` array without
> repeating shell snippets."*

---

## 02 — Граф DAG: workflow, rules и needs (`02_workflow_rules_needs_dag/`)

### Построчный разбор

```yaml
1:  workflow:
2:    rules:
3:      - if: $CI_PIPELINE_SOURCE == "merge_request_event"
4:      - if: $CI_COMMIT_BRANCH == $CI_DEFAULT_BRANCH
5:      - if: $CI_COMMIT_TAG
6:  
7:  stages:
8:    - lint
9:    - build
10:   - test
11:   - release
12: 
13: lint_code:
14:   stage: lint
15:   image: golangci/golangci-lint:v1.64
16:   script: [golangci-lint run ./...]
17: 
18: build_binary:
19:   stage: build
20:   image: golang:1.24-alpine
21:   needs: []                             # Запуск немедленно!
22:   artifacts:
23:     paths: [bin/orders-api]
24:     expire_in: 2 hours
25:   script: [CGO_ENABLED=0 go build -o bin/orders-api ./cmd/api]
26: 
27: unit_test:
28:   stage: test
29:   image: golang:1.24-alpine
30:   needs: []                             # Запуск немедленно!
31:   script: [go test -v -cover ./...]
32: 
33: publish_image:
34:   stage: release
35:   image: docker:24.0.5
36:   needs:
37:     - job: build_binary
38:       artifacts: true                   # Скачиваем бинарник
39:     - job: unit_test
40:       artifacts: false                  # Не качаем лишнее
41:   rules:
42:     - if: $CI_COMMIT_TAG
43:       when: on_success                  # Автоматически на релизный тег
44:     - if: $CI_COMMIT_BRANCH == $CI_DEFAULT_BRANCH
45:       when: manual                      # Вручную по кнопке на main
46:       allow_failure: true
47:   script:
48:     - docker build -t $CI_REGISTRY_IMAGE:$CI_COMMIT_REF_SLUG .
49:     - docker push $CI_REGISTRY_IMAGE:$CI_COMMIT_REF_SLUG
```

### Ответы на вопросы

1. **Поведение `workflow:rules`:**
   - Пайплайн запускается ТОЛЬКО:
     1. При создании/обновлении Merge Request (`merge_request_event`).
     2. При коммите в ветку по умолчанию (`main` или `master`).
     3. При пуше Git-тега (`v1.0.0`).
   - Если разработчик запушит коммит в рабочую ветку `feature/auth` без
     созданного Merge Request, пайплайн **вообще не будет создан**.
2. **Параллельный запуск через `needs: []`:**
   - Обе джобы (`build_binary` и `unit_test`) имеют `needs: []`.
   - Они стартуют **одновременно и сразу** при создании пайплайна
     параллельно с `lint_code`. Они не ждут завершения стадии `lint`.
3. **Запуск `publish_image`:**
   - Джоба `publish_image` стартует сразу, как только завершатся обе ее
     прямые зависимости: `build_binary` и `unit_test`.
   - Она скачает артефакт с бинарником из `build_binary` (`artifacts:
     true`), но пропустит скачивание артефактов из `unit_test`
     (`artifacts: false`).
4. **Поведение на теге против `main`:**
   - При пуше тега (`$CI_COMMIT_TAG`): срабатывает первое правило
     `when: on_success` — сборка и публикация Docker-образа происходят
     **автоматически**.
   - При пуше в дефолтную ветку (`main`): срабатывает второе правило
     `when: manual` — джоба переходит в состояние ожидания ручного
     подтверждения инженером (кнопка Play в интерфейсе GitLab).

### How to say it out loud

> *"This pipeline uses a DAG execution model where `build_binary` and
> `unit_test` define empty `needs` arrays, allowing them to spin up
> immediately alongside the linter instead of waiting for the `lint`
> stage to conclude. The release job explicitly requests artifacts from the
> build job while setting `artifacts: false` for the unit test job to save
> bandwidth and reduce runner initialization time."*

---

## 03 — Матричный деплой и окружения (`03_matrix_environments_k8s/`)

### Построчный разбор

```yaml
1:  deploy_multi_env:
2:    stage: deploy
3:    image: alpine/k8s:1.31.0
4:    needs: [build_push]
5:    parallel:
6:      matrix:                             # Матрица 2x2 = 4 джобы
7:        - CLUSTER_ENV: [staging, production]
8:          AWS_REGION: [eu-central-1, eu-west-1]
9:    environment:
10:     name: $CLUSTER_ENV/$AWS_REGION
11:     url: https://$CLUSTER_ENV-$AWS_REGION.example.com
12:     on_stop: stop_env
13:   script:
14:     - aws eks update-kubeconfig --region $AWS_REGION --name $CLUSTER_ENV-cluster
15:     - kubectl set image deployment/api api=$ECR_REGISTRY/api:$CI_COMMIT_SHORT_SHA
16:   rules:
17:     - if: $CLUSTER_ENV == "production"
18:       when: manual                      # Прод только руками
19:     - when: on_success                  # Стейджинг автоматически
```

### Ответы на вопросы

1. **Количество джоб из матрицы:**
   - Матрица формирует 4 независимые джобы деплоя:
     1. `deploy_multi_env: [staging, eu-central-1]`
     2. `deploy_multi_env: [staging, eu-west-1]`
     3. `deploy_multi_env: [production, eu-central-1]`
     4. `deploy_multi_env: [production, eu-west-1]`
2. **Условия запуска (manual vs automatic):**
   - Секция `rules` вычисляется для каждого инстанса матрицы отдельно.
   - Обе джобы для `staging` совпадут с правилом `when: on_success` и
     стартуют **автоматически** после завершения `build_push`.
   - Обе джобы для `production` совпадут с первым правилом `when: manual`
     и потребуют **ручного нажатия кнопки**.
3. **Связка `on_stop` и `action: stop`:**
   - `on_stop: stop_env` привязывает к окружению задачу по его
     деактивации/остановке.
   - Когда оператор в интерфейсе GitLab нажимает кнопку «Stop» напротив
     окружения `staging/eu-central-1`, GitLab автоматически запускает
     связанную джобу `stop_env` с теми же переменными окружения, где
     выполняется масштабирование подов в 0 (`--replicas=0`).
4. **Доступность остановки:**
   - Джоба `stop_env` защищена правилом: `if: $CLUSTER_ENV == "staging"`.
   - Соответственно, кнопка остановки будет доступна только для
     стейджинг-окружений, защищая продакшн от случайного выключения.

### How to say it out loud

> *"The deployment stage leverages a `parallel:matrix` block to deploy
> concurrently across staging and production in both Frankfurt and Ireland
> AWS regions. The rule evaluation applies on a per-matrix-job basis, so
> staging targets deploy automatically while production targets remain in
> a manual state until approved."*

---

## 04 — Модульный include, cache и artifacts (`04_include_cache_artifacts/`)

### Ответы на вопросы

1. **Разрешение пути в `include: - local:`:**
   - Директива `local:` всегда указывает путь относительно **корня Git
     репозитория**. GitLab CI загружает содержимое файла `ci/build.yml`
     и вливает его описания джоб в общее дерево пайплайна на этапе
     препроцессинга.
2. **`policy: pull-push` vs `policy: pull`:**
   - В джобе `build_service` используется `pull-push`: она скачивает
     существующий кеш зависимостей (`pull`), компилирует проект, а затем
     загружает обновленные библиотеки в кеш (`push`).
   - В джобе `docker_package` используется `policy: pull`: ей нужны
     файлы из кеша только для чтения. Она не тратит трафик и процессорное
     время раннера на архивацию и повторную отправку неизменившегося кеша
     обратно в хранилище.
3. **`artifacts` для `.jar` против `cache` для `.m2/repository/`:**
   - **`artifacts`** гарантируют 100% сохранение файла на центральном
     сервере GitLab. Скомпилированный бинарник (`target/*.jar`) обязан
     быть доставлен в джобу сборки контейнера.
   - **`cache`** работает по принципу best-effort: если раннер сменится,
     кеш может отсутствовать, и сборщик просто заново скачает зависимости
     из интернета.
   - *Если поменять их местами:* при случайной очистке кеша раннером
     джоба `docker_package` завершится с фатальной ошибкой `target/*.jar
     not found`, и сборка контейнера упадет.
4. **Секция `reports: junit`:**
   - Парсит стандартные XML-отчеты тестирования (Surefire/JUnit).
   - Результаты тестов отображаются прямо в интерфейсе Merge Request
     в GitLab: какие тесты упали, время выполнения и стек вызовов без
     необходимости скачивать и открывать архивы логов.

### How to say it out loud

> *"We split persistence into cache and artifacts based on reliability
> requirements. Third-party Maven dependencies are stored in `cache` with
> a pull-push policy to optimize build velocity, whereas the resulting JAR
> artifact is strictly declared under `artifacts` to ensure it is
> deterministically passed to the downstream Docker packaging step."*
