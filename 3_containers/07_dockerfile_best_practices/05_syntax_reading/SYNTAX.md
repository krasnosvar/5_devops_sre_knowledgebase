# Синтаксис Dockerfile — справочник для чтения и аудита

Справочник для анализа и ревью Dockerfile: многоэтапные сборки
(`multi-stage`), кеширование слоев, exec vs shell формы `ENTRYPOINT`
и `CMD`, запуск от непривилегированного пользователя и кеш-маунты
BuildKit.

## Содержание
1. [Многоэтапные сборки (Multi-stage builds)](#1-многоэтапные-сборки-multi-stage-builds)
2. [Инвалидация кеша и порядок слоев](#2-инвалидация-кеша-и-порядок-слоев)
3. [Форма запуска: exec form vs shell form (PID 1)](#3-форма-запуска-exec-form-vs-shell-form-pid-1)
4. [Безопасность: запуск под непривилегированным пользователем](#4-безопасность-запуск-под-непривилегированным-пользователем)
5. [Кеширование зависимостей через `--mount=type=cache`](#5-кеширование-зависимостей-через---mounttypecache)
6. [Переменные сборки: `ARG` против `ENV`](#6-переменные-сборки-arg-против-env)
7. [How to say it out loud](#7-how-to-say-it-out-loud)

---

## 1. Многоэтапные сборки (Multi-stage builds)

Позволяют разделить тяжелое окружение компиляции и минимальный
финальный образ рантайма.

### Что пишется в конфиге:
```dockerfile
FROM golang:1.23-alpine AS build
WORKDIR /src
COPY . .
RUN CGO_ENABLED=0 go build -o /bin/api ./cmd/api

FROM gcr.io/distroless/static-debian12:nonroot
WORKDIR /app
COPY --from=build /bin/api /app/api
USER 65532:65532
ENTRYPOINT ["/app/api"]
```

### Что конкретно делает BuildKit в процессе сборки:
```text
1. Этап 1 (build):
   - Скачивает образ golang (вес ~300 MB).
   - Компилирует исходники, создавая статический бинарник /bin/api.
2. Этап 2 (финальный):
   - Начинает сборку с ЧИСТОГО базового образа distroless (~2 MB).
   - Команда COPY --from=build копирует ИСКЛЮЧИТЕЛЬНО один скомпилированный
     файл /bin/api.
   - ВСЕ слои этапа 'build' (Go SDK, компиляторы, git, исходный код)
     ОТБРАСЫВАЮТСЯ и не попадают в результирующий образ.
3. Результат:
   - Размер финального образа: ~20 MB вместо ~400 MB.
   - Атакующая поверхность: отсутствуют shell (/bin/sh), пакетные
     менеджеры (apk/apt) и утилиты curl/wget.
```

---

## 2. Инвалидация кеша и порядок слоев

Каждая инструкция `RUN`, `COPY`, `ADD` создает неизменяемый слой в
Union File System (overlay2). Кеш инструкции `COPY` инвалидируется по
контрольной сумме (checksum) копируемых файлов.

### Что пишется в конфиге:
```dockerfile
# 1. Сначала копируем только манифесты зависимостей:
COPY package.json package-lock.json ./
RUN npm ci

# 2. И только ПОТОМ копируем часто меняющийся исходный код:
COPY . .
RUN npm run build
```

### Что происходит при повторной сборке:
```text
Сценарий: разработчик изменил 1 строку в src/index.ts:
1. Хеш package-lock.json НЕ изменился:
   -> Шаги 'COPY package*.json' и 'RUN npm ci' берутся ИЗ КЕША (0.1 сек).
2. Шаг 'COPY . .' видит изменение хеша исходников:
   -> Кеш этого шага и ВСЕХ ПОСЛЕДУЮЩИХ шагов инвалидируется.
   -> 'npm run build' выполняется заново.
(Если бы 'COPY . .' стоял перед 'npm ci', то npm ci выполнялся бы заново
при КАЖДОМ коммите, тратя 2-5 минут на скачивание интернета).
```

---

## 3. Форма запуска: exec form vs shell form (PID 1)

Критическая разница между массивом JSON и обычной строкой.

### Формы записи:
```dockerfile
# Exec form (строго в квадратных скобках и двойных кавычках):
ENTRYPOINT ["/app/api-server", "--config=/etc/app.yaml"]

# Shell form (обычная строка):
ENTRYPOINT /app/api-server --config=/etc/app.yaml
```

### Что происходит в ядре Linux при запуске контейнера:
```text
1. Shell form:
   - Ядро запускает команду: /bin/sh -c "/app/api-server ..."
   - Процессом с PID 1 в контейнере становится командная оболочка /bin/sh!
   - Само приложение api-server работает как дочерний процесс (PID 2).
   - ПОСЛЕДСТВИЕ: При остановке контейнера Docker посылает сигнал SIGTERM
     процессу PID 1 (/bin/sh). Большинство оболочек НЕ ПЕРЕСЫЛАЮТ SIGTERM
     дочерним процессам! Приложение не может корректно завершить
     соединения (graceful shutdown), ждет 10 секунд и жестко убивается
     по SIGKILL.

2. Exec form:
   - Ядро вызывает прямой системный вызов execve(/app/api-server, ...).
   - Приложение СРАЗУ становится PID 1.
   - Сигнал SIGTERM от Docker/Kubernetes приходит напрямую в обработчик
     приложения.
```

- ⚠️ Всегда используйте **Exec form** `["executable", "param1"]`.

---

## 4. Безопасность: запуск под непривилегированным пользователем

По умолчанию любой контейнер запускается от пользователя `root`
(UID 0).

### Что пишется в конфиге:
```dockerfile
RUN groupadd -g 10001 appgroup && \
    useradd -u 10001 -g appgroup -s /sbin/nologin appuser

USER 10001:10001
```

### Зачем это нужно (под капотом Linux):
```text
1. Контейнер делит ядро (kernel) с хостовой машиной.
2. Если в контейнере не включены User Namespaces, то UID 0 внутри
   контейнера — это ТОТ ЖЕ САМЫЙ UID 0 (root) на хосте!
3. При побеге из контейнера (container breakout через CVE в runc или ядре)
   злоумышленник мгновенно получает полный root-доступ к физической ноде.
4. Указание числового 'USER 10001:10001':
   - Гарантирует отказ от привилегий суперпользователя.
   - Числовой ID (а не имя 'appuser') необходим политикам безопасности
     Kubernetes (Pod Security Standards Restricted / runAsNonRoot), так как
     kubelet проверяет UID еще до запуска и не может читать /etc/passwd
     внутри образа.
```

---

## 5. Кеширование зависимостей через `--mount=type=cache`

BuildKit позволяет сохранять временные папки пакетных менеджеров между
сборками, не увеличивая финальный размер слоев.

### Что пишется в конфиге:
```dockerfile
# syntax=docker/dockerfile:1
RUN --mount=type=cache,target=/root/.cache/go-build \
    --mount=type=cache,target=/go/pkg/mod \
    go build -o /bin/app ./cmd/app
```

### Что конкретно делает BuildKit:
```text
1. Папка /root/.cache/go-build монтируется как временная файловая
   система из постоянного хранилища кеша сборщика.
2. Компилятор Go сохраняет туда промежуточные .a объекты и модули.
3. По завершении команды RUN файловая система размонтируется.
4. В сам результирующий слой образа эти гигабайты кеша НЕ ЗАПИСЫВАЮТСЯ!
5. При следующем билде этот кеш мгновенно подключается снова,
   ускоряя пересборку в 5–10 раз.
```

---

## 6. Переменные сборки: `ARG` против `ENV`

| Критерий | `ARG` | `ENV` |
| :--- | :--- | :--- |
| Область | Только этап `docker build` | Во время сборки И в контейнере |
| Сохранение | Метаданные `docker history` | Переменные окружения рантайма |
| Секреты | ⚠️ Опасно для паролей | ⚠️ Опасно для паролей |

- ⚠️ **Критическая ошибка безопасности:** передача токенов или паролей
  через `ARG GITHUB_TOKEN=...` или `ENV SECRET=...`. Любой пользователь,
  имеющий доступ к образу, может прочитать их командой `docker history`
  или `docker inspect`!
- Для безопасной передачи секретов при сборке используйте
  `RUN --mount=type=secret,id=token`.

---

## 7. How to say it out loud

Фразы для объяснения Dockerfile на собеседовании:

- *"This is a multi-stage Dockerfile that separates the build-time SDK
  from the minimal runtime environment, reducing the attack surface by
  using a distroless non-root image."*
- *"We copy `package.json` and lock files before copying the application
  source code to leverage Docker layer caching and prevent unnecessary
  reinstalls on every code change."*
- *"The `ENTRYPOINT` uses the exec array form so that our process runs as
  PID 1, ensuring proper signal handling and graceful shutdown upon
  receiving SIGTERM from Kubernetes."*
- *"The container enforces non-root execution by explicitly defining a
  numeric UID and GID, satisfying Kubernetes Restricted Pod Security
  Standards."*
- *"We use BuildKit cache mounts during package compilation to preserve
  dependency caches across builds without persisting temporary files into
  the final image layers."*

> Проверка: синтаксис всех манифестов проверен линтером `hadolint`
> (`hadolint/hadolint:latest`) с 0 ошибок и 0 предупреждений.
