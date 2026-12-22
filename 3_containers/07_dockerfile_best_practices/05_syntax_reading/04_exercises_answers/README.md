# Ответы к упражнениям по чтению Dockerfile

Разбор 3 упражнений на чтение боевых конфигураций Dockerfile.
Каждый ответ содержит краткую суть манифеста для интервью,
построчный разбор критических полей и поведение рантайма.

---

## Упражнение 1 — Go и Distroless (`01_multistage_go_distroless.Dockerfile`)

### Как объяснить на собеседовании (English):
> "This Dockerfile builds a statically compiled Go binary using a
> multi-stage setup and packages it into a minimal Google distroless
> image. It disables CGO, strips debugging symbols to optimize binary
> size, and enforces non-root execution via a standard numeric UID."

### Построчный разбор:
- `FROM golang:1.23-alpine AS build`: Первый этап (сборочный). Содержит
  полный компилятор Go и сборочные утилиты.
- `COPY go.mod go.sum ./` перед `COPY . .`: Оптимизация кеширования
  слоев. Зависимости скачиваются заново только при изменении
  манифестов модулей.
- `CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -ldflags="-w -s"`:
  - `CGO_ENABLED=0`: Создает полностью статически слинкованный бинарник,
    не требующий glibc/musl.
  - `-ldflags="-w -s"`: Удаляет отладочную информацию DWARF (`-w`) и
    таблицу символов (`-s`), уменьшая размер исполняемого файла на 30–50%.
- `FROM gcr.io/distroless/static-debian12:nonroot`: Финальный этап. В
  образе нет ни shell (`/bin/sh`), ни утилит администрирования.
- `COPY --from=build --chown=65532:65532 /bin/api-server /app/api-server`:
  Копируется только один готовый бинарник с явным назначением прав
  пользователю `nonroot`.
- `USER 65532:65532`: Числовой UID пользователя `nonroot` в distroless
  для соответствия Restricted PSS в Kubernetes.
- `ENTRYPOINT ["/app/api-server"]` + `CMD ["--config=..."]`:
  Exec-форма. `ENTRYPOINT` задает бинарник (PID 1), а `CMD` выступает
  параметрами по умолчанию, которые можно легко переопределить при
  `docker run` или в `args` пода Kubernetes.

---

## Упражнение 2 — Python и изоляция (`02_python_wheels_security.Dockerfile`)

### Как объяснить на собеседовании (English):
> "This is a hardened Python build that isolates C-extension compilation
> tools to a temporary builder stage. It installs dependencies into an
> isolated user local directory, copies them into a slim runtime image,
> and executes under an unprivileged system user without shell access."

### Построчный разбор:
- `FROM python:3.12-slim AS builder`: Сборочный этап. Устанавливает `gcc`
  и заголовки `libpq-dev` для компиляции C-расширений (wheels).
- `pip install --no-cache-dir --user -r requirements.txt`:
  - `--no-cache-dir`: Не сохраняет временные архивы колес в кеше pip.
  - `--user`: Устанавливает пакеты в `/root/.local`.
- `FROM python:3.12-slim AS runner`: Финальный этап. В нем НЕТ
  компилятора `gcc` и заголовочных файлов, что снижает размер и уязвимости.
- `useradd -u 10001 -g appgroup -s /sbin/nologin appuser`: Создание
  системного пользователя без возможности входа в интерактивный shell.
- `COPY --from=builder /root/.local /home/appuser/.local`: Перенос
  готовых скомпилированных библиотек без сборочных инструментов.
- `ENV PYTHONUNBUFFERED=1 PYTHONDONTWRITEBYTECODE=1`:
  - `PYTHONUNBUFFERED=1`: Отключает буферизацию стандартных потоков
    вывода (`stdout`/`stderr`), логи появляются в реальном времени.
  - `PYTHONDONTWRITEBYTECODE=1`: Запрещает создание `.pyc` файлов в
    контейнере.
- `ENTRYPOINT ["python", "-m", "app.main"]`: Exec-форма гарантирует,
  что интерпретатор Python станет PID 1 и корректно обработает сигнал
  SIGTERM.

---

## Упражнение 3 — Node.js и кеш-маунты (`03_node_cache_mounts.Dockerfile`)

### Как объяснить на собеседовании (English):
> "This multi-stage Dockerfile optimizes Node.js dependency management
> and build artifacts. It uses BuildKit cache mounts to accelerate npm
> installs across builds, separates production runtime dependencies from
> build-time devDependencies, and serves the app via a non-root user."

### Построчный разбор:
- `AS deps`: Выделенный этап для установки ТОЛЬКО production-зависимостей
  (`--omit=dev`).
- `RUN --mount=type=cache,target=/root/.npm npm ci`: Подключает
  постоянный кеш npm между сборками. Повторные билды не скачивают
  повторно пакеты из сети. Сам кеш не сохраняется в слое образа.
- `AS builder`: Второй этап, где устанавливаются ВСЕ зависимости
  (включая TypeScript, webpack) и выполняется компиляция
  `npm run build` в папку `dist/`.
- `AS runner`: Чистый финальный образ Node Alpine:
  - Из этапа `deps` копируется `node_modules` (только prod библиотеки,
    без компиляторов и линтеров).
  - Из этапа `builder` копируется скомпилированный код `dist/`.
- `USER 10001:10001`: Приложение запускается от непривилегированного
  пользователя.
- `ENTRYPOINT ["node", "dist/index.js"]`: Exec-форма запускает ноду
  как PID 1.
