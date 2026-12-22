output "kubeconfig_path" {
  description = "Path to generated kubeconfig for this kind cluster."
  value       = kind_cluster.this.kubeconfig_path
}

output "service_urls" {
  description = "HTTP endpoints exposed via Ingress-NGINX on localhost."
  value = {
    demo_app = var.enable_demo_app ? "http://${local.app_host}:${var.ingress_http_port}" : "disabled"
    git      = var.git_flavor != "none" ? "http://${local.git_host}:${var.ingress_http_port}" : "disabled"
    argocd   = var.enable_argocd ? "http://${local.argo_host}:${var.ingress_http_port}" : "disabled"
    grafana  = var.enable_monitoring ? "http://${local.graf_host}:${var.ingress_http_port}" : "disabled"
  }
}

output "postgres_port_forward_cmd" {
  description = "Command to expose in-cluster PostgreSQL on localhost:5432."
  value       = var.enable_postgres ? "kubectl --kubeconfig=${kind_cluster.this.kubeconfig_path} -n data port-forward svc/postgresql 5432:5432" : "disabled"
}

output "credentials" {
  description = "Auto-generated lab credentials (inspect with `tofu output -json credentials`)."
  sensitive   = true
  value = {
    postgres_user     = "appuser"
    postgres_db       = "appdb"
    postgres_password = random_password.postgres.result
    gitea_admin_user  = "gitea_admin"
    gitea_password    = random_password.gitea_admin.result
    grafana_user      = "admin"
    grafana_password  = random_password.grafana_admin.result
  }
}
