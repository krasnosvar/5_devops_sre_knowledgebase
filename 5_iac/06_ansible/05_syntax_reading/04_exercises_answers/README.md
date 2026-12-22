# Ответы — Чтение синтаксиса Ansible

Все ответы соответствуют упражнениям из
[`../03_exercises/`](../03_exercises/). Синтаксис проверен
`ansible-playbook --syntax-check`.

---

## 01 — Фильтры и условия (`01_loop_when_filters.yml`)

### Разбор
- В таске `Create mount directories` фильтр
  `selectattr('enabled', 'equalto', true) | list` отбирает из списка
  `ebs_mounts` только первые два тома (`/var/lib/containerd` и
  `/var/log/pods`). Третий элемент (`/tmp/scratch`) исключается, так
  как `enabled: false`.
- Директива `loop_control.label` выводит в консоль аккуратную строку
  вида `/var/lib/containerd (100GB)` вместо громоздкого JSON-дампа.
- В таске `Apply sysctl tuning` словарь преобразуется в список объектов
  через `dict2items`: `[{key: 'vm.max_map_count', value: 262144}, ...]`.
- Условие `when`:
  1. `node_env == "production"` — истинно.
  2. `item.value | int > 100000` — фильтр отсекает малые значения.
     Оба параметра (`262144` и `2097152`) больше 100000, поэтому оба
     будут применены в ядре.

---

## 02 — Хэндлеры и flush (`02_handlers_flush.yml`)

### Разбор
- Таска `Render containerd configuration` копирует файл и вызывает
  `notify` для двух хэндлеров: `Restart containerd` и `Restart kubelet`.
- По умолчанию хэндлеры выполняются **только в самом конце** плейбука.
- Однако строка `ansible.builtin.meta: flush_handlers` принудительно
  заставляет Ansible выполнить все накопленные хэндлеры **прямо сейчас**,
  не дожидаясь окончания плея.
- В результате `containerd` и `kubelet` будут перезапущены **до** того,
  как начнет выполняться следующая таска проверки `crictl info`.
- `changed_when: false` в последней таске гарантирует, что проверочная
  команда не переведет статус хоста в `changed` (идемпотентность).

---

## 03 — Приоритет переменных (`03_role_vars_precedence.yml`)

### Разбор
- Выражение `custom_endpoint | default(cluster_endpoint, true)`:
  поскольку `custom_endpoint` не задана, сработает дефолт
  `https://k8s.internal:6443`. Аргумент `true` гарантирует, что если бы
  переменная была пустой строкой `""`, также применился бы дефолт.
- Фильтр `combine({'DynamicResourceAllocation': true})`:
  выполняет слияние словарей. Ключ `DynamicResourceAllocation`, который
  в исходном `feature_gates` был равен `false`, перезаписывается в
  `true`. Ключ `EphemeralContainers: true` сохраняется.
- Модуль `set_fact` сохраняет эти переменные в факты хоста, которые
  имеют приоритет выше обычных переменных плейбука и инвентаря.
