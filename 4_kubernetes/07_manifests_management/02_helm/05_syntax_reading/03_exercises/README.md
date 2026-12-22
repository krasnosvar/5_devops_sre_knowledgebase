# Упражнения — Чтение синтаксиса Helm

Все упражнения выполняются по рабочему чарту
[`orders-api/`](./orders-api/). В файлах чарта намеренно нет
комментариев — ваша задача состоит в том, чтобы прочитать код
«с листа» так, как это требуется на собеседовании.

---

## 01 — Зависимости и метаданные (`Chart.yaml`)

Откройте файл [`orders-api/Chart.yaml`](./orders-api/Chart.yaml):

```yaml
apiVersion: v2
name: orders-api
description: Orders API with background workers on EKS
type: application
version: 1.8.0
appVersion: "2.14.1"
kubeVersion: ">=1.29.0-0"
dependencies:
  - name: worker
    alias: email-worker
    version: ~0.3.0
    repository: file://charts/worker
    condition: email-worker.enabled
  - name: worker
    alias: invoice-worker
    version: ~0.3.0
    repository: file://charts/worker
    condition: invoice-worker.enabled
    tags:
      - billing
```

**Вопросы для проверки:**
1. В чём принципиальная разница между `version` и `appVersion`?
   Где в шаблонах будет использоваться каждое из этих полей?
2. Что означает запись `version: ~0.3.0` для зависимости? Чем она
   отличается от `^0.3.0`?
3. Зачем чарт `worker` подключён дважды через `alias`? Как к его values
   обращаться в родительском `values.yaml`?
4. В `values.yaml` задано `tags.billing: false`, но при этом
   `invoice-worker.enabled: true`. Будет ли установлен сабчарт
   `invoice-worker`? Что имеет больший приоритет — `condition` или `tags`?

---

## 02 — Именованные шаблоны (`templates/_helpers.tpl`)

Откройте [`orders-api/templates/_helpers.tpl`](./orders-api/templates/_helpers.tpl):

```yaml
{{- define "orders.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "orders.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{- define "orders.selectorLabels" -}}
app.kubernetes.io/name: {{ include "orders.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{- define "orders.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" }}
{{ include "orders.selectorLabels" . }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
environment: {{ .Values.global.environment }}
{{- end }}

{{- define "orders.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "orders.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}
```

**Вопросы для проверки:**
1. Почему в определении `orders.fullname` число 63 является магической
   константой? Что произойдёт, если имя ресурса будет длиннее?
2. Зачем нужна проверка `if contains $name .Release.Name`?
   Приведите пример имени релиза, когда это условие срабатывает.
3. Почему `orders.labels` включает `orders.selectorLabels`, а не
   наоборот? Почему в `matchLabels` пода нельзя включать `chart`
   и `app.kubernetes.io/version`?
4. Почему во всех `define` используется `{{- define ... -}}` с дефисами
   с обеих сторон?

---

## 03 — Deployment, переменные и tpl (`templates/deployment.yaml`)

Откройте [`orders-api/templates/deployment.yaml`](./orders-api/templates/deployment.yaml):

```yaml
{{- $fullName := include "orders.fullname" . -}}
apiVersion: apps/v1
kind: Deployment
metadata:
  name: {{ $fullName }}
  labels:
    {{- include "orders.labels" . | nindent 4 }}
spec:
  {{- if not .Values.autoscaling.enabled }}
  replicas: {{ .Values.replicaCount }}
  {{- end }}
  selector:
    matchLabels:
      {{- include "orders.selectorLabels" . | nindent 6 }}
  template:
    metadata:
      labels:
        {{- include "orders.selectorLabels" . | nindent 8 }}
    spec:
      serviceAccountName: {{ include "orders.serviceAccountName" . }}
      containers:
        - name: {{ .Chart.Name }}
          image: "{{ .Values.image.repository }}:{{ .Values.image.tag | default .Chart.AppVersion }}"
          env:
            {{- range .Values.env }}
            - name: {{ .name }}
              value: {{ tpl .value $ | quote }}
            {{- end }}
          envFrom:
            - secretRef:
                name: {{ .Values.database.existingSecret | default (printf "%s-db" $fullName) }}
      {{- with .Values.topologySpread }}
      topologySpreadConstraints:
        - maxSkew: {{ .maxSkew }}
          topologyKey: topology.kubernetes.io/zone
          whenUnsatisfiable: DoNotSchedule
          labelSelector:
            matchLabels:
              {{- include "orders.selectorLabels" $ | nindent 14 }}
      {{- end }}
```

**Вопросы для проверки:**
1. Почему в самом начале файла переменная `$fullName` сохраняется в
   локальную переменную шаблона? В каких местах ниже она используется?
2. В цикле `range .Values.env` вызывается `tpl .value $`. Почему вторым
   аргументом передан `$`, а не `.`? Что произойдёт при передаче `.`?
3. Что произойдёт с полем `replicas`, если в `values.yaml` включить
   `autoscaling.enabled: true`? Зачем это делается при использовании HPA?
