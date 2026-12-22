"""
Prefect pipeline для обучения модели
pip install prefect scikit-learn pandas mlflow boto3

Нужен MLflow-стенд из 04_experiment_tracking/02_examples и доступ
клиента к его S3 (артефакты клиент пишет напрямую):
    export MLFLOW_S3_ENDPOINT_URL=http://localhost:8333
    export AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test

Запуск: python prefect_flow.py
или через Prefect Cloud: prefect deploy
"""

from prefect import flow, task, get_run_logger
from prefect.tasks import task_input_hash
from datetime import timedelta
from contextlib import contextmanager
import os
import hashlib
from io import BytesIO
import json
from pathlib import Path
import sklearn
import numpy as np
import mlflow
import pandas as pd
from sklearn.model_selection import train_test_split
from sklearn.ensemble import RandomForestClassifier
from sklearn.metrics import accuracy_score, roc_auc_score


@task(
    cache_key_fn=task_input_hash,
    cache_expiration=timedelta(hours=1),
    retries=2,
    retry_delay_seconds=30,
)
def load_data(data_path: str, digest: str) -> pd.DataFrame:
    """Хеш входит в ключ кеша. Повторное чтение защищает от замены файла."""
    if data_path == "local":
        from sklearn.datasets import load_breast_cancer
        df = load_breast_cancer(as_frame=True).frame
    else:
        raw = Path(data_path).read_bytes()
        if hashlib.sha256(raw).hexdigest() != digest:
            raise ValueError("Данные изменились после вычисления ключа кеша")
        df = pd.read_csv(BytesIO(raw))
    if ("target" not in df or len(df.columns) < 2
            or set(df["target"]) != {0, 1}
            or not np.isfinite(df.to_numpy(dtype=float)).all()):
        raise ValueError("Нужны числовые признаки и две метки target 0 и 1")
    get_run_logger().info("Строк %d, SHA256 %s", len(df), digest)
    return df


@task
def preprocess(df: pd.DataFrame, test_size: float = 0.2) -> dict:
    """Сначала откладываем test, затем выделяем validation из остатка."""
    train_dev, test = train_test_split(
        df, test_size=test_size, random_state=42, stratify=df["target"])
    train, dev = train_test_split(
        train_dev, test_size=0.25, random_state=43, stratify=train_dev["target"])
    data = {}
    for name, part in (("train", train), ("dev", dev), ("test", test)):
        if part["target"].nunique() != 2:
            raise ValueError("Для AUC в каждой части необходимы оба класса")
        data["X_" + name] = part.drop(columns=["target"])
        data["y_" + name] = part["target"]
    return data


@task(retries=1)
def train_model(data: dict, digest: str, n_estimators: int = 100, max_depth: int = 10) -> dict:
    """Обучить модель и залогировать в MLflow."""
    logger = get_run_logger()

    uri = os.getenv("LAB_MLFLOW_URI", "http://localhost:5000")
    mlflow.set_tracking_uri(uri)
    mlflow.set_registry_uri(uri)
    mlflow.set_experiment("cancer-classifier")

    with mlflow.start_run():
        params = {"n_estimators": n_estimators, "max_depth": max_depth}
        mlflow.log_params({**params, "dataset_sha256": digest})
        # Равные данные, код, версия и разбиение означают тот же опыт.
        fingerprint = hashlib.sha256(Path(__file__).read_bytes())
        fingerprint.update(json.dumps([params, digest, sklearn.__version__,
                                       data["X_train"].index.tolist()]).encode())

        clf = RandomForestClassifier(**params, random_state=42, n_jobs=2)
        clf.fit(data["X_train"], data["y_train"])

        y_pred = clf.predict(data["X_dev"])
        y_proba = clf.predict_proba(data["X_dev"])[:, 1]

        metrics = {
            "dev_accuracy": accuracy_score(data["y_dev"], y_pred),
            "dev_auc_roc": roc_auc_score(data["y_dev"], y_proba),
        }
        mlflow.log_metrics(metrics)

        # Новые MLflow (проверено на 3.17) сохраняют sklearn-модель через
        # skops и требуют явно доверить типы деревьев RandomForest; в
        # старых версиях параметра skops_trusted_types нет - уберите его.
        model_uri = mlflow.sklearn.log_model(
            clf, name="model",
            skops_trusted_types=["sklearn.tree._tree.Tree"],
        ).model_uri
        logger.info(f"Model saved: {model_uri}, AUC={metrics['dev_auc_roc']:.4f}")

        return {"metrics": metrics, "model_uri": model_uri, "model": clf,
                "fingerprint": fingerprint.hexdigest(), "run_id": mlflow.active_run().info.run_id}


