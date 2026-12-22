variable "libvirt_uri" {
  description = "Libvirt connection URI on the Linux KVM host."
  type        = string
  default     = "qemu:///system"
}

variable "storage_pool_path" {
  description = "Host directory for libvirt qcow2 images of this stand."
  type        = string
  default     = "/var/lib/libvirt/images/turnkey-k3s"
}

variable "base_image_url" {
  description = "Ubuntu 24.04 LTS cloud image URL or local cached file path."
  type        = string
  default     = "https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64.img"
}

variable "ssh_public_key_path" {
  description = "Path to SSH public key injected into the `lab` user."
  type        = string
  default     = "~/.ssh/lab_key.pub"
}

variable "worker_count" {
  description = "Number of K3s worker VMs (1..4)."
  type        = number
  default     = 2

  validation {
    condition     = var.worker_count >= 1 && var.worker_count <= 4
    error_message = "worker_count must be between 1 and 4."
  }
}

variable "master_memory_mb" {
  description = "RAM (MiB) for the K3s server VM."
  type        = number
  default     = 3072
}

variable "worker_memory_mb" {
  description = "RAM (MiB) for each K3s worker VM."
  type        = number
  default     = 3072
}

variable "vm_vcpus" {
  description = "vCPU count per VM."
  type        = number
  default     = 2
}

variable "vm_disk_gb" {
  description = "Root disk size (GiB) per VM."
  type        = number
  default     = 25
}

variable "git_flavor" {
  description = "In-cluster Git service: 'gitea', 'gitlab', or 'none'."
  type        = string
  default     = "gitea"

  validation {
    condition     = contains(["gitea", "gitlab", "none"], var.git_flavor)
    error_message = "git_flavor must be one of: gitea, gitlab, none."
  }
}

variable "enable_postgres" {
  description = "Auto-deploy PostgreSQL via K3s HelmChart controller."
  type        = bool
  default     = true
}

variable "enable_minio" {
  description = "Auto-deploy MinIO S3 storage via K3s HelmChart controller."
  type        = bool
  default     = true
}

variable "enable_monitoring" {
  description = "Auto-deploy VictoriaMetrics + Grafana via K3s HelmChart."
  type        = bool
  default     = true
}

variable "enable_demo_app" {
  description = "Auto-deploy sample web workload behind Ingress + MetalLB."
  type        = bool
  default     = true
}
