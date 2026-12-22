# Ответы - LLMOps

[Решение](rag_answer.py) передаёт вопрос в [общий пример](../02_examples/rag_pipeline.py).
Без аргументов возвращается цитата. Сравните поле mode с результатом
`--ollama` при запущенной локальной модели qwen2.5:0.5b. Векторный режим
требует qdrant-client, sentence-transformers и каталога локальных весов.
Для генерации нужен пакет openai. Платный путь в упражнении не требуется.

Если запрос владельца A после отзыва доступа вернул empty, генератор
не получил ни один документ. У владельца B остаётся своя запись.

## Упражнение 02. Сравнение инструкций

Для скрипта из условия нужен локальный сервер Ollama с моделью qwen2.5:0.5b.

```bash
python prompt_engineering.py
```

Ожидаемый вывод (текст каждый раз немного другой):

```text
BAD: Kubernetes is a open-source container orchestration platform that
allows for automatic container deployment and scaling of applications.
Kubernetes consists of the following components:

1. Pods: A po

GOOD: A Deployment is a managed set of Kubernetes resources. Use
`kubectl get deployments` to list them.
```

Почему так:
- Без system prompt модель отвечает длинно и без структуры (вывод обрезан
  до 200 символов).
- System prompt задаёт роль и формат («2-3 предложения + команда»), а
  few-shot пара user/assistant показывает пример нужного ответа - модель
  копирует его стиль: коротко и с командой `kubectl`.
- Содержание у маленькой модели может быть неточным - prompt управляет
  формой ответа, а не знаниями модели.

## Упражнение 03 - Трейсинг LLM с Langfuse

```bash
git clone --depth 1 https://github.com/langfuse/langfuse.git
cd langfuse
docker compose up -d
docker compose ps
```

В UI `http://localhost:3000`: зарегистрироваться → создать организацию и
проект → Settings → API Keys → создать ключи. Затем:

```bash
export LANGFUSE_PUBLIC_KEY=pk-lf-...
export LANGFUSE_SECRET_KEY=sk-lf-...
export LANGFUSE_HOST=http://localhost:3000
python langfuse_demo.py
```

Ожидаемый вывод:

```text
GitOps is a way of managing infrastructure and applications where Git
is the single source of truth ...
```

В Langfuse UI → Tracing появится trace `gitops-question` с input/output,
latency и числом токенов.

Убрать стенд:

```bash
docker compose down -v
```

Почему так:
- `from langfuse.openai import openai` - обёртка над openai-клиентом:
  каждый вызов `chat.completions.create` автоматически пишется в trace;
  аргумент `name` задаёт имя trace в UI.
- SDK отправляет трейсы в фоне пачками; `get_client().flush()` в конце
  короткого скрипта нужен, чтобы они ушли до выхода процесса.
- Langfuse v3 - это web + worker + PostgreSQL + ClickHouse + Redis + S3,
  поэтому одного `docker run` недостаточно; официальный compose поднимает
  всё сразу. Стенд тяжёлый (несколько ГБ RAM) - после упражнения его
  лучше удалить.
