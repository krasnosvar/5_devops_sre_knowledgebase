# Ответы — Чтение синтаксиса Helm

Все ответы соответствуют упражнениям из
[`../03_exercises/README.md`](../03_exercises/README.md) по чарту
[`../03_exercises/orders-api/`](../03_exercises/orders-api/).

Команды для сверки рендера:

```bash
cd 4_kubernetes/07_manifests_management/02_helm/05_syntax_reading/03_exercises/orders-api

# Рендер для окружения staging (по умолчанию)
helm template orders-api .

# Рендер для продакшна
helm template shop . -n prod -f values-prod.yaml
```

---

## 01 — Зависимости и метаданные (`Chart.yaml`)

### Построчный разбор

```yaml
1:  apiVersion: v2                       # v2 — формат Helm 3
2:  name: orders-api                     # имя чарта (DNS-совместимое)
3:  description: Orders API with background workers on EKS
4:  type: application                   # application или library
5:  version: 1.8.0                      # версия самого чарта (semver)
6:  appVersion: "2.14.1"                # версия упакованного приложения
7:  kubeVersion: ">=1.29.0-0"           # ограничение на версию k8s
8:  dependencies:                       # сабчарты
9:    - name: worker                    # имя в каталоге/репозитории
10:     alias: email-worker             # локальный псевдоним
11:     version: ~0.3.0                 # >=0.3.0 и <0.4.0 (только patch)
12:     repository: file://charts/worker # локальный путь или URL
13:     condition: email-worker.enabled # флаг включения в values
14:   - name: worker
15:     alias: invoice-worker           # второй экземпляр того же чарта
16:     version: ~0.3.0
17:     repository: file://charts/worker
18:     condition: invoice-worker.enabled
19:     tags:
20:       - billing                     # группа для массового включения
```

### Ответы на вопросы

1. **`version` vs `appVersion`:**
   - `version` — это SemVer-версия самого Helm-пакета (шаблонов, хелперов,
     дефолтных значений). Изменяется при любой правке YAML/шаблонов.
     Используется в лейбле `helm.sh/chart: orders-api-1.8.0`.
   - `appVersion` — версия сервиса/образа. Всегда строка (берётся в
     кавычки). Используется в шаблоне Deployment как дефолтный тег образа:
     `{{ .Values.image.tag | default .Chart.AppVersion }}` и в лейбле
     `app.kubernetes.io/version`.
2. **`version: ~0.3.0` vs `^0.3.0`:**
   - `~0.3.0` разрешает только патч-релизы: `>=0.3.0, <0.4.0` (например,
     поставится `0.3.2`, но не `0.4.0`).
   - `^0.3.0` для версий до 1.0 (zero-major) в SemVer ведет себя так же,
     но начиная с `1.0.0` знак `^1.2.0` разрешает минорные обновления
     (`<2.0.0`).
3. **Двойное подключение через `alias`:**
   - Сабчарт `worker` используется для двух разных фоновых очередей:
     отправка писем и генерация счетов. Чтобы не дублировать код чарта,
     подключают один чарт с разными `alias`.
   - В `values.yaml` настройки передаются по ключу алиаса:
     `email-worker: { queue: emails }` и `invoice-worker: { queue: invoices }`.
4. **Приоритет `condition` над `tags`:**
   - Если указаны и `condition`, и `tags`, **`condition` имеет строгий
     приоритет**. Поскольку путь `invoice-worker.enabled: true`
     присутствует и равен `true`, сабчарт будет отрендерен независимо от
     того, что `tags.billing: false`.

### How to say it out loud

> *"This `Chart.yaml` declares two subcharts aliasing the same generic
> worker dependency. The tilde operator locks the dependency to patch
> updates within the zero-dot-three line. Even though the billing tag is
> disabled, the explicit `invoice-worker.enabled` condition takes
> precedence, so the invoice worker will still be included."*

---

## 02 — Именованные шаблоны (`templates/_helpers.tpl`)

### Построчный разбор

