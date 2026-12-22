# Чтение манифестов Kubernetes — справочник синтаксиса

Справочник для чтения и анализа боевых манифестов Kubernetes:
пробы (`probes`), лимиты ресурсов и механизмы ядра Linux (CFS quota,
OOM-killer), правила планировщика (`affinity`, `topologySpreadConstraints`),
модели прав RBAC и сетевая изоляция `NetworkPolicy`.

## Содержание
1. [Пробы жизнеспособности: startup, readiness, liveness](#1-пробы-жизнеспособности-startup-readiness-liveness)
2. [Ресурсы: requests, limits, троттлинг и OOM-killer](#2-ресурсы-requests-limits-троттлинг-и-oom-killer)
3. [Размещение подов: nodeAffinity и podAntiAffinity](#3-размещение-подов-nodeaffinity-и-podantiaffinity)
4. [Балансировка зон: topologySpreadConstraints](#4-балансировка-зон-topologyspreadconstraints)
5. [Безопасность доступа: RBAC (Role, ClusterRole, Bindings)](#5-безопасность-доступа-rbac-role-clusterrole-bindings)
6. [Сетевая изоляция: NetworkPolicy](#6-сетевая-изоляция-networkpolicy)
7. [How to say it out loud](#7-how-to-say-it-out-loud)

---

## 1. Пробы жизнеспособности: startup, readiness, liveness

Три типа проб управляют жизненным циклом контейнера в kubelet.

### Что пишется в манифесте:
```yaml
containers:
  - name: api
    image: 123456789012.dkr.ecr.eu-central-1.amazonaws.com/api:v1
    startupProbe:
      httpGet:
        path: /healthz/startup
        port: 8080
      failureThreshold: 30
      periodSeconds: 2
    readinessProbe:
      httpGet:
        path: /healthz/ready
        port: 8080
      initialDelaySeconds: 5
      periodSeconds: 5
    livenessProbe:
      httpGet:
        path: /healthz/live
        port: 8080
      periodSeconds: 10
      timeoutSeconds: 2
```

### Что конкретно делает Kubelet в рантайме:
```text
Хронология запуска пода:
1. Контейнер стартовал. Kubelet запускает ТОЛЬКО startupProbe.
   readiness и liveness ПОЛНОСТЬЮ ОТКЛЮЧЕНЫ до успеха startupProbe.
   Дается окно: 30 * 2 сек = 60 секунд на долгую инициализацию (JVM,
   прогрев кешей, миграции БД).
2. startupProbe возвращает HTTP 200:
   - startupProbe выключается навсегда для этого запуска.
   - Включаются параллельно readinessProbe и livenessProbe.
3. readinessProbe:
   - Если проверка падает: kubelet исключает IP пода из Endpoints/
     EndpointSlice всех Service. Трафик НЕ ИДЕТ. Контейнер НЕ
     перезагружается!
4. livenessProbe:
   - Если проверка возвращает ошибку 3 раза подряд (failureThreshold: 3):
     kubelet ПРИНУДИТЕЛЬНО УБИВАЕТ контейнер (SIGTERM -> SIGKILL)
     и перезапускает его согласно restartPolicy.
```

- ⚠️ **Частая катастрофа на проде:** настройка `livenessProbe` на тяжелый
  эндпоинт, опрашивающий внешнюю базу данных. При перегрузке БД все
  поды одновременно падают по тайм-ауту liveness, kubelet уходит в
  каскадный перезапуск (restart storm), кластер ложится.
- `livenessProbe` должна проверять только локальные дедлоки процесса.

---

## 2. Ресурсы: requests, limits, троттлинг и OOM-killer

Разделы `requests` и `limits` транслируются kubelet в cgroups Linux.

### Что пишется в манифесте:
```yaml
resources:
  requests:
    cpu: 250m
    memory: 512Mi
  limits:
    cpu: "1"
    memory: 1Gi
```

### Что конкретно происходит на уровне ядра Linux:
```text
1. CPU:
   - requests: 250m -> транслируется в cpu.shares (cgroups v1) или
     cpu.weight (cgroups v2). Используется планировщиком kube-scheduler
     для поиска ноды, где есть свободные 0.25 CPU.
   - limits: "1" -> транслируется в CFS Quota:
     cpu.cfs_quota_us = 100000 при cpu.cfs_period_us = 100000.
   - ЧТО ДЕЛАЕТ ЯДРО ПРИ ПРЕВЫШЕНИИ: CPU — сжимаемый (compressible)
     ресурс. Ядро НЕ УБИВАЕТ процесс, а замораживает потоки (CFS
     throttling). Растут задержки p99 и latency запросов.

2. Memory:
   - requests: 512Mi -> гарантированный минимум памяти для scheduler.
   - limits: 1Gi -> транслируется в memory.limit_in_bytes (cgroups v1)
     или memory.max (cgroups v2).
   - ЧТО ДЕЛАЕТ ЯДРО ПРИ ПРЕВЫШЕНИИ: Память — несжимаемый
     (incompressible) ресурс. При попытке выделить 1025 MiB срабатывает
     cgroup OOM-Killer ядра Linux. Процесс мгновенно убивается по SIGKILL
     (Exit Code 137, OOMKilled: true).
```

- ⚠️ **Качество обслуживания (QoS Class):**
  - `Guaranteed`: `requests == limits` по CPU и Memory. Наивысший
    приоритет, OOM-score -997 (убивается последним).
  - `Burstable`: `requests < limits`. OOM-score вычисляется от доли
    памяти ноды.
  - `BestEffort`: лимиты не заданы. OOM-score 1000 (убивается первым
    при нехватке памяти на ноде).

---

## 3. Размещение подов: nodeAffinity и podAntiAffinity

Управляют решением планировщика `kube-scheduler` при выборе ноды.

### Что пишется в манифесте:
```yaml
affinity:
  nodeAffinity:
    requiredDuringSchedulingIgnoredDuringExecution:
      nodeSelectorTerms:
        - matchExpressions:
            - key: topology.kubernetes.io/zone
              operator: In
              values: [eu-central-1a, eu-central-1b]
  podAntiAffinity:
    preferredDuringSchedulingIgnoredDuringExecution:
      - weight: 100
        podAffinityTerm:
          labelSelector:
            matchExpressions:
              - key: app
                operator: In
                values: [orders-api]
          topologyKey: kubernetes.io/hostname
```

### Что конкретно делает Kube-Scheduler:
```text
1. nodeAffinity (жесткое правило required):
   - Планировщик отфильтровывает все ноды кластера.
   - Ноды в зоне eu-central-1c ОТБРАСЫВАЮТСЯ.
   - Если свободных нод в зонах a и b нет, под переходит в Pending.
   - IgnoredDuringExecution: если лейбл на ноде изменится после
     запуска, под НЕ будет выселен.

2. podAntiAffinity (мягкое правило preferred с весом 100):
   - Планировщик сканирует ноды, на которых УЖЕ запущены поды с
     лейблом app=orders-api.
   - Каждой ноде без такого пода добавляется 100 очков в скоринге.
   - Scheduler старается разнести поды по разным физическим серверам
     (topologyKey: kubernetes.io/hostname).
   - Если все ноды уже заняты подами orders-api, под ВСЕ РАВНО
     запустится на занятой ноде (так как это preferred, а не required).
```

---

## 4. Балансировка зон: topologySpreadConstraints

Гарантирует равномерное распределение реплик между зонами или стойками.

### Что пишется в манифесте:
```yaml
topologySpreadConstraints:
  - maxSkew: 1
    topologyKey: topology.kubernetes.io/zone
    whenUnsatisfiable: DoNotSchedule
    labelSelector:
      matchLabels:
        app: orders-api
```

### Что конкретно делает Kube-Scheduler:
```text
Сценарий: Кластер из двух зон: zone-a (запущены 2 пода), zone-b (1 под).
Поступает запрос на запуск 4-го пода orders-api:
1. Если запустить в zone-a: подов станет 3 против 1 в zone-b.
   Перекос (skew) = 3 - 1 = 2.
   Это БОЛЬШЕ maxSkew: 1!
2. Планировщик ЗАПРЕЩАЕТ размещение в zone-a.
3. Под планируется строго в zone-b (подов станет 2 и 2, skew = 0).
4. Если zone-b переполнена и нет ресурсов:
   - whenUnsatisfiable: DoNotSchedule -> под зависнет в Pending.
   - whenUnsatisfiable: ScheduleAnyway -> под запустится в zone-a вопреки
     перекосу.
```

---

## 5. Безопасность доступа: RBAC (Role, ClusterRole, Bindings)

Определяет, какие действия в Kubernetes API разрешены ServiceAccount или
пользователю.

### Что пишется в манифесте:
```yaml
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: pod-evictor
rules:
  - apiGroups: [""]
    resources: ["pods", "pods/status"]
    verbs: ["get", "list", "watch"]
  - apiGroups: [""]
    resources: ["pods/eviction"]
    verbs: ["create"]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: bind-evictor
  namespace: payment-system
subjects:
  - kind: ServiceAccount
    name: autoscaler-sa
    namespace: kube-system
roleRef:
  kind: ClusterRole
  name: pod-evictor
  apiGroup: rbac.authorization.k8s.io
```

### Что конкретно проверяет API-сервер Kubernetes:
```text
1. ClusterRole: определяет НАБОР ПРАВ в рамках всего кластера
   (чтение подов + создание сабресурса pods/eviction).
2. RoleBinding (внимание на Scope!):
   - Использован RoleBinding, а НЕ ClusterRoleBinding!
   - Это означает: хотя роль глобальная (ClusterRole), права
     ДЕЙСТВУЮТ ТОЛЬКО В ПРОСТРАНСТВЕ ИМЕН 'payment-system'!
3. Субъект:
   - ServiceAccount 'autoscaler-sa' находится в пространстве 'kube-system'.
   - Но его права на выселение подов ограничены ТОЛЬКО неймспейсом
     'payment-system'. В неймспейсе 'production' или 'default' этот
     ServiceAccount получит ошибку HTTP 403 Forbidden!
```

---

## 6. Сетевая изоляция: NetworkPolicy

Управляет файрволом CNI-плагина (Calico, Cilium, AWS VPC CNI).

### Что пишется в манифесте:
```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: secure-orders-db
  namespace: production
spec:
  podSelector:
    matchLabels:
      role: db
  policyTypes:
    - Ingress
    - Egress
  ingress:
    - from:
        - namespaceSelector:
            matchLabels:
              kubernetes.io/metadata.name: production
          podSelector:
            matchLabels:
              role: api-backend
      ports:
        - protocol: TCP
          port: 5432
  egress:
    - to:
        - ipBlock:
            cidr: 10.100.0.0/16
            except: [10.100.10.0/24]
      ports:
        - protocol: TCP
          port: 5432
```

### Что конкретно делает CNI-плагин (Cilium/Calico eBPF/iptables):
```text
1. Как только policyTypes содержит Ingress и Egress:
   - Для подов с role: db включается режим DEFAULT DENY (запрещено все,
     что явно не разрешено ниже).
2. Правило Ingress:
   - namespaceSelector И podSelector находятся в ОДНОМ элементе списка
     (начинаются с одного дефиса '-'). Это логическое И (AND):
     Разрешен трафик на порт 5432 ТОЛЬКО от подов с лейблом
     role=api-backend, находящихся строго в неймспейсе production!
   - ⚠️ Если бы дефисы стояли перед каждым селектором, это было бы
     логическое ИЛИ (OR), что открыло бы доступ ВСЕМ подам неймспейса!
3. Правило Egress:
   - Базе разрешено отвечать или инициировать соединения на порт 5432
     только в подсеть 10.100.0.0/16, за исключением подсети
     10.100.10.0/24. Любые другие исходящие соединения (например, DNS
     53 или интернет) БЛОКИРУЮТСЯ.
```

---

## 7. How to say it out loud

Фразы для объяснения манифестов на собеседовании:

- *"The `startupProbe` disables both liveness and readiness checks for
  up to 60 seconds, preventing premature container restarts during JVM
  warmup."*
- *"Setting CPU limits results in kernel CFS quota throttling rather
  than container eviction, whereas exceeding memory limits triggers an
  immediate SIGKILL from the cgroup OOM-Killer."*
- *"Using `podAntiAffinity` with a hostname topology key schedules
  replicas across separate physical nodes to eliminate single points
  of failure."*
- *"Binding a `ClusterRole` via a `RoleBinding` restricts cluster-level
  permissions strictly to the target namespace."*
- *"In the `NetworkPolicy`, `namespaceSelector` and `podSelector` under
  the same list item act as an AND condition, allowing traffic only from
  matching pods inside the specified namespace."*

> Проверка: синтаксис всех манифестов валидирован через `kubeconform`
> (`ghcr.io/yannh/kubeconform:latest` по официальным схемам K8s 1.31)
> и `yamllint`.
