# Стенд 04. Тренировочный стенд SRE-инцидентов (`04_sre_incident_lab`)

Воспроизводит типовые боевые поломки одной переменной `scenario` и сразу
выдает в `tofu output diagnostic_commands` команду диагностики из
репозитория `1_sysadm_sre_devops_tools`.

## Доступные сценарии

```bash
tofu init

# 1. Три зависших Pending-пода в кластере kind (CPU, missing PVC, nodeSelector)
tofu apply -var="scenario=pending_pods"

# 2. Набор TLS-сертификатов с истекающим сроком действия (< 24 ч)
tofu apply -var="scenario=expired_tls"

# 3. Реальный cgroup v2 OOM-kill в ядре Linux на KVM VM
tofu apply -var="scenario=oom"

# 4. Падающий systemd-сервис orders-api.service на KVM VM
tofu apply -var="scenario=flapping_systemd"
```

Посмотреть готовую команду расследования:

```bash
tofu output -raw diagnostic_commands
```

## Удаление стенда

```bash
tofu destroy
```