```yaml
1:  {{- define "orders.name" -}}
2:  {{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
3:  {{- end }}
4:  
5:  {{- define "orders.fullname" -}}
6:  {{- if .Values.fullnameOverride }}
7:  {{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
8:  {{- else }}
9:  {{- $name := default .Chart.Name .Values.nameOverride }}
10: {{- if contains $name .Release.Name }}
11: {{- .Release.Name | trunc 63 | trimSuffix "-" }}
12: {{- else }}
13: {{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
14: {{- end }}
15: {{- end }}
16: {{- end }}
17: 
18: {{- define "orders.selectorLabels" -}}
19: app.kubernetes.io/name: {{ include "orders.name" . }}
20: app.kubernetes.io/instance: {{ .Release.Name }}
21: {{- end }}
22: 
23: {{- define "orders.labels" -}}
24: helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" }}
25: {{ include "orders.selectorLabels" . }}
26: app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
27: app.kubernetes.io/managed-by: {{ .Release.Service }}
28: environment: {{ .Values.global.environment }}
29: {{- end }}
30: 
31: {{- define "orders.serviceAccountName" -}}
32: {{- if .Values.serviceAccount.create }}
33: {{- default (include "orders.fullname" .) .Values.serviceAccount.name }}
34: {{- else }}
35: {{- default "default" .Values.serviceAccount.name }}
36: {{- end }}
37: {{- end }}
```

### Ответы на вопросы

1. **Магическое число 63:**
   - Стандарт RFC 1123 / DNS label ограничивает длину хостнеймов и
     DNS-меток 63 символами. Имена Service, Deployment и Pod преобразуются
     в DNS-записи внутри CoreDNS (`<svc>.<ns>.svc.cluster.local`). Если имя
     превысит 63 символа, API Kubernetes отклонит создание ресурса.
   - `trimSuffix "-"` нужен, потому что обрезка на 63 символе может
     случайно оставить дефис на конце (`orders-api-prod-`), что запрещено
     синтаксисом DNS.
2. **Проверка `if contains $name .Release.Name`:**
   - Если пользователь назвал релиз `orders-api`, то без этой проверки
     `printf "%s-%s"` выдал бы дублирование: `orders-api-orders-api`.
   - Проверка видит, что имя релиза уже содержит имя чарта, и оставляет
     просто имя релиза `orders-api`.
3. **Разделение labels и selectorLabels:**
   - Селекторы подов (`spec.selector.matchLabels` в Deployment и
     `spec.selector` в Service) **неизменяемы** (immutable) после
     создания Deployment.
   - Если включить в `selectorLabels` версию чарта или `appVersion`, то
     при первом же `helm upgrade` с обновлением версии Kubernetes
     откажет в обновлении со статусом `field is immutable`.
   - Поэтому неизменяемые метки (`name`, `instance`) выделяются в
     `selectorLabels`, а динамические (`chart`, `version`, `managed-by`)
     добавляются только в `metadata.labels`.
4. **Дефисы `{{- define ... -}}`:**
   - Если не поставить дефис справа `define ... -}}`, в выходной поток
     попадёт невидимый символ переноса строки (`\n`), который был нажат
     автором файла после `define`.
   - При вызове такого хелпера через `include ... | nindent 4` первая
     строка станет пустой, что сломает отступы в YAML.

### How to say it out loud

> *"The `_helpers.tpl` file contains boilerplate helper definitions. The
> `orders.fullname` helper respects `fullnameOverride` and truncates to 63
> characters to satisfy the DNS label length limit. We separate selector
> labels from general metadata labels because selector labels in
> Deployments are immutable, so we must never put release or chart
> versions in them."*

---

## 03 — Deployment, переменные и tpl (`templates/deployment.yaml`)

### Построчный разбор

