# 06. Готовые рабочие стенды одной командой (`tofu apply`)

В отличие от базовых шаблонов из `02_local_vms/` и `03_local_k8s/`, где
поднимаются только "голые" виртуальные машины или пустой кластер, в этом
разделе собраны **полностью сконфигурированные стенды с готовыми
сервисами** (Ingress, PostgreSQL, MinIO S3, Gitea / GitLab, ArgoCD,
мониторинг VictoriaMetrics + Grafana и тестовое приложение).

Любой стенд разворачивается с нуля двумя командами:

```bash
tofu init
tofu apply
```

И полностью удаляется без хвостов одной командой `tofu destroy`.
Совместимо как с `tofu` (OpenTofu >= 1.7), так и с `terraform`.

## Какой стенд выбрать

- **[01_kind_platform](./01_kind_platform/) - Быстрый Kubernetes-стенд в
  Docker (3-4 ГБ ОЗУ, старт 90 сек):**
  кластер `kind` (1 master + 2 worker) + Ingress-NGINX
  (`*.127.0.0.1.nip.io:8080`) + PostgreSQL + Redis + Gitea (или GitLab)
  + ArgoCD + VictoriaMetrics/Grafana + демо-приложение. Идеален для
  ежедневной работы на ноутбуке без запуска тяжелых VM.
- **[02_kvm_k3s_cluster](./02_kvm_k3s_cluster/) - Multi-VM Kubernetes на
  KVM/libvirt (8-12 ГБ ОЗУ):**
  3 полноценные Linux VM Ubuntu 24.04 (1 master + 2 worker) в сети
  `192.168.201.0/24`, автоматическая сборка кластера **K3s** и нативная
  раскатка MetalLB (`192.168.201.200-220`), Ingress-NGINX, PostgreSQL,
  MinIO S3, Gitea/GitLab и мониторинга через встроенный в K3s
  `helm-controller` (без зависаний при `tofu destroy`).
- **[03_kvm_standalone_vms](./03_kvm_standalone_vms/) - Классический
  стенд из 3 Linux VM без Kubernetes (6-10 ГБ ОЗУ):**
  три изолированные виртуальные машины (`vm-git` `.11`, `vm-data` `.12`,
  `vm-app` `.13` в сети `192.168.200.0/24`) с готовыми Git+CI,
  PostgreSQL 17 + MinIO S3 (бакеты под бэкапы и `tfstate`), Nginx TLS +
  systemd-сервисом и мониторингом. Автоматически генерирует
  `generated/inventory.ini` и `generated/ssh_config` для Ansible.
- **[04_sre_incident_lab](./04_sre_incident_lab/) - Тренировочный стенд
  SRE-инцидентов (2-4 ГБ ОЗУ):**
  одной переменной `-var="scenario=..."` (`pending_pods`, `expired_tls`,
  `oom`, `flapping_systemd`) воспроизводит реальную инфраструктурную
  поломку для отработки диагностики утилитами из операционного
  репозитория `1_sysadm_sre_devops_tools`.

## Управление составом каждого стенда

Во всех стендах используется единая структура из 5 файлов:
- `versions.tf` - фиксация версий OpenTofu и провайдеров;
- `variables.tf` - переключатели сервисов (`git_flavor`,
  `enable_postgres`, `enable_monitoring`, `enable_demo_app`) и лимиты
  CPU/RAM;
- `terraform.tfvars.example` - готовые профили под ноутбук (16 ГБ ОЗУ,
  легкая Gitea) и рабочую станцию (32+ ГБ ОЗУ, полный GitLab CE);
- `main.tf` + `templates/` - декларативное описание инфраструктуры и
  шаблонов `cloud-init` / Helm `values`;
- `outputs.tf` - сводка URL, команд `ssh`/`psql` и сгенерированных
  паролей (`tofu output credentials`).

## Пререквизиты на Linux-хосте

Для стенда `01` достаточно работающего Docker и `tofu`. Для KVM-стендов
`02`, `03` и `04` (VM-режимы) нужны `libvirt`, `qemu-kvm`, `xorriso` и
SSH-ключ лабы:

```bash
test -f ~/.ssh/lab_key || ssh-keygen -t ed25519 -f ~/.ssh/lab_key -N ""
sudo systemctl enable --now libvirtd
```
