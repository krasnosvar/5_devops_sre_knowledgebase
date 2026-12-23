provider "libvirt" {
  uri = var.libvirt_uri
}

locals {
  gateway_ip     = "192.168.201.1"
  master_ip      = "192.168.201.10"
  ingress_vip    = "192.168.201.200"
  nip_domain     = "${local.ingress_vip}.nip.io"
  worker_ips     = [for idx in range(var.worker_count) : "192.168.201.${21 + idx}"]
  ssh_key_path   = pathexpand(var.ssh_public_key_path)
  ssh_key_exists = fileexists(local.ssh_key_path)
  ssh_pubkey = (
    local.ssh_key_exists
    ? trimspace(file(local.ssh_key_path))
    : "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMissingKeyRunSshKeygenFirst lab@invalid"
  )
}

resource "random_password" "k3s_token" {
  length  = 32
  special = false
}

resource "random_password" "postgres" {
  length  = 20
  special = false
}

resource "random_password" "minio" {
  length  = 20
  special = false
}

resource "random_password" "admin_ui" {
  length  = 20
  special = false
}

resource "libvirt_pool" "k3s" {
  name = "turnkey-k3s-pool"
  type = "dir"
  target {
    path = var.storage_pool_path
  }
}

resource "libvirt_volume" "base_image" {
  name   = "ubuntu-24.04-base.qcow2"
  pool   = libvirt_pool.k3s.name
  source = var.base_image_url
  format = "qcow2"
}

resource "libvirt_network" "k3s_net" {
  name      = "turnkey-k3s-net"
  mode      = "nat"
  domain    = "k3s.lab"
  addresses = ["192.168.201.0/24"]

  dhcp {
    enabled = true
  }

  dns {
    enabled = true
  }
}

resource "libvirt_volume" "master_disk" {
  name           = "k3s-master-1.qcow2"
  pool           = libvirt_pool.k3s.name
  base_volume_id = libvirt_volume.base_image.id
  size           = var.vm_disk_gb * 1024 * 1024 * 1024
  format         = "qcow2"
}

resource "libvirt_cloudinit_disk" "master_init" {
  name = "k3s-master-1-init.iso"
  pool = libvirt_pool.k3s.name

  network_config = templatefile("${path.module}/templates/netplan.yaml.tftpl", {
    ip_address = local.master_ip
    gateway_ip = local.gateway_ip
  })

  user_data = templatefile("${path.module}/templates/master.cloudinit.yaml.tftpl", {
    hostname          = "k3s-master-1"
    ssh_public_key    = local.ssh_pubkey
    master_ip         = local.master_ip
    ingress_vip       = local.ingress_vip
    nip_domain        = local.nip_domain
    k3s_token         = random_password.k3s_token.result
    postgres_password = random_password.postgres.result
    minio_password    = random_password.minio.result
    admin_password    = random_password.admin_ui.result
    git_flavor        = var.git_flavor
    enable_postgres   = var.enable_postgres
    enable_minio      = var.enable_minio
    enable_monitoring = var.enable_monitoring
    enable_demo_app   = var.enable_demo_app
  })
}

resource "libvirt_domain" "master" {
  name   = "k3s-master-1"
  memory = var.master_memory_mb
  vcpu   = var.vm_vcpus

  cloudinit = libvirt_cloudinit_disk.master_init.id

  network_interface {
    network_id     = libvirt_network.k3s_net.id
    wait_for_lease = false
  }

  disk {
    volume_id = libvirt_volume.master_disk.id
  }

  console {
    type        = "pty"
    target_port = "0"
    target_type = "serial"
  }

  graphics {
    type        = "vnc"
    listen_type = "address"
  }

  lifecycle {
    precondition {
      condition     = local.ssh_key_exists
      error_message = "SSH public key not found at var.ssh_public_key_path. Generate it with: ssh-keygen -t ed25519 -f ~/.ssh/lab_key -N \"\""
    }
  }
}

resource "libvirt_volume" "worker_disk" {
  count          = var.worker_count
  name           = "k3s-worker-${count.index + 1}.qcow2"
  pool           = libvirt_pool.k3s.name
  base_volume_id = libvirt_volume.base_image.id
  size           = var.vm_disk_gb * 1024 * 1024 * 1024
  format         = "qcow2"
}

resource "libvirt_cloudinit_disk" "worker_init" {
  count = var.worker_count
  name  = "k3s-worker-${count.index + 1}-init.iso"
  pool  = libvirt_pool.k3s.name

  network_config = templatefile("${path.module}/templates/netplan.yaml.tftpl", {
    ip_address = local.worker_ips[count.index]
    gateway_ip = local.gateway_ip
  })

  user_data = templatefile("${path.module}/templates/worker.cloudinit.yaml.tftpl", {
    hostname       = "k3s-worker-${count.index + 1}"
    ssh_public_key = local.ssh_pubkey
    worker_ip      = local.worker_ips[count.index]
    master_ip      = local.master_ip
    k3s_token      = random_password.k3s_token.result
  })
}

resource "libvirt_domain" "worker" {
  count  = var.worker_count
  name   = "k3s-worker-${count.index + 1}"
  memory = var.worker_memory_mb
  vcpu   = var.vm_vcpus

  cloudinit = libvirt_cloudinit_disk.worker_init[count.index].id

  network_interface {
    network_id     = libvirt_network.k3s_net.id
    wait_for_lease = false
  }

  disk {
    volume_id = libvirt_volume.worker_disk[count.index].id
  }

  console {
    type        = "pty"
    target_port = "0"
    target_type = "serial"
  }

  graphics {
    type        = "vnc"
    listen_type = "address"
  }

  depends_on = [libvirt_domain.master]
}

resource "local_file" "fetch_kubeconfig_helper" {
  filename        = "${path.module}/generated/fetch-kubeconfig.sh"
  file_permission = "0755"
  content         = <<-EOT
    #!/usr/bin/env bash
    set -euo pipefail
    KEY_PATH="$${1:-$${HOME}/.ssh/lab_key}"
    OUT_FILE="$(dirname "$(realpath "$0")")/kubeconfig"
    ssh -o StrictHostKeyChecking=accept-new -i "$KEY_PATH" lab@${local.master_ip} \
      'sudo cat /etc/rancher/k3s/k3s.yaml' \
      | sed 's/127.0.0.1/${local.master_ip}/g' > "$OUT_FILE"
    chmod 0600 "$OUT_FILE"
    printf 'Saved kubeconfig (0600): %s\n' "$OUT_FILE"
  EOT
}
