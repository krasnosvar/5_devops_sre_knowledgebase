#!/usr/bin/env bash
# Мониторинг GPU - NVIDIA, AMD, Intel Arc

set -o pipefail
if [[ ${1:-} == --cpu ]]; then
    echo "CPU: проверка ускорителей и кластера пропущена"
    exit 0
fi
echo "=== GPU информация ==="

# ── NVIDIA ────────────────────────────────────────────────────────────────────
if command -v nvidia-smi &>/dev/null; then
    echo "--- NVIDIA ---"
    nvidia-smi --query-gpu=name,memory.total,memory.free,temperature.gpu,utilization.gpu,power.draw \
        --format=csv,noheader,nounits 2>/dev/null \
        | awk -F', ' '{printf "GPU: %-30s | VRAM: %s/%s MB | Temp: %s°C | Util: %s%% | Power: %sW\n",
            $1, $2-$3, $2, $4, $5, $6}' \
        || nvidia-smi

    echo -e "\nRunning processes on GPU:"
    nvidia-smi --query-compute-apps=pid,process_name,used_memory \
        --format=csv,noheader 2>/dev/null || echo "(no processes)"
fi

# ── AMD ───────────────────────────────────────────────────────────────────────
if command -v rocm-smi &>/dev/null; then
    echo "--- AMD ROCm ---"
    rocm-smi --showproductname --showuse --showmeminfo vram --showtemp 2>/dev/null
fi

# Запрашиваем короткую выборку. Неполный JSON после timeout не равен нулю.
if ! command -v intel_gpu_top >/dev/null; then
    echo "Intel: нет intel_gpu_top, пропускаем"
elif ! command -v jq >/dev/null || ! command -v timeout >/dev/null; then
    echo "Intel: нужны jq и timeout"
else
    err=$(mktemp) || exit 1
    trap 'rm -f -- "$err"' EXIT
    sample=$(LC_ALL=C timeout --kill-after=1s 3s intel_gpu_top -J -s 500 2>"$err")
    status=$?
    if grep -Eqi 'permission denied|operation not permitted' "$err"; then
        echo "Intel: нет прав на чтение счётчиков"
    elif [[ $status == 124 || $status == 137 ]]; then
        echo "Intel: достигнут лимит времени, читаем только полные записи"
    elif ((status != 0)); then
        echo "Intel: ошибка сбора, код $status"
    fi
    if [[ $status == 0 || $status == 124 || $status == 137 ]]; then
        printf '%s\n' "$sample" | jq -e -s '
          [ .[] | (if type == "array" then .[] else . end)
            | .engines | objects | with_entries(.value = .value.busy)
            | select(length > 0) ] | last // empty' 2>/dev/null ||
            echo "Intel: нет полной записи или формат JSON не распознан"
    fi
fi

# На ноутбуке не обращаемся к случайно выбранному кластеру.
if [[ ${1:-} != --cluster ]]; then
    echo "Локальный режим. Kubernetes и DCGM пропущены."
    exit 0
fi

if command -v kubectl &>/dev/null; then
    echo "Ноды с GPU:"
    kubectl get nodes \
        -o custom-columns='NAME:.metadata.name,NVIDIA:.status.capacity.nvidia\.com/gpu,AMD:.status.capacity.amd\.com/gpu' \
        2>/dev/null | grep -v "<none>"

    echo "Pods использующие GPU:"
    kubectl get pods -A -o json 2>/dev/null \
        | jq -r '.items[] |
            .metadata as $m |
            .spec.containers[] |
            select(.resources.limits."nvidia.com/gpu" or .resources.limits."amd.com/gpu") |
            "\($m.namespace)\t\($m.name)\t\(.resources.limits."nvidia.com/gpu" // .resources.limits."amd.com/gpu") GPU"' \
        | column -t
fi

# ── DCGM Exporter метрики ─────────────────────────────────────────────────────
echo -e "\n=== DCGM Exporter (Prometheus metrics) ==="
if curl --max-time 3 -sf http://localhost:9400/metrics &>/dev/null; then
    echo "DCGM metrics available at http://localhost:9400/metrics"
    curl --max-time 3 -sf http://localhost:9400/metrics 2>/dev/null \
        | grep -E "DCGM_FI_DEV_GPU_UTIL|DCGM_FI_DEV_FB_USED|DCGM_FI_DEV_GPU_TEMP|DCGM_FI_DEV_POWER_USAGE" \
        | head -10
else
    echo "(DCGM Exporter не запущен - helm install dcgm-exporter nvidia/dcgm-exporter)"
fi