```yaml
1:  {{- $fullName := include "orders.fullname" . -}} # кэшируем имя
2:  apiVersion: apps/v1
3:  kind: Deployment
4:  metadata:
5:    name: {{ $fullName }}
6:    labels:
7:      {{- include "orders.labels" . | nindent 4 }}
8:  spec:
9:    {{- if not .Values.autoscaling.enabled }}
10:   replicas: {{ .Values.replicaCount }}        # скрывается при HPA
11:   {{- end }}
12:   selector:
13:     matchLabels:
14:       {{- include "orders.selectorLabels" . | nindent 6 }}
15:   template:
16:     metadata:
17:       labels:
18:         {{- include "orders.selectorLabels" . | nindent 8 }}
19:     spec:
20:       serviceAccountName: {{ include "orders.serviceAccountName" . }}
21:       containers:
22:         - name: {{ .Chart.Name }}
23:           image: "{{ .Values.image.repository }}:{{ .Values.image.tag | default .Chart.AppVersion }}"
24:           env:
25:             {{- range .Values.env }}
26:             - name: {{ .name }}
27:               value: {{ tpl .value $ | quote }} # рендерит значение как шаблон
28:             {{- end }}
29:           envFrom:
30:             - secretRef:
31:                 name: {{ .Values.database.existingSecret | default (printf "%s-db" $fullName) }}
32:       {{- with .Values.topologySpread }}       # вход в блок spread
33:       topologySpreadConstraints:
34:         - maxSkew: {{ .maxSkew }}
35:           topologyKey: topology.kubernetes.io/zone
36:           whenUnsatisfiable: DoNotSchedule
37:           labelSelector:
38:             matchLabels:
39:               {{- include "orders.selectorLabels" $ | nindent 14 }}
40:       {{- end }}
```

### Ответы на вопросы

1. **Кэширование `$fullName`:**
   - Вычисление имени через `include` требует нескольких конкатенаций и
     проверок `contains`. Переменная кэширует строку и используется в
     `metadata.name`, а также в строке 31 при формировании дефолтного
     имени секрета `printf "%s-db" $fullName`.
2. **`tpl .value $` и передача `$root`:**
   - В цикле `range .Values.env` точка `.` указывает на текущий элемент
     списка `env` (словарь с ключами `name` и `value`).
   - Значение `value` в `values.yaml` само содержит шаблон:
     `https://sqs.{{ .Values.global.awsRegion }}.../{{ .Release.Name }}-orders`.
   - Чтобы функция `tpl` смогла разрешить обращение к `.Values` и
     `.Release`, ей необходим глобальный корневой контекст `$`.
     Если передать `.`, то `tpl` упадёт с ошибкой `nil pointer evaluating
     interface {}.Values`.
3. **Отключение `replicas` при HPA:**
   - Если HPA уже масштабировал Deployment (например, поднял число реплик
     до 10), а в чарте будет жёстко прописано `replicas: 2`, то каждый
     деплой через CI/CD будет временно сбрасывать количество реплик до 2,
     вызывая просадку сервиса, пока HPA не отреагирует снова.
   - Оборачивание в `if not .Values.autoscaling.enabled` исключает поле
     `replicas` из манифеста при включённом HPA, позволяя контроллеру HPA
     монопольно управлять количеством подов.
4. **Контекст `$` внутри `with`:**
   - Конструкция `with .Values.topologySpread` переключает текущий
     контекст `.` на словарь `topologySpread`.
   - В строке 39 хелпер `orders.selectorLabels` ожидает корневой объект
     с полями `.Chart` и `.Release`. Поэтому передаётся корень `$`.
5. **Расчет `nindent 14`:**
   - Поле `matchLabels:` находится с отступом 12 пробелов:
     - 0: `topologySpreadConstraints:`
     - 2: `- maxSkew:`
     - 10: `labelSelector:`
     - 12: `matchLabels:`
   - Ключи внутри `matchLabels` должны иметь отступ на 2 пробела больше,
     то есть ровно 14 пробелов. `nindent 14` переносит строку и делает
     отступ 14 пробелов перед каждой строкой из хелпера.

### How to say it out loud

> *"Here in the Deployment spec, the replicas field is guarded by a
> conditional so it is omitted when Horizontal Pod Autoscaler is enabled,
> preventing replica flapping during deployments. In the environment loop,
> we use the `tpl` function passed with the dollar root context so that
> nested Helm expressions inside values can be evaluated dynamically."*

---

## 04 — Вложенные циклы Ingress (`templates/ingress.yaml`)

### Построчный разбор