4. Внутри блока `with .Values.topologySpread` вызывается
   `include "orders.selectorLabels" $`. Почему здесь `$`, а не `.`?
5. Что означает число 14 в вызове `| nindent 14`? Как его рассчитать?

---

## 04 — Вложенные циклы Ingress (`templates/ingress.yaml`)

Откройте [`orders-api/templates/ingress.yaml`](./orders-api/templates/ingress.yaml):

```yaml
{{- if .Values.ingress.enabled -}}
{{- $fullName := include "orders.fullname" . -}}
{{- $svcPort := .Values.service.port -}}
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: {{ $fullName }}
  labels:
    {{- include "orders.labels" . | nindent 4 }}
  annotations:
    alb.ingress.kubernetes.io/scheme: {{ .Values.ingress.internal | ternary "internal" "internet-facing" }}
    alb.ingress.kubernetes.io/target-type: ip
    alb.ingress.kubernetes.io/group.name: {{ .Values.global.environment }}
    {{- with .Values.ingress.certificateArn }}
    alb.ingress.kubernetes.io/certificate-arn: {{ . }}
    alb.ingress.kubernetes.io/listen-ports: '[{"HTTPS":443}]'
    {{- end }}
spec:
  ingressClassName: alb
  rules:
    {{- range .Values.ingress.hosts }}
    - host: {{ .host | quote }}
      http:
        paths:
          {{- range .paths }}
          - path: {{ .path }}
            pathType: {{ .pathType | default "Prefix" }}
            backend:
              service:
                name: {{ $fullName }}
                port:
                  number: {{ $svcPort }}
          {{- end }}
    {{- end }}
{{- end }}
```

**Вопросы для проверки:**
1. Как работает функция `ternary` в аннотации `scheme`? Что вернётся,
   если `ingress.internal: false`?
2. Почему `$svcPort` объявлен на самом верху, а не вызывается как
   `.Values.service.port` внутри блока `backend`?
3. Почему в цикле по `paths` мы пишем `.pathType | default "Prefix"`,
   а `name` берётся из `$fullName`?
4. Что произойдёт с аннотацией `certificate-arn` и `listen-ports`, если
   значение `.Values.ingress.certificateArn` пустое (`""`)?

---

## 05 — Секреты, lookup и хуки (`templates/secret.yaml`, `job-migrate.yaml`)

Откройте [`orders-api/templates/secret.yaml`](./orders-api/templates/secret.yaml):

```yaml
{{- if not .Values.database.existingSecret }}
{{- $name := printf "%s-db" (include "orders.fullname" .) }}
{{- $old := lookup "v1" "Secret" .Release.Namespace $name }}
{{- $password := randAlphaNum 32 | b64enc }}
{{- if $old }}
{{- $password = index $old.data "DB_PASSWORD" }}
{{- end }}
apiVersion: v1
kind: Secret
metadata:
  name: {{ $name }}
  annotations:
    helm.sh/resource-policy: keep
type: Opaque
data:
  DB_HOST: {{ required "database.host is required" .Values.database.host | b64enc }}
  DB_PASSWORD: {{ $password }}
{{- end }}
```

И [`orders-api/templates/job-migrate.yaml`](./orders-api/templates/job-migrate.yaml):

```yaml
{{- if .Values.migrations.enabled }}
apiVersion: batch/v1
kind: Job
metadata:
  name: {{ include "orders.fullname" . }}-migrate-{{ .Release.Revision }}
  labels:
    {{- include "orders.labels" . | nindent 4 }}
  annotations:
    "helm.sh/hook": pre-install,pre-upgrade
    "helm.sh/hook-weight": "-5"
    "helm.sh/hook-delete-policy": before-hook-creation
spec:
  backoffLimit: 0
  activeDeadlineSeconds: {{ .Values.migrations.timeoutSeconds | default 300 }}
  template:
    spec:
      restartPolicy: Never
      serviceAccountName: {{ include "orders.serviceAccountName" . }}
      containers:
        - name: migrate
          image: "{{ .Values.image.repository }}:{{ .Values.image.tag | default .Chart.AppVersion }}"
          command: ["/app/orders-api", "migrate", "--to", "latest"]
          envFrom:
            - secretRef:
                name: {{ .Values.database.existingSecret | default (printf "%s-db" (include "orders.fullname" .)) }}
{{- end }}
```

**Вопросы для проверки:**
1. Что делает функция `lookup` в `secret.yaml`? Что вернёт `lookup`,
   если рендерить чарт через `helm template` или ArgoCD?
2. Зачем в Secret добавлена аннотация `helm.sh/resource-policy: keep`?
3. В чём смысл имени Job с суффиксом `{{ .Release.Revision }}`?
4. Что произойдёт при первой установке (`helm install`), если
   `job-migrate.yaml` имеет хук `pre-install`, а `Secret` не объявлен
   как хук? Сможет ли Job прочитать пароль?
5. Что означает `before-hook-creation` в `hook-delete-policy`? Почему
   не используется `hook-succeeded`?
