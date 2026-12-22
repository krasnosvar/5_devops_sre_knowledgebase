# Упражнения — Чтение синтаксиса GitLab CI

Все упражнения содержат конфигурации `.gitlab-ci.yml` без комментариев.
Ваша задача — прочитать код с листа и ответить на вопросы так, как это
требуется на техническом собеседовании.

---

## 01 — Наследование: Anchors, extends и !reference

Откройте [`01_anchors_extends_reference/.gitlab-ci.yml`](./01_anchors_extends_reference/.gitlab-ci.yml):

```yaml
stages:
  - test
  - deploy

.common_tags: &common_tags
  tags:
    - aws-eks-runner
  timeout: 15m

.base_k8s:
  image: alpine/k8s:1.31.0
  variables:
    KUBECONFIG: /etc/deploy/kubeconfig
  before_script:
    - kubectl version --client

.auth_scripts:
  before_script:
    - aws eks update-kubeconfig --region eu-central-1 --name orders-cluster

helm_lint:
  stage: test
  <<: *common_tags
  image: alpine/helm:3.17.0
  script:
    - helm lint deploy/chart

deploy_service:
  stage: deploy
  extends: .base_k8s
  <<: *common_tags
  variables:
    APP_NAME: orders-api
    REPLICAS: "3"
  before_script:
    - !reference [.auth_scripts, before_script]
    - !reference [.base_k8s, before_script]
  script:
    - helm upgrade --install $APP_NAME deploy/chart --set replicaCount=$REPLICAS
```

**Вопросы для проверки:**
1. Какие теги раннера (`tags`) и какой таймаут получит джоба `helm_lint`?
   Как сработал оператор `<<: *common_tags`?
2. В джобе `deploy_service` объявлен блок `variables: { APP_NAME: ...,
   REPLICAS: ... }`. Сохранится ли переменная `KUBECONFIG` из `.base_k8s`?
   Что произошло бы, если бы вместо `extends: .base_k8s` использовался
   YAML Anchor `<<: *base_k8s`?
3. В каком точно порядке выполнятся команды в блоке `before_script`
   джобы `deploy_service`? Как отработал тег `!reference`?
4. Будут ли джобы `.common_tags`, `.base_k8s` и `.auth_scripts`
   отображаться в UI пайплайна GitLab как отдельные исполняемые задачи?

---

## 02 — Граф DAG: workflow, rules и needs (`02_workflow_rules_needs_dag/`)

Откройте [`02_workflow_rules_needs_dag/.gitlab-ci.yml`](./02_workflow_rules_needs_dag/.gitlab-ci.yml):

```yaml
workflow:
  rules:
    - if: $CI_PIPELINE_SOURCE == "merge_request_event"
    - if: $CI_COMMIT_BRANCH == $CI_DEFAULT_BRANCH
    - if: $CI_COMMIT_TAG

stages:
  - lint
  - build
  - test
  - release

lint_code:
  stage: lint
  image: golangci/golangci-lint:v1.64
  script:
    - golangci-lint run ./...

build_binary:
  stage: build
  image: golang:1.24-alpine
  needs: []
  artifacts:
    paths:
      - bin/orders-api
    expire_in: 2 hours
  script:
    - CGO_ENABLED=0 go build -o bin/orders-api ./cmd/api

unit_test:
  stage: test
  image: golang:1.24-alpine
  needs: []
  script:
    - go test -v -cover ./...

publish_image:
  stage: release
  image: docker:24.0.5
  needs:
    - job: build_binary
      artifacts: true
    - job: unit_test
      artifacts: false
  rules:
    - if: $CI_COMMIT_TAG
      when: on_success
    - if: $CI_COMMIT_BRANCH == $CI_DEFAULT_BRANCH
      when: manual
      allow_failure: true
  script:
    - docker build -t $CI_REGISTRY_IMAGE:$CI_COMMIT_REF_SLUG .
    - docker push $CI_REGISTRY_IMAGE:$CI_COMMIT_REF_SLUG
```

**Вопросы для проверки:**
1. При каких условиях вообще будет создан данный пайплайн
   согласно `workflow:rules`? Создастся ли пайплайн при пуше в
   произвольную ветку `feature/auth` без открытого Merge Request?
2. В какой момент стартуют джобы `build_binary` и `unit_test`? Будут
   ли они ждать завершения джобы `lint_code` из стадии `lint`?
3. Когда запустится джоба `publish_image`? Будет ли она скачивать
   артефакты из джобы `unit_test`?
