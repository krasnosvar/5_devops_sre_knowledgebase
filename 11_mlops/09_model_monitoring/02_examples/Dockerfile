FROM python:3.12-slim
WORKDIR /lab
RUN pip install --no-cache-dir evidently==0.6.7 "pandas<3" "numpy<2" prometheus-client
COPY drift_monitor.py .
USER 65532
CMD ["python", "-u", "drift_monitor.py", "--continuous", "--bind", "0.0.0.0"]
