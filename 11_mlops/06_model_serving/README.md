# 06. Деплой и инференс моделей (Model Serving: ONNX, LLM & LiteLLM)

## Разбор без запуска

Что удвоится при увеличении контекста с 512 до 1024 токенов? При
неизменной архитектуре и точности вдвое вырастет объём сохранённых ключей
и значений. Размер самих весов останется прежним.

## Зачем

Обученная модель бесполезна, пока она лежит в ноутбуке. Инженеру нужно
выбрать способ подачи модели (REST/gRPC онлайн, асинхронная очередь или
батч), не раздуть Docker-образ весами на 10 ГБ, ускорить классическую
модель в 3-5 раз на CPU через **ONNX Runtime**, поднять локальный
LLM-сервер (**Ollama / llama.cpp**) с ограничением по P-ядрам, закрыть
оба сервиса единым шлюзом **LiteLLM Proxy** и безопасно выкатить новую
версию через **Shadow / Canary / A/B**.

## Пререквизиты

- [02. Экосистема Hugging Face и реестры моделей](../02_huggingface_and_hubs/)
  (форматы `ONNX`, `GGUF`, `safetensors`).
- [04. Трекинг экспериментов и реестр моделей](../04_experiment_tracking/)
  (откуда `initContainer` скачивает `@champion`).
- [Kubernetes](../../4_kubernetes/) (Deployment, Probes, initContainers).

## Файлы

- `01_theory/`
  - [model_serving.md](./01_theory/model_serving.md) - паттерны подачи,
    ONNX Runtime, доставка весов в K8s, `llama.cpp`/`Ollama`/`vLLM`,
    LiteLLM Gateway, BentoML/Triton/KServe, A/B vs Shadow и 10 Q&A.
- `02_examples/`
  - [docker-compose.yml](./02_examples/docker-compose.yml) - локальный
    стенд инференса (`Ollama` с привязкой к P-ядрам + клиент).
- `03_exercises/`
  - [README.md](./03_exercises/README.md) - задания на запуск и замер
    латентности/токенов в секунду.
- `04_exercises_answers/`
  - [answers.md](./04_exercises_answers/answers.md) - разбор решений.

## Как проходить

1. Изучите [теорию](./01_theory/model_serving.md) (особенно разницу
   между вшиванием весов в образ и `initContainer`, а также математику
   KV-cache и работу PagedAttention).
2. Разберите [упражнения](./03_exercises/README.md). Локальные порты
   MLflow и S3 здесь 5006 и 8336. Профиль gpu предназначен для NVIDIA.
   Для vLLM заранее подготовьте веса в HF_HOME. Без профиля запускаются
   только хранилище и трекинг.

## Когда двигаться дальше

Вы готовы к разделу [07. CI/CD для ML и Quality Gates](../07_cicd_for_ml/),
если:
- можете объяснить, почему `startupProbe` критичен для пода, который
  грузит модель 45 секунд;
- умеете посчитать объем памяти под KV-cache для заданного `ctx-size`;
- понимаете разницу между `Shadow Deployment` и `A/B Testing`.
