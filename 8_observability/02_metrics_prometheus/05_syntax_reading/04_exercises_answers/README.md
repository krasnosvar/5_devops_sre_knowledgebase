# Ответы к упражнениям по синтаксису Prometheus

Разбор 3 упражнений на чтение боевых конфигураций правил Prometheus.
Каждый ответ содержит краткую суть для интервью, построчный разбор
логики PromQL и поведение системы алертинга.

---

## Упражнение 1 — SLO алерты сервиса (`01_service_slo_alerts.rules.yml`)

### Как объяснить на собеседовании (English):
> "This file defines SLO-based alerts for an API service. It alerts
> with critical severity if the 5xx HTTP error rate exceeds 5% for two
> consecutive minutes, and triggers a warning if the 99th percentile
> latency across any request handler exceeds 800 milliseconds for 3
> minutes."

### Построчный разбор:
- `ApiHighErrorRate`:
  - `sum(rate(http_requests_total{status=~"5.."}[5m]))`: Вычисляет
    суммарную скорость генерации 5xx ошибок в секунду по всем подам за
    скользящее 5-минутное окно.
  - Деление на `sum(rate(http_requests_total[5m])) * 100`: Преобразует
    отношение ошибок к общему трафику в проценты.
  - `> 5`: Порог ошибки (Error Budget burn rate).
  - `for: 2m`: Предотвращает ложные срабатывания (flapping). Алерт
    переходит в статус `FIRING` только если ошибка стабильно держится
    выше 5% в течение 2 минут.
  - `{{ $value | printf "%.2f" }}`: Форматирует числовое значение до
    двух знаков после запятой в описании алерта.
- `ApiP99LatencyTooHigh`:
  - `rate(http_request_duration_seconds_bucket[5m])`: Скорость прироста
    попаданий запросов в корзины гистограммы.
  - `sum by (le, handler)`: Группировка ОБЯЗАТЕЛЬНО сохраняет метку
    границы корзины `le`, разделяя статистику по эндпоинтам (`handler`).
  - `histogram_quantile(0.99, ...)`: Линейная интерполяция по корзинам
    для нахождения времени ответа 99% самых медленных пользователей.
  - `> 0.8`: Срабатывает, если p99 задержка превышает 800 миллисекунд.

---

## Упражнение 2 — Насыщение нод (`02_node_saturation_alerts.rules.yml`)

### Как объяснить на собеседовании (English):
> "This configuration monitors host storage and Kubernetes CPU limits.
> It uses linear regression to alert before root disk fills up within
> 4 hours when free space drops below 20%, and warns when container
> CFS CPU quota throttling exceeds 25%."

### Построчный разбор:
- `NodeDiskWillFillIn4Hours`:
  - `(node_filesystem_avail_bytes / node_filesystem_size_bytes) * 100 < 20`:
    Первое условие: свободного места на корневом разделе осталось менее
    20%.
  - `and`: Логическое умножение (оба условия должны быть истинны).
  - `predict_linear(node_filesystem_avail_bytes[1h], 4 * 3600) < 0`:
    Линейная регрессия по истории изменения свободного места за
    последний час (`[1h]`). Функция экстраполирует тренд на 4 часа
    вперед (`4 * 3600` секунд). Если расчетное значение меньше нуля —
    диск гарантированно переполнится.
  - `for: 15m`: Фильтрует временные всплески записи (например, ротацию
    тяжелых логов).
- `KubeCpuThrottlingHigh`:
  - `increase(container_cpu_cfs_throttled_periods_total[5m])`: Число
    периодов CFS, в которых контейнер был принудительно заморожен
    ядром из-за исчерпания CPU limit.
  - Деление на общее число периодов `container_cpu_cfs_periods_total`:
    Вычисляет процент времени, проведенного процессом в троттлинге.
  - `> 25`: Если троттлинг превышает 25%, приложение испытывает
    сильную деградацию производительности, требуется поднять `limits.cpu`.

---

## Упражнение 3 — Recording Rules (`03_recording_rules_optimization.rules.yml`)

### Как объяснить на собеседовании (English):
> "This rule file optimizes TSDB query performance by pre-aggregating
> request throughput, 5xx error rates, and 95th percentile latencies
> into concise time series evaluated every 30 seconds."

### Построчный разбор:
- `interval: 30s`: Правила вычисляются каждые 30 секунд в фоновом
  потоке Prometheus.
- `record: job:http_requests:rate5m`:
  - Соглашение об именовании Prometheus: `уровень:метрика:операция`.
  - Заменяет тяжелое сканирование сотен подов на чтение одного
    предвычисленного ряда в панелях мониторинга Grafana.
- `record: job:http_latency:p95_5m`:
  - Расчет `histogram_quantile` на лету в дашборде с сотней пользователей
    может положить сервер Prometheus по CPU.
  - Предвычисление квантиля каждые 30 секунд сохраняет готовый ряд p95,
    ускоряя открытие графиков до сотых долей секунды.
