variable "cluster_name" {
  description = "Name of the local kind Kubernetes cluster."
  type        = string
  default     = "sre-platform"
}

variable "worker_count" {
  description = "Number of kind worker nodes alongside the control-plane node."
  type        = number
  default     = 2
}

variable "ingress_http_port" {
  description = "Host TCP port mapped to Ingress-NGINX HTTP (80)."
  type        = number
  default     = 8080
}

variable "ingress_https_port" {
  description = "Host TCP port mapped to Ingress-NGINX HTTPS (443)."
  type        = number
  default     = 8443
}

variable "git_flavor" {
  description = "Local Git/CI service: 'gitea' (~150MB RAM), 'gitlab' (~6GB RAM), or 'none'."
  type        = string
  default     = "gitea"

  validation {
    condition     = contains(["gitea", "gitlab", "none"], var.git_flavor)
    error_message = "git_flavor must be one of: gitea, gitlab, none."
  }
}

variable "enable_argocd" {
  description = "Deploy ArgoCD GitOps controller behind Ingress."
  type        = bool
  default     = true
}

variable "enable_postgres" {
  description = "Deploy PostgreSQL database with pre-created appdb schema."
  type        = bool
  default     = true
}

variable "enable_redis" {
  description = "Deploy Redis standalone cache instance."
  type        = bool
  default     = true
}

variable "enable_monitoring" {
  description = "Deploy VictoriaMetrics + Grafana observability stack."
  type        = bool
  default     = true
}

variable "enable_demo_app" {
  description = "Deploy sample web service wired to Ingress and PostgreSQL env."
  type        = bool
  default     = true
}

variable "demo_app_image" {
  description = "Container image for demo app (swap to local capstone image if built)."
  type        = string
  default     = "hashicorp/http-echo:1.0"
}
