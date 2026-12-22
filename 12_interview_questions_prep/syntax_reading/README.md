# Практика чтения синтаксиса на собеседованиях

Единый каталог материалов для отработки технической секции
собеседования: «Посмотрите на этот конфиг и расскажите, что здесь
происходит».

Каждый раздел содержит:
- **`SYNTAX.md`** — справочник по тонкостям языка и директивам с
  примерами того, что именно происходит под капотом (рантайм, ядро,
  API, парсер).
- **`03_exercises/`** — реалистичные боевые файлы на 20–40 строк БЕЗ
  комментариев (для тренировки чтения «вслепую»).
- **`04_exercises_answers/`** — детальный построчный разбор логики и
  поведения рантайма.
- **"How to say it out loud"** — готовые профессиональные фразы на
  английском языке для объяснения файла интервьюеру.

---

## Навигатор по темам

| Домен | Инструмент / Тема | Ключевые конструкции | Ссылка |
| :--- | :--- | :--- | :--- |
| **Kubernetes** | Helm 3 | `define`, `include`, `nindent`, `lookup` | [02_helm](../../4_kubernetes/07_manifests_management/02_helm/05_syntax_reading/) |
| **IaC** | Terraform / Tofu | `for_each`, `dynamic`, `lifecycle`, `moved` | [01_terraform_core](../../5_iac/01_terraform_core/05_syntax_reading/) |
| **CI/CD** | GitLab CI | `extends`, `!reference`, `needs` DAG, `matrix` | [02_gitlab_ci](../../6_cicd/02_gitlab_ci/05_syntax_reading/) |
| **IaC** | Ansible | Jinja2, `loop`, `when`, `handlers`, `vars` | [06_ansible](../../5_iac/06_ansible/05_syntax_reading/) |
| **Kubernetes** | Workloads Manifests | probes, CPU CFS quota, affinity, RBAC | [02_workloads](../../4_kubernetes/02_workloads/05_syntax_reading/) |
| **Контейнеры** | Dockerfile | multi-stage, layer cache, exec form, non-root | [07_dockerfile](../../3_containers/07_dockerfile_best_practices/05_syntax_reading/) |
| **Мониторинг** | Prometheus PromQL | `rate`, `histogram_quantile`, `for`, rules | [02_metrics](../../8_observability/02_metrics_prometheus/05_syntax_reading/) |
| **CI/CD** | GitHub Actions | `concurrency`, `matrix`, `workflow_call`, OIDC | [03_github_actions](../../6_cicd/03_github_actions/05_syntax_reading/) |

---

## Универсальный алгоритм ответа на собеседовании

Когда вам показывают незнакомый файл конфигурации на экране:

1. **Архитектурный контекст (1 предложение):**
   Назовите инструмент, тип ресурса и назначение файла.
   *(«This is a multi-stage Dockerfile for a Go API service compiled
   with distroless runtime...»)*
2. **Критический путь и ключевые механизмы (2–3 предложения):**
   Укажите на нетривиальные директивы (DAG зависимости, условия `rules`,
   политики безопасности, квантили или выравнивание зон).
   *(«It uses OpenID Connect to assume an AWS IAM role, eliminating
   static access keys...»)*
3. **Подвохи и граничные случаи (Gotchas):**
   Обратите внимание интервьюера на детали: exec-форма у `ENTRYPOINT` для
   PID 1, shallow-merge при использовании YAML anchors `<<`, или
   риск каскадного падения при некорректном `livenessProbe`.
