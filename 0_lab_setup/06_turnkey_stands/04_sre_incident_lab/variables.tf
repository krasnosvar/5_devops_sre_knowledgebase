variable "scenario" {
  description = "Incident drill to provision: 'pending_pods', 'expired_tls', 'oom', or 'flapping_systemd'."
  type        = string
  default     = "pending_pods"

  validation {
    condition = contains(
      ["pending_pods", "expired_tls", "oom", "flapping_systemd"],
      var.scenario
    )
    error_message = "scenario must be one of: pending_pods, expired_tls, oom, flapping_systemd."
  }
}

variable "libvirt_uri" {
  description = "Libvirt URI used only for VM-based scenarios (oom, flapping_systemd)."
  type        = string
  default     = "qemu:///system"
}

variable "storage_pool_path" {
  description = "Host directory for libvirt qcow2 images (VM scenarios only)."
  type        = string
  default     = "/var/lib/libvirt/images/turnkey-incidents"
}

variable "base_image_url" {
  description = "Ubuntu 24.04 LTS cloud image URL (VM scenarios only)."
  type        = string
  default     = "https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64.img"
}

variable "ssh_public_key_path" {
  description = "SSH public key path for VM scenarios (oom, flapping_systemd)."
  type        = string
  default     = "~/.ssh/lab_key.pub"
}

variable "tools_repo_path" {
  description = "Relative or local path to 1_sysadm_sre_devops_tools for diagnostic command hints."
  type        = string
  default     = "../../../../1_sysadm_sre_devops_tools"
}
