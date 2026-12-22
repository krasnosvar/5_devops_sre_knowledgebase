# Синтаксис шаблонов Helm — справочник для чтения чартов

Справочник для одной задачи: открыть чужой чарт и быстро понять, что
получится после рендера. По каждой конструкции: что делает, минимальный
пример, ловушки (`⚠️`). Все примеры проверены `helm template` на
Helm v3.17 (см. строку «Проверка» в конце). Рабочий чарт со всеми
конструкциями — [`snippets/demo-chart/`](./snippets/demo-chart/).

## Содержание
1. [Как читать шаблон: модель рендера](#1-как-читать-шаблон-модель-рендера)
2. [Действия `{{ }}`, контекст `.` и корень `$`](#2-действия---контекст--и-корень-)
3. [Встроенные объекты и `.Values`](#3-встроенные-объекты-и-values)
4. [Пайплайны и функции](#4-пайплайны-и-функции)
5. [Управление пробелами `{{-` / `-}}`](#5-управление-пробелами-----)
6. [Условия: `if` / `else if` / `else`](#6-условия-if--else-if--else)
7. [`with` — смена контекста](#7-with--смена-контекста)
8. [`range` — циклы по спискам и словарям](#8-range--циклы-по-спискам-и-словарям)
9. [Переменные](#9-переменные)
10. [`define` / `include` / `template` и `_helpers.tpl`](#10-define--include--template-и-_helperstpl)
11. [Функции, которые встречаются в каждом чарте](#11-функции-которые-встречаются-в-каждом-чарте)
12. [Хуки (hooks)](#12-хуки-hooks)
13. [Зависимости (dependencies) и сабчарты](#13-зависимости-dependencies-и-сабчарты)
14. [Ловушки YAML, которые выглядят как ошибки Helm](#14-ловушки-yaml-которые-выглядят-как-ошибки-helm)
15. [Алгоритм чтения незнакомого чарта](#15-алгоритм-чтения-незнакомого-чарта)
16. [How to say it out loud](#16-how-to-say-it-out-loud)

---

## 1. Как читать шаблон: модель рендера

Helm — это шаблонизатор Go `text/template` + библиотека функций Sprig +
несколько собственных функций (`include`, `tpl`, `required`, `lookup`,
`toYaml`). Порядок работы:

1. Склеивает values: `values.yaml` чарта → `-f file.yaml` (по порядку)
   → `--set`. Последний побеждает, словари сливаются по ключам, списки
   заменяются целиком.
2. Рендерит каждый файл из `templates/` как **текст**. Helm не знает,
   что внутри YAML: он просто подставляет строки.
3. Только после этого парсит результат как YAML. Отсюда главная мысль:
   почти все ошибки в чартах — это ошибки отступов и пробелов в
   получившемся тексте, а не в логике шаблона.
4. Файлы, начинающиеся с `_` (`_helpers.tpl`), не рендерятся в
   манифесты — в них только `define`.

```bash
helm template rel ./chart                       # весь рендер
helm template rel ./chart -s templates/deployment.yaml   # один файл
helm template rel ./chart --debug               # показать даже битый YAML
helm lint ./chart -f values-prod.yaml           # lint с нужными values
```

## 2. Действия `{{ }}`, контекст `.` и корень `$`

Всё внутри `{{ }}` — действие (action). Всё снаружи копируется как есть.
Точка `.` — текущий контекст. На верхнем уровне файла это корневой
объект (`.Values`, `.Release`, ...). `with` и `range` переопределяют
точку; `$` всегда указывает на корень.

```yaml
name: {{ .Release.Name }}        # . = корень
{{- range .Values.hosts }}
- {{ . }}.{{ $.Values.domain }}  # . = элемент списка, $ = корень
{{- end }}
```

- ⚠️ Внутри `range`/`with` обращение `.Values.x` даёт ошибку
  `nil pointer evaluating interface {}.x`: точка уже не корень.
  Решение — `$.Values.x`.
- ⚠️ Внутри `define` `$` — это то, что передали в `include`, а не
  глобальный корень. Поэтому в `include` почти всегда передают `.`
  или `$`.

## 3. Встроенные объекты и `.Values`

| Объект | Что внутри | Пример значения |
| :--- | :--- | :--- |
| `.Values` | склеенные values | `.Values.image.tag` |
| `.Release.Name` / `.Namespace` | имя релиза, namespace | `orders`, `prod` |
| `.Release.Revision` | номер ревизии (1 при install, +1 при upgrade) | `7` |
| `.Release.IsInstall` / `.IsUpgrade` | тип операции | `true` |
| `.Release.Service` | всегда `Helm` | `Helm` |
| `.Chart.Name` / `.Version` / `.AppVersion` | поля `Chart.yaml` (с заглавной буквы!) | `orders-api`, `1.8.0` |
| `.Capabilities.KubeVersion` | версия кластера (при `template` — дефолтная) | `v1.32.0` |
| `.Capabilities.APIVersions.Has` | есть ли API в кластере | `"monitoring.coreos.com/v1"` |
| `.Template.Name` / `.BasePath` | путь текущего шаблона | `orders-api/templates` |
| `.Files.Get` / `.Files.Glob` | файлы чарта вне `templates/` | `.Files.Get "conf/app.ini"` |

```yaml
image: "{{ .Values.image.repository }}:{{ .Values.image.tag }}"
{{- if .Capabilities.APIVersions.Has "monitoring.coreos.com/v1" }}
# render ServiceMonitor only when Prometheus Operator CRDs exist
{{- end }}
```

- ⚠️ `.Values.a.b.c`, когда `a` отсутствует, — ошибка `nil pointer`.
  Защита: `((.Values.a).b)`, `dig "a" "b" "default" .Values` или
  `default dict .Values.a`.
- ⚠️ Ключ с дефисом нельзя прочитать через точку: `.Values.email-worker`
  не работает. Нужно `index .Values "email-worker"`.
- ⚠️ `--set a=1` сохраняет int64, а `-f` с тем же `a: 1` даёт
  float64. Отсюда редкие `1e+06` в выводе — лечится `| int`.

## 4. Пайплайны и функции

Пайплайн `|` передаёт результат слева **последним** аргументом функции
справа. Поэтому `x | default "a"` равно `default "a" x`.

```yaml
env: {{ .Values.env | default "dev" | upper | quote }}   # "DEV"
host: {{ printf "%s.%s" .Values.name .Values.domain }}
```

- ⚠️ Порядок аргументов: `default "dev" .Values.env`, а не
  наоборот. Значение по умолчанию идёт первым, поэтому оно удобно
  встаёт в пайплайн.
- ⚠️ Скобки нужны для вложенных вызовов:
  `default (include "x.fullname" .) .Values.name`.
- Список всех функций: `helm` docs → Template Function List (Sprig +
  Helm-специфичные).

## 5. Управление пробелами `{{-` / `-}}`

`{{-` срезает все пробелы и переводы строк **слева** от действия,
`-}}` — **справа**. Дефис обязательно с пробелом: `{{- x }}`, а не
`{{-x}}` (это будет число `-x`).

```yaml
bad:
  {{ if .Values.enabled }}
  x: 1
  {{ end }}
good:
  {{- if .Values.enabled }}
  x: 1
  {{- end }}
```

Рендер (`helm template --debug | cat -A`):

```text
bad:
  ␠␠
  x: 1
  ␠␠
good:
  x: 1
```

- Правило: строка, где стоит только управляющее действие (`if`,
  `end`, `range`, `with`, `define`), начинается с `{{-`. Тогда она
  целиком исчезает вместе со своим переводом строки.
- ⚠️ `-}}` в конце строки «приклеит» следующую строку к текущей:
  `labels: {{ x -}}` + новая строка `app: y` → `labels: xapp: y`.
- ⚠️ `-}}` используют на `define`: `{{- define "x" -}}` срезает
  перевод строки после заголовка, иначе результат `include` начнётся
  с пустой строки.

## 6. Условия: `if` / `else if` / `else`

`if` проверяет «пустоту»: ложь — это `false`, `0`, `""`, `nil`,
пустой список/словарь. Логика — функциями: `and`, `or`, `not`, `eq`,
`ne`, `lt`, `gt`.

```yaml
{{- if and .Values.ingress.enabled (not .Values.ingress.internal) }}
scheme: internet-facing
{{- else if .Values.ingress.enabled }}
scheme: internal
{{- else }}
# ingress disabled
{{- end }}
replicas: {{ ternary 1 3 (eq .Values.env "dev") }}
```

- ⚠️ `and`/`or` в Helm 3 вычисляют все аргументы (без короткого
  замыкания в старых версиях Go): `and .Values.a .Values.a.b` может
  упасть с `nil pointer`, если `a` нет. Безопаснее вложенные `if` или
  `dig`.
- ⚠️ `eq` строго сравнивает типы: `eq .Values.port 80` ложно, если
  `port` пришёл как float64 из `-f`. Используйте `eq (int .Values.port)
  80`.
- ⚠️ Нельзя отличить «не задано» от `false`/`0` через `if`. Для этого
  `hasKey .Values "replicas"` или `kindIs "invalid" .Values.x`.

## 7. `with` — смена контекста

`with X` = «если X не пустой — войти внутрь и сделать `. = X`». Чаще
всего используется для необязательных блоков: `annotations`,
`nodeSelector`, `tolerations`.

```yaml
{{- with .Values.nodeSelector }}
nodeSelector:
  {{- toYaml . | nindent 2 }}
{{- end }}
```

- ⚠️ Внутри `with` нет доступа к `.Values`/`.Release` через точку —
  только через `$`. Это самый частый вопрос на собеседовании про
  `with`.
- `with` поддерживает `else`: `{{- with .Values.x }}...{{- else }}
  ...{{- end }}`.

## 8. `range` — циклы по спискам и словарям

```yaml
# list: . = element
{{- range .Values.extraEnv }}
- name: {{ .name }}
  value: {{ .value | quote }}
{{- end }}

# list with index
{{- range $i, $host := .Values.hosts }}
- id: {{ $i }}
  host: {{ $host }}
{{- end }}

# map: key/value, keys are iterated in sorted order
{{- range $key, $value := .Values.env }}
{{ $key }}: {{ $value | quote }}
{{- end }}

# fixed count
{{- range $i := until 3 }}
- shard-{{ $i }}
{{- end }}
```

- ⚠️ Словарь обходится в **отсортированном** порядке ключей, а не в
  порядке из `values.yaml` (проверено: `{b: 2, a: 1}` → `a=1;b=2`).
- ⚠️ Вложенный `range` переопределяет точку ещё раз: во внутреннем
  цикле внешний элемент виден только через переменную. Пример —
  `ingress.yaml` в упражнениях: `$fullName` и `$svcPort` вынесены в
  переменные именно для этого.
- ⚠️ `range` по `nil` просто ничего не выводит, ошибки нет. Пустой
  список не ловится — используйте `required` или `fail`.

## 9. Переменные

`$name := value` объявляет, `$name = value` переприсваивает. Область
видимости — до `end` блока, где переменная объявлена.

```yaml
{{- $fullName := include "app.fullname" . }}
{{- $password := randAlphaNum 32 | b64enc }}
{{- if $existing }}
{{- $password = index $existing.data "password" }}
{{- end }}
password: {{ $password }}
```

- ⚠️ `:=` внутри `if` создаёт **новую** переменную, видимую только в
  этом `if`. Снаружи останется старое значение. Чтобы изменить
  внешнюю переменную — `=`.
- Зачем переменные: (1) не вызывать `include` много раз; (2) донести
  значение внутрь `range`/`with`, где точка уже другая.

## 10. `define` / `include` / `template` и `_helpers.tpl`

`define` объявляет именованный шаблон (по сути функцию без return —
она «печатает» текст). Имена глобальные для чарта **и всех
сабчартов**, поэтому их префиксуют именем чарта: `orders.fullname`.

```yaml
{{/* templates/_helpers.tpl */}}
{{- define "orders.selectorLabels" -}}
app.kubernetes.io/name: {{ .Chart.Name }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}
```

```yaml
# templates/deployment.yaml
metadata:
  labels:
    {{- include "orders.selectorLabels" . | nindent 4 }}
```

| | `include` | `template` |
| :--- | :--- | :--- |
| Что это | функция, возвращает строку | действие Go, печатает сразу |
| Можно в пайплайн (`\| nindent 4`) | да | нет |
| Где используют | везде в Helm | почти никогда |

- ⚠️ `{{ template "x" . | upper }}` падает: `wrong type for value;
  expected string; got chartutil.Values` — `| upper` применяется к
  аргументу `.`, а не к выводу. Поэтому в Helm пишут `include`.
- ⚠️ Второй аргумент `include` — контекст. `include "x" .Values`
  отдаст внутрь только values: `.Release` там уже не будет.
  Несколько значений передают через `dict`:
  `include "x" (dict "root" $ "port" 8080)`.
- ⚠️ Два `define` с одинаковым именем (например, в двух сабчартах) —
  молча побеждает последний загруженный.
- Типовой состав `_helpers.tpl` (как у `helm create`): `name`,
  `fullname` (с `fullnameOverride` и усечением до 63 символов — лимит
  DNS-метки), `chart`, `labels`, `selectorLabels`,
  `serviceAccountName`.

## 11. Функции, которые встречаются в каждом чарте

| Функция | Что делает | Пример |
| :--- | :--- | :--- |
| `default` | значение, если пусто | `.Values.tag \| default .Chart.AppVersion` |
| `required` | ошибка рендера с сообщением, если пусто | `required "db.host is required" .Values.db.host` |
| `quote` / `squote` | обернуть в кавычки | `{{ .Values.port \| quote }}` → `"8080"` |
| `toYaml` | структура → YAML-текст | `toYaml .Values.resources` |
| `indent N` / `nindent N` | отступ N пробелов; `nindent` ещё и `\n` в начале | `toYaml . \| nindent 8` |
| `tpl` | отрендерить **строку** из values как шаблон | `tpl .Values.configTemplate .` |
| `lookup` | прочитать объект из кластера | `lookup "v1" "Secret" ns name` |
| `printf` | форматирование | `printf "%s-%s" .Release.Name "db"` |
| `trunc` / `trimSuffix` | обрезка | `trunc 63 \| trimSuffix "-"` |
| `b64enc` / `sha256sum` | кодирование / хэш | `include (print $.Template.BasePath "/cm.yaml") . \| sha256sum` |
| `dict` / `list` / `merge` / `index` / `dig` | работа со структурами | `index .Values "email-worker"` |
| `fail` | явная ошибка | `{{ fail "use ingress.hosts" }}` |

**`default`.**

```yaml
replicas: {{ .Values.replicas | default 3 }}
```

- ⚠️ `0`, `false`, `""` считаются пустыми. При `replicas: 0`
  получится `3`, при `debug: false | default true` — `true`
  (оба проверены). Для булевых флагов и нулей `default` не подходит:
  `hasKey` или `ternary`.

**`required`.**

- Рендер падает с понятным сообщением:
  `execution error at (demo/templates/deployment.yaml:35:24):
  database.host is required`.
- ⚠️ `helm lint` без нужных values тоже падает — в CI передают
  `-f ci-values.yaml` или `--set`.

**`toYaml` + `nindent`** — главный приём для вставки структур:

```yaml
resources:
  {{- toYaml .Values.resources | nindent 2 }}
```

Почему `nindent`, а не `indent`: `{{-` съедает перевод строки и отступ
перед действием, а `nindent` сам ставит `\n` и отступ перед
**каждой** строкой. С `indent` первая строка остаётся на строке ключа
(проверено):

```text
labels:     team: payments      # indent 4: invalid YAML
    tier: backend
labels:                         # nindent 4: ok
    team: payments
    tier: backend
```

- ⚠️ Число в `nindent` = отступ, на котором должен оказаться
  вложенный блок. Перенесли блок на уровень глубже — меняйте число.
- ⚠️ `toYaml` пустого словаря даёт `{}`, а не пустоту — поэтому его
  оборачивают в `with`.

**`tpl`** — values сами содержат шаблон:

```yaml
# values.yaml
env:
  - name: SQS_QUEUE_URL
    value: "https://sqs.{{ .Values.global.awsRegion }}.amazonaws.com/123456789012/{{ .Release.Name }}-orders"
# template (inside range, so the root is passed as $)
value: {{ tpl .value $ | quote }}
```

- ⚠️ Второй аргумент — контекст для рендера. Внутри `range` это `$`,
  иначе `.Values` в строке не найдётся.

**`lookup`** — читает живой объект из API-сервера:

```yaml
{{- $old := lookup "v1" "Secret" .Release.Namespace "orders-db" }}
{{- if $old }}
password: {{ index $old.data "password" }}
{{- end }}
```

- Возвращает словарь объекта, пустой словарь, если объекта нет, или
  список при пустом имени (`lookup "v1" "Pod" "ns" ""` → `.items`).
- ⚠️ В `helm template` и `helm install --dry-run` (client) кластера
  нет — `lookup` **всегда** возвращает пустой словарь (проверено:
  `kindOf` → `map`). Ветка «объект найден» видна только при реальном
  install/upgrade или `--dry-run=server`.
- ⚠️ Из-за этого в GitOps (ArgoCD рендерит через `helm template`)
  `lookup` не работает: пароль из примера выше будет новым при каждой
  синхронизации.

## 12. Хуки (hooks)

Хук — обычный манифест с аннотацией `helm.sh/hook`. Helm создаёт его
не вместе с остальными ресурсами, а в заданный момент жизненного цикла,
и **ждёт** завершения (для Job — успеха).

```yaml
metadata:
  annotations:
    "helm.sh/hook": pre-install,pre-upgrade
    "helm.sh/hook-weight": "-5"
    "helm.sh/hook-delete-policy": before-hook-creation,hook-succeeded
```

| Хук | Когда |
| :--- | :--- |
| `pre-install` / `post-install` | до / после создания ресурсов при первой установке |
| `pre-upgrade` / `post-upgrade` | до / после обновления |
| `pre-delete` / `post-delete` | до / после удаления |
| `pre-rollback` / `post-rollback` | до / после отката |
| `test` | только по `helm test` |

| Политика удаления | Смысл |
| :--- | :--- |
| `before-hook-creation` | удалить старый хук перед созданием нового (по умолчанию, если политика не задана) |
| `hook-succeeded` | удалить после успеха |
| `hook-failed` | удалить после ошибки (обычно не ставят — теряются логи) |

- Вес (`hook-weight`, строка!) задаёт порядок внутри одной фазы: от
  меньшего к большему.
- ⚠️ `pre-install` выполняется **до** создания обычных ресурсов чарта.
  Если Job миграции ссылается на Secret, ConfigMap или ServiceAccount
  из этого же чарта, при первой установке их ещё нет. Решение: сделать
  эти ресурсы тоже хуками с меньшим весом. Разбор — упражнение 4.
- ⚠️ Хуки не входят в релиз: `helm uninstall` их не удаляет, и
  `helm rollback` их не откатывает. Убирают их только delete-policy.
- ⚠️ `helm upgrade --wait` ждёт обычные ресурсы, а хуки Helm ждёт
  всегда; таймаут общий — `--timeout` (по умолчанию 5m).

## 13. Зависимости (dependencies) и сабчарты

Зависимости объявляются в `Chart.yaml` и скачиваются в `charts/`
командой `helm dependency update` (по `Chart.lock` — `helm dependency
build`).

```yaml
# Chart.yaml
dependencies:
  - name: worker                 # chart name in the repository
    alias: email-worker          # name inside this release
    version: ~0.3.0              # semver range
    repository: file://charts/worker   # or https://..., oci://...
    condition: email-worker.enabled
    tags: [billing]
```

```yaml
# values.yaml of the parent chart
global:
  awsRegion: eu-central-1        # visible as .Values.global.* everywhere
email-worker:                    # key == alias (or name): goes to subchart
  enabled: true
  queue: emails                  # subchart sees it as .Values.queue
tags:
  billing: true
```

- Values сабчарту передаются под ключом его имени/алиаса. Внутри
  сабчарта префикса нет: `email-worker.queue` → `.Values.queue`.
- `global` — единственное, что видно и в родителе, и во всех
  сабчартах.
- `alias` позволяет подключить один чарт дважды с разными values;
  `.Chart.Name` внутри сабчарта становится равным алиасу (проверено:
  `orders-api-email-worker`).
- ⚠️ `condition` важнее `tags`: если путь из `condition` существует в
  values, `tags` игнорируются (проверено: `tags.billing: false` +
  `invoice-worker.enabled: true` → сабчарт рендерится).
- ⚠️ Сабчарт не видит values родителя (кроме `global`), а родитель
  не может взять `define` из сабчарта по контексту сабчарта — только
  через `import-values` или library chart.
- ⚠️ `version: ~0.3.0` — диапазон: `>=0.3.0 <0.4.0`. Точная фиксация
  — в `Chart.lock`; без `helm dependency build` в CI можно получить
  другую патч-версию.
- `type: library` — чарт только с `define`, без манифестов; его
  подключают ради общих хелперов.

## 14. Ловушки YAML, которые выглядят как ошибки Helm

Helm парсит values по YAML 1.1. Найдено при проверке этого справочника:

- `list: [x, y]` → `y` превращается в `true`. То же с `yes/no/on/off`.
- Ключ `on:` в values читается как булев ключ `true`, и `.Values.on`
  пустой.
- Версии и теги: `tag: 1.10` → число `1.1`. Теги и версии всегда в
  кавычках: `tag: "1.10"`.
- Строки с `:` или `{` в начале (`'[{"HTTPS":443}]'`) нужно брать в
  одинарные кавычки, иначе YAML прочитает их как структуру.

## 15. Алгоритм чтения незнакомого чарта

1. `Chart.yaml`: имя, `version` против `appVersion`, `dependencies`
   (что ещё поставится, при каких `condition`).
2. `values.yaml`: какие ручки есть и какие значения по умолчанию.
3. `_helpers.tpl`: как формируются имена и labels — от этого зависят
   селекторы и имена всех ресурсов.
4. Каждый шаблон: сначала внешние `if` (рендерится ли файл вообще),
   потом `with`/`range`, потом отдельные значения.
5. Аннотации `helm.sh/hook*`: что выполнится вне основного релиза.
6. Проверка гипотез: `helm template rel . -f values-prod.yaml -s
   templates/x.yaml`.

## 16. How to say it out loud

Фразы для устного разбора чарта на собеседовании:

- *"This is a named template defined in `_helpers.tpl`; every manifest
  includes it, so all resources share the same name and selector
  labels."*
- *"Here we iterate over `ingress.hosts`, and inside there is a nested
  range over paths — that's why the service name is stored in a
  variable first: the dot is rebound inside the loop."*
- *"`toYaml` turns the resources map into YAML text, and `nindent 12`
  puts it on a new line at the right indentation level."*
- *"This block is wrapped in `with`, so it's rendered only when the
  value is non-empty; inside it we use the dollar sign to get back to
  the root context."*
- *"This Job is a pre-install/pre-upgrade hook: Helm runs it before
  the main resources and waits for it to succeed, so the migration
  happens before the new pods start."*

> Проверка: `helm lint` и `helm template` (Helm v3.17.4) на
> `snippets/demo-chart/` и `03_exercises/orders-api/` с `values.yaml`
> и `values-prod.yaml`; ловушки `default`, порядок `range` по словарю,
> `template | upper`, `indent`/`nindent`, `lookup` без кластера, YAML
> 1.1 (`y`, `on`), `condition` vs `tags`, alias → `.Chart.Name`
> проверены рендером. Не проверено: поведение хуков и `lookup` на
> живом кластере (нужен kind), `--dry-run=server`.
