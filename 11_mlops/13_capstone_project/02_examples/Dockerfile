# Контекст сборки - корень DevOps-репозитория.
FROM python:3.12-slim AS train
WORKDIR /app
RUN pip install --no-cache-dir numpy==2.0.2 onnx==1.23.2 onnxruntime==1.32.0
COPY 11_mlops/13_capstone_project/02_examples/router_onnx.py 13_capstone_project/02_examples/
COPY 11_mlops/03_data_validation_and_dvc/02_examples/*.json 03_data_validation_and_dvc/02_examples/
COPY 11_mlops/03_data_validation_and_dvc/02_examples/validate_docs_schema.py 03_data_validation_and_dvc/02_examples/
COPY 11_mlops/07_cicd_for_ml/02_examples/test_router_invariants.py 07_cicd_for_ml/02_examples/
COPY 11_mlops/13_capstone_project/02_examples/train_and_export_router.py 13_capstone_project/02_examples/
RUN python 03_data_validation_and_dvc/02_examples/validate_docs_schema.py && \
    python 13_capstone_project/02_examples/train_and_export_router.py

FROM python:3.12-slim
WORKDIR /app
RUN apt-get update && apt-get install -y --no-install-recommends \
    poppler-utils tesseract-ocr tesseract-ocr-eng tesseract-ocr-rus && \
    rm -rf /var/lib/apt/lists/*
RUN pip install --no-cache-dir numpy==2.0.2 onnxruntime==1.32.0 boto3==1.45.2
COPY --from=train /app /app
COPY 11_mlops/13_capstone_project/02_examples/archive_input.py 13_capstone_project/02_examples/
COPY 11_mlops/11_ml_and_llm_security/02_examples/pii_and_security_scanner.py 11_ml_and_llm_security/02_examples/
COPY 11_mlops/13_capstone_project/02_examples/personal_vault_app.py 13_capstone_project/02_examples/
RUN mkdir /registry && chown 65532:65532 /registry
USER 65532:65532
ENTRYPOINT ["python", "-B", "13_capstone_project/02_examples/personal_vault_app.py"]
CMD ["--serve", "--host", "0.0.0.0", "--model-dir", "13_capstone_project/02_examples/artifacts"]