```yaml
1:  {{- if .Values.ingress.enabled -}}
2:  {{- $fullName := include "orders.fullname" . -}}
3:  {{- $svcPort := .Values.service.port -}}
4:  apiVersion: networking.k8s.io/v1
5:  kind: Ingress
6:  metadata:
7:    name: {{ $fullName }}
8:    labels:
9:      {{- include "orders.labels" . | nindent 4 }}
10:   annotations:
11:     alb.ingress.kubernetes.io/scheme: {{ .Values.ingress.internal | ternary "internal" "internet-facing" }}
12:     alb.ingress.kubernetes.io/target-type: ip
13:     alb.ingress.kubernetes.io/group.name: {{ .Values.global.environment }}
14:     {{- with .Values.ingress.certificateArn }}
15:     alb.ingress.kubernetes.io/certificate-arn: {{ . }}
16:     alb.ingress.kubernetes.io/listen-ports: '[{"HTTPS":443}]'
17:     {{- end }}
18: spec:
19:   ingressClassName: alb
20:   rules:
21:     {{- range .Values.ingress.hosts }}
22:     - host: {{ .host | quote }}
23:       http:
24:         paths:
25:           {{- range .paths }}
26:           - path: {{ .path }}
27:             pathType: {{ .pathType | default "Prefix" }}
28:             backend:
29:               service:
30:                 name: {{ $fullName }}
31:                 port:
32:                   number: {{ $svcPort }}
33:           {{- end }}
34:     {{- end }}
35: {{- end }}
```

### Ответы на вопросы

1. **Функция `ternary`:**
   - Сигнатура функции Sprig: `ternary true_val false_val condition`.
   - Если `ingress.internal: false`, условие ложно, поэтому возвращается
     второй аргумент — `"internet-facing"`.
2. **Переменная `$svcPort`:**
   - Внутри блока `paths` (строка 25) выполняется вложенный `range .paths`.
   - Текущая точка `.` указывает на конкретный объект path (`{ path: "/",
     pathType: "Prefix" }`).
   - Если бы мы попытались обратиться к `.Values.service.port`, возникла
     бы ошибка `nil pointer evaluating interface {}.service`.
   - Можно было бы написать `$.Values.service.port`, но объявление
     переменной `$svcPort` на уровне файла делает шаблон чище и быстрее.
3. **Значения в цикле `paths`:**
   - `.pathType | default "Prefix"` гарантирует, что если поле `pathType`
     не указано пользователем в `values.yaml`, по умолчанию выставится
     валидный тип `Prefix`.
   - Сервис назначения (`backend.service.name`) всегда совпадает с именем
     основного приложения, сохранённым в `$fullName`.
4. **Поведение `with .Values.ingress.certificateArn`:**
   - Если `certificateArn` равен пустой строке `""` (как в
     `values-prod.yaml`), блок `with` расценивает это значение как ложь
     (falsy) и полностью опускает генерацию обеих аннотаций:
     `certificate-arn` и `listen-ports`.

### How to say it out loud

> *"In the Ingress template we have a nested loop: an outer range over
> the configured hostnames and an inner range over each host's paths.
> Because the context dot is rebound twice inside the inner loop, we
> capture `$fullName` and `$svcPort` in local variables at the top of the
> file to reference the backend Service name and port cleanly."*

---

## 05 — Секреты, lookup и хуки (`templates/secret.yaml`, `job-migrate.yaml`)

### Построчный разбор

```yaml
# secret.yaml
1:  {{- if not .Values.database.existingSecret }}
2:  {{- $name := printf "%s-db" (include "orders.fullname" .) }}
3:  {{- $old := lookup "v1" "Secret" .Release.Namespace $name }} # запрос в кластер
4:  {{- $password := randAlphaNum 32 | b64enc }}
5:  {{- if $old }}
6:  {{- $password = index $old.data "DB_PASSWORD" }}           # сохраняем старый пароль
7:  {{- end }}
8:  apiVersion: v1
9:  kind: Secret
10: metadata:
11:   name: {{ $name }}
12:   annotations:
13:     helm.sh/resource-policy: keep                           # не удалять при uninstall
14: type: Opaque
15: data:
16:   DB_HOST: {{ required "database.host is required" .Values.database.host | b64enc }}
17:   DB_PASSWORD: {{ $password }}
18: {{- end }}
```

