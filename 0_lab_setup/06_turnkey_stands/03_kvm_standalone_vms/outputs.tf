output "vm_ips" {
  description = "Static IP addresses of provisioned standalone VMs."
  value       = { for k, v in local.vms : v.hostname => v.ip }
}

output "service_urls" {
  description = "HTTP/HTTPS/DB endpoints across the standalone Linux VMs."
  value = {
    git_ui        = var.enable_git_vm ? (var.git_flavor == "gitea" ? "http://${local.git_ip}:3000" : "http://${local.git_ip}") : "disabled"
    postgres_dsn  = var.enable_data_vm ? "postgresql://appuser:<password>@${local.data_ip}:5432/appdb" : "disabled"
    minio_s3_api  = var.enable_data_vm ? "http://${local.data_ip}:9000" : "disabled"
    minio_console = var.enable_data_vm ? "http://${local.data_ip}:9001" : "disabled"
    app_https     = var.enable_app_vm ? "https://${local.app_ip}" : "disabled"
    grafana_ui    = var.enable_app_vm ? "http://${local.app_ip}:3000" : "disabled"
  }
}

output "ansible_ping_cmd" {
  description = "Ready-to-run Ansible connectivity check against generated inventory."
  value       = "ansible all -i ${path.module}/generated/inventory.ini -m ping"
}

output "ssh_shortcut_cmd" {
  description = "Connect by VM hostname using generated ssh_config."
  value       = "ssh -F ${path.module}/generated/ssh_config vm-app"
}

output "credentials" {
  description = "Generated credentials for PostgreSQL, MinIO, Git, and Grafana."
  sensitive   = true
  value = {
    postgres_user     = "appuser"
    postgres_db       = "appdb"
    postgres_password = random_password.postgres.result
    minio_root_user   = "minioadmin"
    minio_password    = random_password.minio.result
    minio_buckets     = ["backups", "tfstate"]
    git_admin_user    = var.git_flavor == "gitea" ? "gitea_admin" : "root"
    grafana_user      = "admin"
    ui_admin_password = random_password.admin_ui.result
  }
}