4. Как ведет себя джоба `publish_image` при пуше коммита в `main` по
   сравнению с пушем Git-тега (`git push origin v1.0.0`)?

---

## 03 — Матричный деплой и окружения (`03_matrix_environments_k8s/`)

Откройте [`03_matrix_environments_k8s/.gitlab-ci.yml`](./03_matrix_environments_k8s/.gitlab-ci.yml):

```yaml
stages:
  - build
  - deploy
  - cleanup

build_push:
  stage: build
  image: amazon/aws-cli:2.15.0
  script:
    - aws ecr get-login-password | docker login --username AWS --password-stdin $ECR_REGISTRY
    - docker build -t $ECR_REGISTRY/api:$CI_COMMIT_SHORT_SHA .
    - docker push $ECR_REGISTRY/api:$CI_COMMIT_SHORT_SHA

deploy_multi_env:
  stage: deploy
  image: alpine/k8s:1.31.0
  needs:
    - job: build_push
  parallel:
    matrix:
      - CLUSTER_ENV: [staging, production]
        AWS_REGION: [eu-central-1, eu-west-1]
  environment:
    name: $CLUSTER_ENV/$AWS_REGION
    url: https://$CLUSTER_ENV-$AWS_REGION.example.com
    on_stop: stop_env
  script:
    - aws eks update-kubeconfig --region $AWS_REGION --name $CLUSTER_ENV-cluster
    - kubectl set image deployment/api api=$ECR_REGISTRY/api:$CI_COMMIT_SHORT_SHA
  rules:
    - if: $CLUSTER_ENV == "production"
      when: manual
    - when: on_success

stop_env:
  stage: cleanup
  image: alpine/k8s:1.31.0
  needs: []
  environment:
    name: $CLUSTER_ENV/$AWS_REGION
    action: stop
  rules:
    - if: $CLUSTER_ENV == "staging"
      when: manual
  script:
    - kubectl scale deployment/api --replicas=0
```

**Вопросы для проверки:**
1. Сколько всего джоб деплоя сгенерирует блок `parallel:matrix` в
   стадии `deploy`? С какими комбинациями переменных?
2. Какие из этих сгенерированных джоб запустятся автоматически, а какие
   потребуют нажатия кнопки (manual)?
3. Как работает связка `on_stop: stop_env` и `action: stop` в секции
   `environment`?
4. Для какого окружения станет доступна кнопка ручной остановки окружения
   в `stop_env`?

---

## 04 — Модульный include, cache и artifacts (`04_include_cache_artifacts/`)

Откройте [`04_include_cache_artifacts/.gitlab-ci.yml`](./04_include_cache_artifacts/.gitlab-ci.yml)
и [`ci/build.yml`](./04_include_cache_artifacts/ci/build.yml):

```yaml
# .gitlab-ci.yml
stages:
  - build
  - containerize

include:
  - local: ci/build.yml

docker_package:
  stage: containerize
  image: docker:24.0.5
  needs:
    - job: build_service
      artifacts: true
  cache:
    key:
      files:
        - pom.xml
    paths:
      - .m2/repository/
    policy: pull
  script:
    - docker build -t app:$CI_COMMIT_SHA .
    - ls -lh target/*.jar
```

```yaml
# ci/build.yml
.maven_cache:
  cache:
    key:
      files:
        - pom.xml
    paths:
      - .m2/repository/
    policy: pull-push

build_service:
  extends: .maven_cache
  stage: build
  image: maven:3.9-eclipse-temurin-21
  variables:
    MAVEN_OPTS: "-Dmaven.repo.local=.m2/repository"
  artifacts:
    name: "$CI_JOB_NAME-$CI_COMMIT_REF_SLUG"
    paths:
      - target/*.jar
    reports:
      junit: target/surefire-reports/TEST-*.xml
    expire_in: 3 days
  script:
    - mvn clean package -DskipTests=false
```

**Вопросы для проверки:**
1. Как разрешается путь в директиве `include: - local: ci/build.yml`?
2. В чём разница между `policy: pull-push` в джобе `build_service` и
   `policy: pull` в джобе `docker_package`? Зачем ограничивать политику
   до `pull`?
3. Почему файл `target/*.jar` передается через `artifacts`, а каталог
   `.m2/repository/` сохраняется через `cache`? Что произойдет, если
   поменять их местами?
4. Что делает секция `reports: junit` в артефактах? Где в GitLab можно
   увидеть эти результаты?
