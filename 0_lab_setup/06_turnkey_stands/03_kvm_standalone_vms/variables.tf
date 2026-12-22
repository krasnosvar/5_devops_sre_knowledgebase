variable "libvirt_uri" {
  description = "Libvirt connection URI on the Linux KVM host."
  type        = string
  default     = "qemu:///system"
}

variable "storage_pool_path" {
  description = "Host directory for libvirt qcow2 images of this stand."
  type        = string
  default     = "/var/lib/libvirt/images/turnkey-standalone"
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

variable "git_flavor" {
  description = "Git server on vm-git: 'gitea' (~2GB VM) or 'gitlab' (~6GB VM)."
  type        = string
  default     = "gitea"

  validation {
    condition     = contains(["gitea", "gitlab"], var.git_flavor)
    error_message = "git_flavor must be either 'gitea' or 'gitlab'."
  }
}

variable "enable_git_vm" {
  description = "Provision vm-git (192.168.200.11) with Gitea or GitLab CE."
  type        = bool
  default     = true
}

variable "enable_data_vm" {
  description = "Provision vm-data (192.168.200.12) with PostgreSQL + MinIO S3."
  type        = bool
  default     = true
}

variable "enable_app_vm" {
  description = "Provision vm-app (192.168.200.13) with Nginx TLS + app + Grafana."
  type        = bool
  default     = true
}

variable "git_vm_memory_mb" {
  description = "RAM (MiB) for vm-git (increase to 6144 when git_flavor='gitlab')."
  type        = number
  default     = 2048
}

variable "data_vm_memory_mb" {
  description = "RAM (MiB) for vm-data."
  type        = number
  default     = 2048
}

variable "app_vm_memory_mb" {
  description = "RAM (MiB) for vm-app."
  type        = number
  default     = 2048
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
