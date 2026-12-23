# Стенд 03. Три классические Linux VM без Kubernetes (`libvirt`)

Стенд из трех раздельных виртуальных машин Ubuntu 24.04 в сети
`192.168.200.0/24` для отработки системного администрирования,
PostgreSQL, S3-бэкапов, Nginx TLS, Ansible и GitLab/Gitea CI:

- **`vm-git` (`192.168.200.11`):** Gitea (`:3000`, по умолчанию) или
  полный GitLab CE Omnibus (`:80` при `git_flavor = "gitlab"`).
- **`vm-data` (`192.168.200.12`):** PostgreSQL 17 (`appdb` + `appuser`)
  и MinIO S3 (`:9000` / консоль `:9001`) с автосозданными бакетами
  `backups` и `tfstate`.
- **`vm-app` (`192.168.200.13`):** Nginx с HTTPS, systemd-сервис
  `lab-backend.service` (проверяющий TCP-доступность PostgreSQL),
  VictoriaMetrics (`:8428`, собирает `node_exporter` со всех трех VM) и
  Grafana (`:3000` с преднастроенным datasource VictoriaMetrics).

## Запуск одной командой

```bash
test -f ~/.ssh/lab_key || ssh-keygen -t ed25519 -f ~/.ssh/lab_key -N ""
tofu init
tofu apply
```

После старта сразу готовы `generated/inventory.ini` для Ansible и
`generated/ssh_config` для быстрого входа по имени хоста:

```bash
tofu output service_urls
tofu output -json credentials | jq .
ssh -F generated/ssh_config vm-app 'curl -sk https://127.0.0.1 | jq .'
ansible all -i generated/inventory.ini -m ping
```

## Удаление стенда

```bash
tofu destroy
```
