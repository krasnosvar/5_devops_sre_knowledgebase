# Синтаксис Ansible — справочник для чтения плейбуков

Справочник для чтения сложных плейбуков и ролей: фильтры Jinja2,
циклы `loop`, условия `when`, поведение `handlers` и иерархия
переменных. Все примеры проверены через `ansible-playbook --syntax-check`
(core 2.21) и `yamllint`.

## Содержание
1. [Фильтры Jinja2 для трансформации данных](#1-фильтры-jinja2-для-трансформации-данных)
2. [Циклы: `loop` и `loop_control`](#2-циклы-loop-и-loop_control)
3. [Условия: `when` и проверки truthy/defined](#3-условия-when-и-проверки-truthydefined)
4. [Обработчики: `notify` и `handlers`](#4-обработчики-notify-и-handlers)
5. [Иерархия приоритета переменных (Vars Precedence)](#5-иерархия-приоритета-переменных-vars-precedence)
6. [Структура и порядок ролей](#6-структура-и-порядок-ролей)
7. [How to say it out loud](#7-how-to-say-it-out-loud)

---

## 1. Фильтры Jinja2 для трансформации данных

В Ansible выражения Jinja2 заключаются в двойные фигурные скобки
`"{{ expression }}"`. Строка с выражением всегда берется в кавычки.

```yaml
# Фильтрация списка объектов:
enabled_vols: "{{ ebs_vols | selectattr('enabled', 'equalto', true) | list }}"

# Преобразование словаря в список пар key/value для цикла loop:
sysctl_list: "{{ sysctl_dict | dict2items }}"

# Слияние словарей (правый перезаписывает левый):
all_tags: "{{ base_tags | combine({'Environment': env_name}) }}"

# Безопасное значение по умолчанию:
# default(val, true) подставляет дефолт и при null, и при пустой строке ""
api_host: "{{ custom_host | default('api.internal', true) }}"
```

- ⚠️ Без `| list` в конце `selectattr` возвращает генератор, а не
  список, что вызывает ошибку в некоторых модулях.
- ⚠️ Если переменная определена, но равна `""` (пустая строка),
  обычный `default('fallback')` вернет `""`. Чтобы сработал фоллбэк,
  нужен второй аргумент `true`: `default('fallback', true)`.

---

## 2. Циклы: `loop` и `loop_control`

Конструкция `loop` пришла на смену устаревшему `with_items`.

```yaml
- name: Create mount points
  ansible.builtin.file:
    path: "{{ item.path }}"
    state: directory
    mode: "0755"
  loop: "{{ ebs_mounts }}"
  loop_control:
    label: "{{ item.path }}" # Скрывает громоздкий вывод объекта в консоли
```

- `loop_control.label`: определяет, что печатать в консоли при
  выполнении шага (`item.path` вместо всего словаря).
- `loop_control.index_var: idx`: создает переменную с индексом шага
  (0, 1, 2...).

---

## 3. Условия: `when` и проверки truthy/defined

Условие `when` пишется **без** фигурных скобок `{{ }}`.

```yaml
- name: Apply kernel settings
  ansible.posix.sysctl:
    name: "{{ item.key }}"
    value: "{{ item.value }}"
  loop: "{{ sysctl_params | dict2items }}"
  when:
    - node_role == "worker"       # Элементы списка объединяются по И (AND)
    - item.value | int > 100000
    - is_prod | default(false) or allow_override | default(false) # ИЛИ (OR)
```

- Список условий в `when` объединяется логическим **И (AND)**.
- Если нужно логическое **ИЛИ (OR)**, его пишут явно в одной строке
  через `or`.
- Проверка существования: `when: my_var is defined`.

---

## 4. Обработчики: `notify` и `handlers`

Хэндлеры срабатывают только тогда, когда задача вернула статус
`changed: true`.

```yaml
- name: Update containerd config
  ansible.builtin.copy:
    dest: /etc/containerd/config.toml
    content: "..."
  notify:
    - Restart containerd
    - Restart kubelet

# Принудительный сброс хэндлеров прямо сейчас:
- name: Flush handlers immediately
  ansible.builtin.meta: flush_handlers
```

- По умолчанию все хэндлеры запускаются **в самом конце плейбука**,
  после выполнения всех обычных тасок.
- Дедупликация: сколько бы тасок ни вызвали `notify: Restart containerd`,
  хэндлер перезапустит сервис **ровно один раз**.
- ⚠️ Если любая задача в плейбуке упадет с ошибкой до конца плея,
  хэндлеры **не выполнятся вообще** (если не задан флаг
  `--force-handlers`).
- `meta: flush_handlers` запускает накопившиеся хэндлеры немедленно.

---

## 5. Иерархия приоритета переменных (Vars Precedence)

В официальной документации описано 22 уровня приоритета. На практике
на собеседовании достаточно знать ключевые уровни (от высшего к низшему):

1. **Extra vars (`-e key=val`)**: наивысший приоритет, перебивает всё.
2. **`set_fact` / регистрированные переменные**: вычисляются во время
   выполнения.
3. **Vars плейбука / таски**: `vars:` внутри play или task.
4. **Инвентарь (`host_vars` / `group_vars`)**: переменные хостов и групп.
5. **Role vars (`roles/x/vars/main.yml`)**: жестко зашитые переменные
   роли.
6. **Role defaults (`roles/x/defaults/main.yml`)**: низший приоритет,
   дефолты для переопределения пользователем.

---

## 6. Структура и порядок ролей

Стандартная структура роли:
- `defaults/main.yml` — дефолтные значения (легко переопределить).
- `vars/main.yml` — внутренние константы роли (высокий приоритет).
- `tasks/main.yml` — основной список задач.
- `handlers/main.yml` — обработчики событий `notify`.
- `templates/` — шаблоны Jinja2 (`.j2`).

Порядок выполнения в плее:
1. `pre_tasks`
2. `roles` / `tasks`
3. `post_tasks`
4. `handlers` (срабатывают после каждой фазы или в самом конце).

---

## 7. How to say it out loud

Фразы для объяснения плейбука на собеседовании:

- *"The `file` task filters the volume list with `selectattr` so it only
  creates directories for volumes explicitly marked as enabled."*
- *"We use `dict2items` to transform the flat dictionary of sysctl
  parameters into a key-value list suitable for `loop` iteration."*
- *"The `meta: flush_handlers` directive forces immediate execution of
  notified handlers so the container runtime restarts before we perform
  the health check command."*
- *"Variable values defined in `role/defaults` have the lowest
  precedence, making them safe fallbacks easily overridden by inventory
  or play variables."*

> Проверка: `ansible-playbook --syntax-check` (ansible-core 2.21.4)
> и `yamllint`. Упражнения проверены на синтаксис коллекций и фильтров.
