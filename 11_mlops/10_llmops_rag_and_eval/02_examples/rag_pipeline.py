"""Поиск без сети. --embeddings DIR включает локальные MiniLM и Qdrant.
Для локальной генерации добавьте --ollama. Внешний вызов только по флагу.
"""
import argparse
from dataclasses import dataclass
from datetime import date
from decimal import Decimal
import os
from pathlib import Path
import re


@dataclass(frozen=True)
class Document:
    id: int
    text: str
    metadata: dict


class RAGPipeline:
    def __init__(self, embeddings=None):
        self.documents = {}
        self.embedder = None
        if embeddings:
            from sentence_transformers import SentenceTransformer
            self.embedder = SentenceTransformer(
                str(Path(embeddings).resolve(strict=True)), device="cpu",
                local_files_only=True, trust_remote_code=False,
            )

    def ingest(self, documents, *, owner):
        if not owner:
            raise ValueError("Нужен владелец")
        self.documents[owner] = list(documents)

    def revoke(self, owner):
        self.documents.pop(owner, None)

    def retrieve(self, query, *, owner, top_k=3):
        # Владелец приходит из приложения. Текст вопроса не меняет выборку.
        docs = self.documents.get(owner, [])
        if not docs or not query.strip():
            return []
        if top_k < 1:
            raise ValueError("Нужно положительное число результатов")
        if self.embedder is None:
            # Базовая оценка показывает, какие слова повлияли на выбор.
            def terms(text):
                return set(re.findall(r"\w+", text.casefold())) - {
                    "a", "an", "the", "do", "i", "my", "is", "how", "what", "and", "does"
                }
            words = terms(query)
            rows = [{"id": d.id, "text": d.text,
                     "score": len(words & terms(d.text))} for d in docs]
            return sorted((r for r in rows if r["score"]),
                          key=lambda r: -r["score"])[:top_k]

        from qdrant_client import QdrantClient
        from qdrant_client.models import Distance, PointStruct, VectorParams
        # На пяти документах проще собрать новый индекс после проверки прав.
        # Никаких подключений к существующему серверу или общим коллекциям.
        vectors = self.embedder.encode([d.text for d in docs]).tolist()
        client = QdrantClient(":memory:")
        try:
            client.create_collection("demo", vectors_config=VectorParams(
                size=len(vectors[0]), distance=Distance.COSINE))
            client.upsert("demo", points=[
                PointStruct(id=d.id, vector=v, payload={"text": d.text})
                for d, v in zip(docs, vectors, strict=True)
            ])
            hits = client.query_points("demo", query=self.embedder.encode(query).tolist(),
                                       limit=top_k, with_payload=True).points
            return [{"id": h.id, "text": h.payload["text"], "score": h.score}
                    for h in hits]
        finally:
            client.close()

    def answer(self, question, *, owner, generate=None, top_k=3):
        docs = self.retrieve(question, owner=owner, top_k=top_k)
        if not docs:
            return {"answer": "Нет доступных источников", "sources": [], "mode": "empty"}
        if not generate:
            return {"answer": docs[0]["text"], "sources": docs, "mode": "excerpt"}
        context = "\n".join(f"[{d['id']}] {d['text']}" for d in docs)
        answer = generate(f"Sources:\n{context}\nQuestion: {question}")
        return {"answer": answer, "sources": docs, "mode": "generated"}


def generate(prompt, args):
    from openai import OpenAI
    instruction = "Answer only from sources. Cite IDs. If unsure, abstain."
    if args.allow_paid:
        # Резерв на служебные токены приблизительный. Один запрос без повторов.
        if len((instruction + prompt).encode()) + 256 > args.input_limit:
            raise ValueError("Контекст превышает резерв входа")
        client = OpenAI(api_key=os.environ["OPENAI_API_KEY"],
                        base_url="https://api.openai.com/v1", max_retries=0, timeout=20)
    else:
        client = OpenAI(api_key="ollama", base_url="http://127.0.0.1:11434/v1",
                        max_retries=0, timeout=60)
    result = client.chat.completions.create(
        model=args.model or "qwen2.5:0.5b", max_tokens=args.output_limit,
        messages=[{"role": "system", "content": instruction},
                  {"role": "user", "content": prompt}],
    )
    if args.allow_paid and result.usage:
        u = result.usage
        print("Токены", u.prompt_tokens, u.completion_tokens,
              "USD по ставкам", (u.prompt_tokens * args.rates[0] +
                                 u.completion_tokens * args.rates[1]) / 1_000_000)
    return result.choices[0].message.content


def main(question=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--embeddings", type=Path)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--ollama", action="store_true")
    mode.add_argument("--allow-paid", action="store_true")
    parser.add_argument("--model")
    parser.add_argument("--rates", type=Decimal, nargs=2, metavar=("IN", "OUT"))
    parser.add_argument("--checked")
    parser.add_argument("--input-limit", type=int, default=2048)
    parser.add_argument("--output-limit", type=int, default=128)
    parser.add_argument("--budget", type=Decimal)
    args = parser.parse_args()
    if not 1 <= args.output_limit <= 256 or not 1 <= args.input_limit <= 4096:
        parser.error("Допустимо 1..4096 входных и 1..256 выходных токенов")
    if args.allow_paid:
        if not (args.model and args.checked == date.today().isoformat()
                and args.rates and args.budget is not None and args.budget.is_finite()
                and 0 < args.budget <= Decimal("0.05")
                and all(r.is_finite() and 0 < r <= 1000 for r in args.rates)):
            parser.error("Нужны модель, дата сверки сегодня, ставки за миллион и бюджет до 0.05 USD")
        estimate = (args.input_limit * args.rates[0] +
                    args.output_limit * args.rates[1]) / 1_000_000
        if estimate > args.budget:
            parser.error("Оценка выше бюджета")
        print("Оценка одного запроса в USD", estimate)
    rag = RAGPipeline(args.embeddings)
    docs = [
        Document(1, "Kubernetes is an open-source container orchestration platform. "
                    "kubectl is the command-line tool for managing k8s clusters.",
                 {"topic": "kubernetes", "source": "docs"}),
        Document(2, "Docker containers package applications with their dependencies. "
                    "docker-compose is used for multi-container applications.",
                 {"topic": "docker", "source": "docs"}),
        Document(3, "Prometheus is a monitoring system that scrapes metrics from /metrics endpoints. "
                    "Grafana visualizes Prometheus data in dashboards.",
                 {"topic": "monitoring", "source": "docs"}),
        Document(4, "Terraform manages infrastructure as code using HCL. "
                    "State files track what Terraform has created.",
                 {"topic": "iac", "source": "docs"}),
        Document(5, "ArgoCD implements GitOps for Kubernetes by syncing cluster state from Git. "
                    "It automatically detects and corrects drift.",
                 {"topic": "gitops", "source": "docs"}),
    ]

    rag.ingest(docs, owner="demo")
    questions = [question] if question else [
        "How do I monitor my Kubernetes cluster?",
        "What is GitOps and how does ArgoCD work?",
        "How does Terraform track infrastructure state?",
    ]
    generator = None
    if args.ollama or args.allow_paid:
        generator = lambda text: generate(text, args)
    for q in questions[:1] if args.allow_paid else questions:
        print(q, rag.answer(q, owner="demo", generate=generator))


if __name__ == "__main__":
    main()
