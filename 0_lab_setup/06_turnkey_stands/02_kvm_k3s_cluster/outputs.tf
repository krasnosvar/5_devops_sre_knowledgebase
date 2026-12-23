output "node_ips" {
  description = "Static IP addresses assigned inside turnkey-k3s-net."
  value = {
    master  = local.master_ip
    workers = local.worker_ips
  }
}

output "fetch_kubeconfig_cmd" {
  description = "Run once K3s finishes first-boot setup (~60-90s after apply)."
  value       = "${path.module}/generated/fetch-kubeconfig.sh"
}

output "service_urls" {
  description = "HTTP endpoints served via MetalLB + Ingress-NGINX."
  value = {
    demo_app = var.enable_demo_app ? "http://app.${local.nip_domain}" : "disabled"
    git      = var.git_flavor != "none" ? "http://git.${local.nip_domain}" : "disabled"
    minio    = var.enable_minio ? "http://minio.${local.nip_domain}" : "disabled"
    grafana  = var.enable_monitoring ? "http://grafana.${local.nip_domain}" : "disabled"
  }
}

output "ssh_commands" {
  description = "SSH commands for direct node access."
  value = concat(
    ["ssh -i ${replace(var.ssh_public_key_path, ".pub", "")} lab@${local.master_ip}  # k3s-master-1"],
    [for idx, ip in local.worker_ips : "ssh -i ${replace(var.ssh_public_key_path, ".pub", "")} lab@${ip}  # k3s-worker-${idx + 1}"]
  )
}

output "credentials" {
  description = "Generated cluster and service credentials."
  sensitive   = true
  value = {
    k3s_cluster_token = random_password.k3s_token.result
    postgres_user     = "appuser"
    postgres_db       = "appdb"
    postgres_password = random_password.postgres.result
    minio_root_user   = "minioadmin"
    minio_password    = random_password.minio.result
    gitea_user        = "gitea_admin"
    grafana_user      = "admin"
    ui_admin_password = random_password.admin_ui.result
  }
}
