# Упражнения - LLMOps

Для задания 01 достаточно Python. В заданиях с генерацией используется
локальная Ollama. Подготовьте модель отдельно, если нужна генерация.

## 01. Поиск по документам

В каталоге 02_examples откройте rag_pipeline.py. Базовый режим выдаёт
цитату по общим словам. Для векторного поиска передайте `--embeddings`
с путём к локальной модели Sentence Transformers. Qdrant хранит данные
в памяти процесса. Сравните первые два документа для одного запроса.

```python
from rag_pipeline import Document, RAGPipeline

# Один номер записи у двух владельцев. Права определяет приложение.
rag = RAGPipeline()
rag.ingest([Document(1, "atlas 43", {})], owner="A")
rag.ingest([Document(1, "atlas 12", {})], owner="B")
assert rag.answer("atlas", owner="A")["answer"] == "atlas 43"
assert rag.answer("atlas", owner="B")["answer"] == "atlas 12"
rag.revoke("A")
assert not rag.answer("atlas", owner="A")["sources"]
```

Добавьте генерацию через параметр generate в answer. Убедитесь, что
после отзыва прав генератор не вызывается.

## 02 - Prompt Engineering: system prompt и few-shot

```python
# prompt_engineering.py
# pip install openai  (или использовать Ollama локально)

import os
from openai import OpenAI

# Адрес фиксирован. Платный ключ из окружения не используется.
client = OpenAI(base_url="http://127.0.0.1:11434/v1", api_key="ollama")
MODEL = "qwen2.5:0.5b"

# Плохой prompt
bad_response = client.chat.completions.create(
    model=MODEL,
    messages=[{"role": "user", "content": "explain kubernetes"}]
)

# Хороший prompt с system + few-shot
good_response = client.chat.completions.create(
    model=MODEL,
    messages=[
        {
            "role": "system",
            "content": """You are a DevOps assistant. Answer concisely in 2-3 sentences.
Always include a practical example command."""
        },
        {
            "role": "user",
            "content": "What is a Pod in Kubernetes?"
        },
        {
            "role": "assistant",
            "content": "A Pod is the smallest deployable unit in Kubernetes, containing one or more containers sharing network and storage. Use `kubectl run nginx --image=nginx` to create one."
        },
        {
            "role": "user",
            "content": "What is a Deployment?"
        }
    ]
)

print("BAD:", bad_response.choices[0].message.content[:200])
print("\nGOOD:", good_response.choices[0].message.content)
```

## 03 - Трейсинг LLM с Langfuse

```bash
# Поднять Langfuse (self-hosted observability для LLM).
# Одного контейнера мало: Langfuse v3 состоит из web + worker и
# требует PostgreSQL, ClickHouse, Redis и S3-совместимое хранилище
# (SQLite не поддерживается). Официальный docker-compose поднимает
# всё вместе:
git clone --depth 1 https://github.com/langfuse/langfuse.git
cd langfuse
docker compose up -d

# UI: http://localhost:3000 - зарегистрироваться, создать проект,
# в Settings → API Keys получить public/secret key
```

```python
# langfuse_demo.py
# pip install langfuse openai
# Ключи и адрес Langfuse SDK берёт из переменных окружения:
#   LANGFUSE_PUBLIC_KEY=pk-lf-...  LANGFUSE_SECRET_KEY=sk-lf-...
#   LANGFUSE_HOST=http://localhost:3000
import os
os.environ["OPENAI_BASE_URL"] = "http://127.0.0.1:11434/v1"
os.environ["OPENAI_API_KEY"] = "ollama"
os.environ["LANGFUSE_HOST"] = "http://127.0.0.1:3000"
os.environ["LANGFUSE_BASE_URL"] = os.environ["LANGFUSE_HOST"]

from langfuse import get_client
from langfuse.openai import openai   # обёртка над openai-клиентом

# Все вызовы openai теперь автоматически трейсируются
response = openai.chat.completions.create(
    model="qwen2.5:0.5b",
    messages=[{"role": "user", "content": "What is GitOps?"}],
    name="gitops-question"   # имя в Langfuse UI
)

print(response.choices[0].message.content)
get_client().flush()   # отправить трейсы до выхода из скрипта
# Посмотреть trace в http://localhost:3000
```
