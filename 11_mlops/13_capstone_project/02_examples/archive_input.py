"""Импорт одного синтетического файла. Все адреса S3 относятся к лаборатории."""
import hashlib
from pathlib import Path
import re
import subprocess
import tempfile


def read_scan(data: bytes) -> str:
    """Распознаём изображения локально. Текстовый путь обходится без OCR."""
    def recognize(image):
        result = subprocess.run(
            ["tesseract", "stdin", "stdout", "-l", "rus+eng"],
            input=image, capture_output=True, check=True, timeout=60,
        )
        return result.stdout.decode("utf-8").strip()

    if data.startswith((b"\x89PNG\r\n\x1a\n", b"\xff\xd8\xff")):
        return recognize(data)
    if not data.startswith(b"%PDF-"):
        raise ValueError("Ожидается PDF, JPEG или PNG")

    # Одна страница в памяти. Один каталог на импорт, без общих путей.
    with tempfile.TemporaryDirectory() as tmp:
        pdf = Path(tmp) / "source.pdf"
        pdf.write_bytes(data)
        prefix = Path(tmp) / "page"
        pages = []
        # Запрашиваем ещё одну страницу, чтобы не принять обрезанный документ.
        subprocess.run(
            ["pdftoppm", "-png", "-scale-to", "2000", "-l", "11",
             str(pdf), str(prefix)], check=True, timeout=90, capture_output=True,
        )
        images = sorted(pdf.parent.glob("page-*.png"),
                        key=lambda f: int(f.stem.split("-")[-1]))
        if not 1 <= len(images) <= 10:
            raise ValueError("Нужен PDF от 1 до 10 страниц")
        for image in images:
            pages.append(recognize(image.read_bytes()))
        return "\n".join(pages).strip()


def store_original(data, key, endpoint):
    """Сохраняем оригинал только в локальном учебном бакете."""
    import boto3
    from botocore.config import Config
    from botocore.exceptions import ClientError

    if endpoint not in ("http://127.0.0.1:8335", "http://archive:8333"):
        raise ValueError("Требуется локальное хранилище архива")
    client = boto3.client(
        "s3", endpoint_url=endpoint, region_name="us-east-1",
        aws_access_key_id="lab", aws_secret_access_key="lab",
        config=Config(s3={"addressing_style": "path"}, proxies={},
                      connect_timeout=3, read_timeout=15, retries={"max_attempts": 0}),
    )
    location = {"Bucket": "vault-lab", "Key": key}
    try:
        client.put_object(**location, Body=data, IfNoneMatch="*")
    except ClientError as error:
        if error.response["ResponseMetadata"]["HTTPStatusCode"] != 412:
            raise
    # При повторе принимаем лишь совпадающие байты. Чужие объекты не удаляем.
    with client.get_object(**location)["Body"] as body:
        if body.read(len(data) + 1) != data:
            raise ValueError("Оригинал в S3 не совпадает с файлом")


def import_file(vault, path, date, endpoint=None):
    with path.open("rb") as source:
        data = source.read(10 * 1024 * 1024 + 1)
    if not data or len(data) > 10 * 1024 * 1024:
        raise ValueError("Нужен непустой файл до 10 МиБ")
    suffix = path.suffix.lower()
    if suffix not in {".txt", ".pdf", ".png", ".jpg", ".jpeg"}:
        raise ValueError("Допустимы TXT, PDF, PNG, JPEG")
    text = data.decode("utf-8-sig").strip() if suffix == ".txt" else read_scan(data)
    if not text or not re.search(r"\w", text) or "\x00" in text:
        raise ValueError("Не удалось извлечь текст")
    digest = hashlib.sha256(data).hexdigest()
    key = f"originals/{digest}{suffix}"
    uri = f"s3://vault-lab/{key}" if endpoint else path.resolve().as_uri()
    # Вставка пока не зафиксирована. При отказе сканера S3 не вызывается,
    # при сбое записи в S3 SQLite откатывает изменения реестра.
    with vault.conn:
        record = vault.ingest_document(
            doc_id=digest, doc_date=date.isoformat(), source="Учебный импорт",
            text=text, file_uri=uri, commit=False,
        )
        if endpoint:
            store_original(data, key, endpoint)
    return record
