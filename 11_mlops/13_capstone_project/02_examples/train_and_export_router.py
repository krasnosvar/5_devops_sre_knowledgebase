"""Обучение на словарях и отдельная оценка на синтетических документах."""
import hashlib
import json
from pathlib import Path
import sys

from router_onnx import export_checked

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[1] / "07_cicd_for_ml/02_examples"))
import test_router_invariants as router


def main():
    train = router.training_rows()
    test = router.load_golden_documents()
    router.check_split(train, test)
    model = router.build_model()
    correct = sum(model.predict(r["text"])[0] == r["category"] for r in test)
    metrics = {"correct": correct, "total": len(test), "accuracy": correct / len(test)}
    # Сохраняем только статистику модели, без исходных документов и pickle.
    state = {"alpha": model.alpha, "classes": model.class_counts,
             "words": model.word_counts}
    binary = export_checked(model, [r["text"] for r in test])
    out = HERE / "artifacts"
    out.mkdir(exist_ok=True)
    (out / "router.onnx").write_bytes(binary)
    (out / "router.onnx.sha256").write_text(hashlib.sha256(binary).hexdigest())
    for name, value in (("router_model", state), ("metrics", metrics)):
        path = out / (name + ".json")
        path.write_text(json.dumps(value, sort_keys=True) + "\n")
        if name == "router_model":
            (out / "router.sha256").write_text(hashlib.sha256(path.read_bytes()).hexdigest())


if __name__ == "__main__":
    main()
