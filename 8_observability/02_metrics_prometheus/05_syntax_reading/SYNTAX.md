# Синтаксис PromQL и правил Prometheus — справочник

Справочник для чтения и разбора метрик PromQL, правил алертинга
(`alerting rules`) и правил предвычисления (`recording rules`): типы
векторов, алгоритмы функций скорости (`rate`, `irate`), агрегации,
вычисление квантилей гистограмм и состояния жизненного цикла алертов.

## Содержание
1. [Векторы PromQL: Instant Vector против Range Vector](#1-векторы-promql-instant-vector-против-range-vector)
2. [Функции скорости: `rate`, `irate` и `increase`](#2-функции-скорости-rate-irate-и-increase)
3. [Агрегации: `sum by` против `sum without`](#3-агрегации-sum-by-против-sum-without)
4. [Квантили гистограмм: `histogram_quantile`](#4-квантили-гистограмм-histogram_quantile)
5. [Правила алертинга: `for`, метки, аннотации и жизненный цикл](#5-правила-алертинга-for-метки-аннотации-и-жизненный-цикл)
6. [Recording Rules: оптимизация тяжелых запросов](#6-recording-rules-оптимизация-тяжелых-запросов)
7. [How to say it out loud](#7-how-to-say-it-out-loud)

---

## 1. Векторы PromQL: Instant Vector против Range Vector

PromQL оперирует двумя основными типами временных рядов:

### Что пишется в запросе:
```promql
# Instant Vector (мгновенный вектор):
http_requests_total{status="500"}

# Range Vector (диапазонный вектор со скобками времени [5m]):
http_requests_total{status="500"}[5m]
```

### Что конкретно находится в оперативной памяти TSDB:
```text
1. Instant Vector (http_requests_total):
   - Возвращает РОВНО ОДНУ последнюю точку (timestamp + float64) для
     каждого ряда в текущий момент времени.
   - Этот тип можно визуализировать на графиках (Graph/Time Series)
     и использовать в алертах напрямую.

2. Range Vector (http_requests_total[5m]):
   - Возвращает БУФЕР всех точек за последние 5 минут (например, при
     интервале сбора scrape_interval=15s это 20 точек на ряд).
   - ⚠️ Range Vector НЕЛЬЗЯ отобразить на обычном графике и нельзя
     сравнивать через операторы (>, ==)! Он существует ТОЛЬКО как
     аргумент для функций rate(), irate(), increase(), count_over_time().
```

---

## 2. Функции скорости: `rate`, `irate` и `increase`

Применяются исключительно к монотонно растущим счетчикам (`Counter`).

### Что пишется в запросе:
```promql
# Усредненная скорость в секунду за 5 минут:
rate(http_requests_total[5m])

# Мгновенная скорость по двум последним точкам:
irate(http_requests_total[2m])

# Абсолютное количество событий за 1 час:
increase(http_requests_total[1h])
```

### Что конкретно делает алгоритм PromQL:
```text
1. rate(v[5m]):
   - Берет первую и последнюю точку в окне 5 минут и делит разницу
     на 300 секунд (длительность окна).
   - Сброс счетчика (Counter Reset): если процесс упал и счетчик
     сбросился с 1000 до 0, rate() автоматически определяет сброс и
     корректно прибавляет новое значение.
   - Экстраполяция: rate() достраивает края интервала, поэтому результат
     может быть не целым числом.

2. irate(v[2m]):
   - Игнорирует все точки окна, кроме ДВУХ САМЫХ ПОСЛЕДНИХ!
   - Делит (y2 - y1) на (t2 - t1).
   - Отлично подходит для отображения резких кратковременных спайков
     на графиках Grafana.
   - ⚠️ ОПАСНО ДЛЯ АЛЕРТОВ: случайный одиночный спайк вызовет ложное
     срабатывание алертов. В алертах используйте ТОЛЬКО rate().

3. increase(v[1h]):
   - Математически эквивалентно: rate(v[1h]) * 3600.
   - Показывает ориентировочное число событий за час с учетом сбросов.
```

---

## 3. Агрегации: `sum by` против `sum without`

Управляют сохранением и удалением меток (labels) при суммировании.

### Что пишется в запросе:
```promql
# Сохранить ТОЛЬКО метки zone и status:
sum by (zone, status) (rate(http_requests_total[5m]))

# Удалить метки instance и pod, остальные оставить:
sum without (instance, pod) (rate(http_requests_total[5m]))
```

### Что происходит с кардинальностью (Cardinality):
```text
1. sum by (zone, status):
   - Все метки ряда, кроме zone и status (instance, pod, job, method),
     ОТБРАСЫВАЮТСЯ.
   - Ряды с одинаковыми zone и status складываются.
   - Результирующий набор строго предсказуем по числу рядов.

2. sum without (instance, pod):
   - Удобно, когда нужно убрать идентификаторы конкретных подов, но
     сохранить все остальные бизнес-метки сервиса.

- ⚠️ Ловушка объединения векторов: при делении ошибок на общий трафик:
  sum by (handler) (rate(errors[5m])) / sum by (handler) (rate(total[5m]))
  Множество меток слева и справа ДОЛЖНО СТРОГО СОВПАДАТЬ! Иначе PromQL
  вернет пустой результат (no data).
```

---

## 4. Квантили гистограмм: `histogram_quantile`

Вычисляет p50, p95, p99 задержки на основе метрик гистограмм
(`_bucket`).

### Что пишется в запросе:
```promql
histogram_quantile(0.99,
  sum by (le, handler) (
    rate(http_request_duration_seconds_bucket[5m])
  )
)
```

### Что делает математический аппарат Prometheus:
```text
1. Метка 'le' (Less than or Equal):
   - Обозначает границы корзин гистограммы (например, le="0.1", le="0.5",
     le="+Inf").
2. Обязательность 'le' в агрегации:
   - Внутри sum by (...) метка 'le' ОБЯЗАНА присутствовать! Если вы
     забудете 'le', функция histogram_quantile вернет NaN (Not a Number).
3. Линейная интерполяция:
   - Prometheus находит корзину, в которую попадает 99-й процентиль,
     и выполняет линейную интерполяцию внутри границ этой корзины.
   - Если корзины настроены слишком широко (например, 0.1s и сразу 10s),
     вычисленный p99 будет иметь большую погрешность.
```

---

## 5. Правила алертинга: `for`, метки, аннотации и жизненный цикл

### Что пишется в правиле:
```yaml
- alert: ApiHighErrorRate
  expr: >-
    sum(rate(http_requests_total{status=~"5.."}[5m]))
    /
    sum(rate(http_requests_total[5m])) * 100 > 5
  for: 3m
  labels:
    severity: critical
  annotations:
    summary: Error rate is high
    description: Error rate is {{ $value | printf "%.2f" }}%
```

### Жизненный цикл алерта в Prometheus:
```text
1. Состояние INACTIVE:
   - Значение выражения <= 5%. Алерт спит.
2. Значение превысило 5%:
   - Алерт переходит в состояние PENDING.
   - Таймер 'for: 3m' начинает обратный отсчет. Уведомление в Slack /
     PagerDuty ЕЩЕ НЕ ОТПРАВЛЯЕТСЯ!
   - Это защищает от кратковременных всплесков (flapping).
3. Прошло 3 минуты, а значение все еще > 5%:
   - Алерт переходит в состояние FIRING.
   - Prometheus отправляет POST-запрос с алертом в Alertmanager.
4. Значение вернулось ниже 5%:
   - Prometheus отправляет сигнал RESOLVED в Alertmanager.
```

- Разница меток и аннотаций:
  - `labels`: используются Alertmanager для маршрутизации
    (`match: severity: critical`), группировки и дедупликации.
  - `annotations`: текстовые пояснения, ссылки на runbook и графики
    (не влияют на маршрутизацию).

---

## 6. Recording Rules: оптимизация тяжелых запросов

Периодически вычисляет тяжелое выражение PromQL и сохраняет результат
как новый временной ряд.

### Что пишется в правиле:
```yaml
groups:
  - name: api-recording-rules
    interval: 30s
    rules:
      - record: job:http_requests:rate5m
        expr: sum by (job, handler) (rate(http_requests_total[5m]))
```

### Что делает Prometheus каждые 30 секунд:
```text
1. Вычисляет сложное агрегирование rate() по миллионам точек.
2. Записывает в базу TSDB готовое скалярное число под новым именем
   'job:http_requests:rate5m'.
3. Профит:
   - Дашборд в Grafana запрашивает уже готовый ряд
     'job:http_requests:rate5m'.
   - График открывается за 10 миллисекунд вместо 5 секунд сканирования
     всех сырых рядов, снимая нагрузку с диска и CPU сервера мониторинга.
```

---

## 7. How to say it out loud

Фразы для объяснения PromQL на собеседовании:

- *"We compute the request error rate by taking the ratio of 5xx
  responses to total requests using `rate()` over a 5-minute range vector
  to ensure counter resets are handled gracefully."*
- *"We use `rate()` rather than `irate()` in alerting rules to smooth out
  transient single-scrape anomalies and prevent false positives."*
- *"When calculating latency percentiles with `histogram_quantile()`,
  the `le` label must be preserved in the `sum by` aggregation, as
  Prometheus performs linear interpolation between bucket boundaries."*
- *"The `for: 3m` clause keeps the alert in a PENDING state to avoid alert
  flapping during brief metric spikes before transitioning to FIRING."*
- *"Recording rules precompute resource-intensive aggregations, greatly
  reducing disk I/O and query latency on high-cardinality Grafana
  dashboards."*

> Проверка: синтаксис всех правил алертинга и предвычислений
> валидирован официальной утилитой `promtool` (`prom/prometheus`) и
> линтером `yamllint`.
