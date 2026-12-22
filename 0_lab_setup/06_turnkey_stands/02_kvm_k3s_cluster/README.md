# Стенд 02. Multi-VM Kubernetes-кластер на KVM (`libvirt` + K3s)

Полноценный многоузловой кластер из 3 виртуальных машин Ubuntu 24.04
(`k3s-master-1` + 2 `k3s-worker`) в изолированной сети
`192.168.201.0/24` с автоматической раскаткой MetalLB, Ingress-NGINX,
PostgreSQL, MinIO S3, Gitea/GitLab и VictoriaMetrics + Grafana через
встроенный в K3s `helm-controller`.

## Запуск одной командой

```bash
test -f ~/.ssh/lab_key || ssh-keygen -t ed25519 -f ~/.ssh/lab_key -N ""
tofu init
tofu apply
```

Примерно через 60-90 секунд после загрузки VM заберите готовый
`kubeconfig` (с правами `0600`) на хост:

```bash
./generated/fetch-kubeconfig.sh
export KUBECONFIG="$PWD/generated/kubeconfig"
kubectl get nodes,pods -A
tofu output service_urls
tofu output -json credentials | jq .
```

## Почему приложения описаны через `HelmChart` CRD

Все сервисы кладутся через `cloud-init` в
`/var/lib/rancher/k3s/server/manifests/`. Благодаря этому:
- не нужны SSH-провижинеры `remote-exec`;
- `tofu destroy` мгновенно удаляет виртуальные машины и сеть `libvirt`,
  никогда не зависая на недоступном API выключаемого Kubernetes.

## Удаление стенда

```bash
tofu destroy
```
