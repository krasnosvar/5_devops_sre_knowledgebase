# Стенд 01. Локальная Kubernetes-платформа в Docker (`kind` + Helm)

Быстрый полноценный кластер Kubernetes (1 control-plane + 2 worker) с
Ingress-NGINX, PostgreSQL, Redis, Gitea (или GitLab CE), ArgoCD,
мониторингом VictoriaMetrics + Grafana и тестовым приложением.

## Запуск одной командой

```bash
tofu init
tofu apply
```

Посмотреть готовые ссылки на сервисы и сгенерированные пароли:

```bash
tofu output service_urls
tofu output -json credentials | jq .
export KUBECONFIG="$(tofu output -raw kubeconfig_path)"
kubectl get nodes,pods -A
```

## Гибкая настройка (`terraform.tfvars`)

Скопируйте `terraform.tfvars.example` в `terraform.tfvars` и включите
только нужные подсистемы:
- `git_flavor = "gitea"` (~150 МБ ОЗУ, по умолчанию), `"gitlab"` (требует
  32+ ГБ ОЗУ на хосте) или `"none"`;
- `enable_argocd = true | false`;
- `enable_postgres = true | false`;
- `enable_monitoring = true | false`;
- `demo_app_image` - можно заменить на локально собранный образ из
  `../../05_capstone_project/` (загрузив его через
  `kind load docker-image my-shortener:dev --name sre-platform`).

## Удаление стенда

```bash
tofu destroy
```
