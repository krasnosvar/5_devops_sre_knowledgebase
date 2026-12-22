"""Решение использует тот же изолированный поиск и лимиты, что и пример."""
from pathlib import Path
import sys


if __name__ == "__main__":
    sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "02_examples"))
    from rag_pipeline import main
    main("How do I monitor application metrics with Prometheus?")
