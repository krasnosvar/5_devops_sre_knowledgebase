# Ответы к упражнениям по чтению манифестов Kubernetes

Разбор 4 упражнений на чтение боевых конфигураций Kubernetes.
Каждый ответ содержит краткую суть манифеста для интервью,
построчный разбор критических полей и поведение ядра/рантайма.

---

## Упражнение 1 — Пробы и ресурсы (`01_probes_resources.yaml`)

### Как объяснить на собеседовании (English):
> "This manifest defines a 3-replica Deployment for an orders API in the
> production namespace with explicit resource requests, limits, and a
> three-tier probing strategy. It uses a startup probe allowing up to
> 60 seconds of initial grace period before activating the readiness and
> liveness checks."

### Построчный разбор:
- `requests: cpu: 250m, memory: 512Mi`: Гарантированный минимум ресурсов
  для планировщика `kube-scheduler`. Нода должна иметь как минимум 0.25
  CPU ядра и 512 MiB памяти.
- `limits: cpu: "1", memory: 1Gi`: Верхняя планка. CPU лимит
  транслируется в Linux CFS quota (троттлинг при превышении, но без
  падения). Превышение памяти свыше 1 GiB активирует cgroup OOM-Killer
  (SIGKILL, Exit Code 137).
- `startupProbe` (`failureThreshold: 30`, `periodSeconds: 2`): 30
  попыток каждые 2 секунды = до 60 секунд на инициализацию. Пока эта
  проба не вернет 200 OK, `livenessProbe` и `readinessProbe` даже не
  запускаются.
- `readinessProbe`: Опрашивает `/healthz/ready` каждые 5 секунд. При
  ошибке под исключается из балансировки Service (трафик не идет, но под
  не перезапускается).
- `livenessProbe`: При 3 последовательных неудачах Kubelet убивает
  контейнер и выполняет перезапуск.

---

## Упражнение 2 — Affinity и балансировка зон (`02_affinity_spread.yaml`)

### Как объяснить на собеседовании (English):
> "This Deployment ensures high availability for a payment worker
> across AWS availability zones. It strictly requires nodes in zones
> eu-central-1a or 1b, softly spreads pods across distinct physical
> hosts, and strictly enforces a zone skew of at most one replica."

### Построчный разбор:
- `nodeAffinity.requiredDuringSchedulingIgnoredDuringExecution`: Жесткий
  фильтр планировщика. Поды разрешено запускать ТОЛЬКО на нодах с
  лейблом `topology.kubernetes.io/zone` равным `eu-central-1a` или
  `eu-central-1b`. Зона `eu-central-1c` полностью исключена.
- `podAntiAffinity.preferredDuringSchedulingIgnoredDuringExecution`:
  Мягкое предпочтение (вес 100). Scheduler пытается разнести поды по
  разным серверам (`topologyKey: kubernetes.io/hostname`), чтобы падение
  одной физической ноды не убило все воркеры. Если свободных нод нет, под
  все равно запустится (так как это `preferred`).
- `topologySpreadConstraints`:
  - `maxSkew: 1`: Разница в количестве подов между зонами `a` и `b` не
    может превышать 1.
  - `whenUnsatisfiable: DoNotSchedule`: Если размещение нарушит баланс,
    под перейдет в состояние `Pending`, но не допустит перекоса.

---

## Упражнение 3 — RBAC и сабресурсы (`03_rbac_binding.yaml`)

### Как объяснить на собеседовании (English):
> "This configuration defines a ClusterRole with permissions to view
> pods and create pod eviction subresources, and scopes it strictly to
> the payment-system namespace using a RoleBinding granted to a service
> account located in kube-system."

### Построчный разбор:
- `ClusterRole: pod-evictor-role`:
  - `resources: ["pods", "pods/status"]`, `verbs: ["get", "list", "watch"]`:
    Разрешает только чтение метаданных подов.
  - `resources: ["pods/eviction"]`, `verbs: ["create"]`: Разрешает
    выселение (eviction) подов через Kube API (мягкое удаление с учетом
    PodDisruptionBudget, в отличие от прямого удаления `delete pods`).
- `RoleBinding: controller-eviction-binding`:
  - `namespace: payment-system`: ГЛАВНЫЙ ПОДВОХ! Хотя роль является
    глобальной (`ClusterRole`), привязка через `RoleBinding`
    ограничивает права ТОЛЬКО неймспейсом `payment-system`.
  - `subjects`: ServiceAccount `autoscaler-sa` из `kube-system`. В своем
    неймспейсе или в `production` он не имеет прав на выселение подов.

---

## Упражнение 4 — NetworkPolicy (`04_network_policy.yaml`)

### Как объяснить на собеседовании (English):
> "This NetworkPolicy implements a default-deny stance for database pods
> in production, allowing ingress on port 5432 strictly from backend pods
> within the same namespace, and restricting egress exclusively to a
> corporate CIDR block excluding a management subnet."

### Построчный разбор:
- `spec.podSelector: role: db`: Политика применяется ко всем подам базы
  данных в неймспейсе `production`.
- `policyTypes: [Ingress, Egress]`: Включает режим Default Deny для
  входящего и исходящего трафика базы.
- `ingress`:
  - Селекторы `namespaceSelector` и `podSelector` находятся под одним
    дефисом: это логическое И (AND). Доступ на порт 5432 разрешен только
    подам с лейблом `role=api-backend`, находящимся строго в неймспейсе
    `production`.
- `egress`:
  - Исходящий трафик на порт 5432 разрешен в подсеть `10.100.0.0/16`,
    кроме управляющей подсети `10.100.10.0/24`. Доступ к DNS или в
    интернет для базы полностью заблокирован.