@contextmanager
def registry_writer():
    """Все писатели одного реестра должны использовать один режим блокировки."""
    if os.getenv("PREFECT_API_URL"):
        # Общий сервер Prefect хранит слот, доступный только одному процессу.
        from prefect.concurrency.sync import concurrency
        with concurrency("mlflow-cancer-register", occupy=1, strict=True,
                         timeout_seconds=120):
            yield
        return

    # У локальных потоков Prefect могут быть разные временные серверы.
    # На одном Linux-хосте блокировка снимается ОС даже при падении процесса.
    if os.getenv("LAB_MLFLOW_URI") not in (None, "http://localhost:5000", "http://127.0.0.1:5000"):
        raise RuntimeError("Для общего реестра требуется общий сервер Prefect")
    import fcntl
    directory = Path.home() / ".local" / "state" / "mlops-lab"
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    with (directory / "cancer-register.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        yield


@task
def evaluate_and_register(result: dict, data: dict, threshold: float = 0.95) -> bool:
    """Порог задаётся до обучения. Финальная выборка не участвует в подборе."""
    if not 0 <= threshold <= 1:
        raise ValueError("Порог AUC должен быть в пределах 0..1")
    if result["metrics"]["dev_auc_roc"] < threshold:
        return False
    uri = os.getenv("LAB_MLFLOW_URI", "http://localhost:5000")
    mlflow.set_tracking_uri(uri)
    mlflow.set_registry_uri(uri)
    client = mlflow.MlflowClient(tracking_uri=uri, registry_uri=uri)
    name = "CancerClassifier"
    key = result["fingerprint"]
    scores = result["model"].predict_proba(data["X_test"])[:, 1]
    auc = float(roc_auc_score(data["y_test"], scores))
    client.log_metric(result["run_id"], "test_auc", auc)
    if not np.isfinite(auc) or auc < threshold:
        return False

    # Проверяем наличие версии внутри блокировки, иначе оба запуска
    # могут одновременно увидеть пустой результат и создать по версии.
    with registry_writer():
        versions = client.search_model_versions(
            f"name = '{name}' AND tags.fingerprint = '{key}'"
        )
        if versions:
            get_run_logger().info("Версия уже есть в реестре")
            return any(v.status == "READY" and float(v.tags["test_auc"]) >= threshold
                       for v in versions)
        version = mlflow.register_model(
            result["model_uri"], name, tags={"fingerprint": key, "test_auc": str(auc)}
        )
        return version.status == "READY"


@flow(name="cancer-classification-training", log_prints=True)
def training_pipeline(
    data_path: str = "local",
    n_estimators: int = 100,
    max_depth: int = 10,
    test_size: float = 0.2,
    quality_threshold: float = 0.95,
):
    """Полный pipeline обучения: загрузка → препроцессинг → обучение → регистрация."""
    if data_path == "local":
        raw = ("breast_cancer:" + sklearn.__version__).encode()
    else:
        data_path = str(Path(data_path).resolve(strict=True))
        raw = Path(data_path).read_bytes()
    digest = hashlib.sha256(raw).hexdigest()
    df = load_data(data_path, digest)
    data = preprocess(df, test_size=test_size)
    result = train_model(data, digest, n_estimators=n_estimators, max_depth=max_depth)
    registered = evaluate_and_register(result, data, threshold=quality_threshold)
    print("Порог пройден, версия в реестре:", registered)
    return registered


if __name__ == "__main__":
    import argparse
    parser = argparse.ArgumentParser()
    parser.add_argument("--data-path", default="local", help="local или CSV с колонкой target")
    args = parser.parse_args()
    training_pipeline(data_path=args.data_path, n_estimators=200, max_depth=8)