```yaml
# job-migrate.yaml
1:  {{- if .Values.migrations.enabled }}
2:  apiVersion: batch/v1
3:  kind: Job
4:  metadata:
5:    name: {{ include "orders.fullname" . }}-migrate-{{ .Release.Revision }}
6:    labels:
7:      {{- include "orders.labels" . | nindent 4 }}
8:    annotations:
9:      "helm.sh/hook": pre-install,pre-upgrade                # выполняется ДО деплоя
10:     "helm.sh/hook-weight": "-5"                            # порядок выполнения
11:     "helm.sh/hook-delete-policy": before-hook-creation     # удалять старый Job
12: spec:
13:   backoffLimit: 0
14:   activeDeadlineSeconds: {{ .Values.migrations.timeoutSeconds | default 300 }}
15:   template:
16:     spec:
17:       restartPolicy: Never
18:       serviceAccountName: {{ include "orders.serviceAccountName" . }}
19:       containers:
20:         - name: migrate
21:           image: "{{ .Values.image.repository }}:{{ .Values.image.tag | default .Chart.AppVersion }}"
22:           command: ["/app/orders-api", "migrate", "--to", "latest"]
23:           envFrom:
24:             - secretRef:
25:                 name: {{ .Values.database.existingSecret | default (printf "%s-db" (include "orders.fullname" .)) }}
26: {{- end }}
```

### Ответы на вопросы

1. **Поведение `lookup`:**
   - Функция `lookup` выполняет реальный GET-запрос в Kubernetes
     API-сервер. Если Secret с именем `$name` уже существует в текущем
     namespace, его существующий пароль сохраняется, чтобы не
     перегенерировать пароль и не сломать доступ к базе при каждом обновлении
     релиза (`helm upgrade`).
   - При запуске `helm template` или при использовании ArgoCD кластер
     не опрашивается: `lookup` **всегда возвращает пустой словарь `{}`**.
     Вследствие этого условие `if $old` не выполнится, и будет
     генерироваться новый случайный пароль.
2. **`helm.sh/resource-policy: keep`:**
   - Указывает Helm не удалять данный Secret даже в случае полного
     удаления релиза (`helm uninstall`). Это защищает от случайной
     потери учетных данных к постоянной базе данных.
3. **Суффикс `{{ .Release.Revision }}` в имени Job:**
   - Объекты Job в Kubernetes являются неизменяемыми (`spec.template`
     нельзя изменить). Если бы имя Job было статичным (`orders-api-migrate`),
     то при повторном апгрейде Helm попытался бы обновить существующий
     завершенный Job и упал бы с ошибкой `Job.batch "orders-api-migrate" is
     invalid: spec.template: field is immutable`.
   - Суффикс ревизии гарантирует уникальное имя Job для каждого релиза.
4. **Скрытая ловушка при `pre-install`:**
   - `pre-install` хуки запускаются **до** того, как будут применены
     основные манифесты чарта.
   - Если `Secret` описан как обычный манифест без аннотации хука, то на
     момент старта Job миграции секрета `orders-api-db` в кластере **ещё
     не существует**. Job зависнет в состоянии `CreateContainerConfigError`
     с ошибкой `secret "orders-api-db" not found`.
   - *Решение:* либо сделать `Secret` тоже хуком (`pre-install`) с меньшим
     весом (например, `hook-weight: "-10"`), либо использовать
     внешний секрет (`existingSecret`).
5. **`before-hook-creation` vs `hook-succeeded`:**
   - `before-hook-creation` удаляет старый Pod/Job прямо перед запуском
     нового. Это позволяет сохранить завершившийся Job в кластере после
     деплоя для просмотра его логов через `kubectl logs`.
   - Если бы стояло `hook-succeeded`, Job удалился бы сразу после
     успеха, и инженер не смог бы проверить вывод миграции.

### How to say it out loud

> *"This migration Job uses a `pre-install,pre-upgrade` Helm hook with
> a negative hook weight, ensuring it completes before the new application
> pods are rolled out. The Secret uses a `lookup` function to preserve
> the previously generated database password across Helm upgrades, though
> in a pure GitOps workflow driven by `helm template` this lookup
> returns empty."*
