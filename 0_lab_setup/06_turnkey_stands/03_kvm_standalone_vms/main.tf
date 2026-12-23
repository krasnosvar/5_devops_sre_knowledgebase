provider "libvirt" {
  uri = var.libvirt_uri
}

locals {
  gateway_ip      = "192.168.200.1"
  git_ip          = "192.168.200.11"
  data_ip         = "192.168.200.12"
  app_ip          = "192.168.200.13"
  ssh_key_path    = pathexpand(var.ssh_public_key_path)
  ssh_key_exists  = fileexists(local.ssh_key_path)
  ssh_privkey_est = replace(var.ssh_public_key_path, ".pub", "")
  ssh_pubkey = (
    local.ssh_key_exists
    ? trimspace(file(local.ssh_key_path))
    : "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMissingKeyRunSshKeygenFirst lab@invalid"
  )

  vms = merge(
    var.enable_git_vm ? {
      git = {
        hostname  = "vm-git"
        ip        = local.git_ip
        memory_mb = var.git_vm_memory_mb
        userdata = templatefile("${path.module}/templates/vm_git.cloudinit.yaml.tftpl", {
          hostname       = "vm-git"
          ssh_public_key = local.ssh_pubkey
          git_ip         = local.git_ip
          git_flavor     = var.git_flavor
          admin_password = random_password.admin_ui.result
        })
      }
    } : {},
    var.enable_data_vm ? {
      data = {
        hostname  = "vm-data"
        ip        = local.data_ip
        memory_mb = var.data_vm_memory_mb
        userdata = templatefile("${path.module}/templates/vm_data.cloudinit.yaml.tftpl", {
          hostname          = "vm-data"
          ssh_public_key    = local.ssh_pubkey
          postgres_password = random_password.postgres.result
          minio_password    = random_password.minio.result
        })
      }
    } : {},
    var.enable_app_vm ? {
      app = {
        hostname  = "vm-app"
        ip        = local.app_ip
        memory_mb = var.app_vm_memory_mb
        userdata = templatefile("${path.module}/templates/vm_app.cloudinit.yaml.tftpl", {
          hostname          = "vm-app"
          ssh_public_key    = local.ssh_pubkey
          app_ip            = local.app_ip
          git_ip            = local.git_ip
          data_ip           = local.data_ip
          enable_git_vm     = var.enable_git_vm
          enable_data_vm    = var.enable_data_vm
          postgres_password = random_password.postgres.result
          admin_password    = random_password.admin_ui.result
        })
      }
    } : {}
  )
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

resource "libvirt_pool" "standalone" {
  name = "turnkey-standalone-pool"
  type = "dir"
  target {
    path = var.storage_pool_path
  }
}

resource "libvirt_volume" "base_image" {
  name   = "ubuntu-24.04-base.qcow2"
  pool   = libvirt_pool.standalone.name
  source = var.base_image_url
  format = "qcow2"
}

resource "libvirt_network" "standalone_net" {
  name      = "turnkey-standalone-net"
  mode      = "nat"
  domain    = "infra.lab"
  addresses = ["192.168.200.0/24"]

  dhcp {
    enabled = true
  }

  dns {
    enabled = true
  }
}

resource "libvirt_volume" "vm_disk" {
  for_each       = local.vms
  name           = "${each.value.hostname}.qcow2"
  pool           = libvirt_pool.standalone.name
  base_volume_id = libvirt_volume.base_image.id
  size           = var.vm_disk_gb * 1024 * 1024 * 1024
  format         = "qcow2"
}

resource "libvirt_cloudinit_disk" "vm_init" {
  for_each = local.vms
  name     = "${each.value.hostname}-init.iso"
  pool     = libvirt_pool.standalone.name

  network_config = templatefile("${path.module}/templates/netplan.yaml.tftpl", {
    ip_address = each.value.ip
    gateway_ip = local.gateway_ip
  })

  user_data = each.value.userdata
}

resource "libvirt_domain" "vm" {
  for_each = local.vms
  name     = each.value.hostname
  memory   = each.value.memory_mb
  vcpu     = var.vm_vcpus

  cloudinit = libvirt_cloudinit_disk.vm_init[each.key].id

  network_interface {
    network_id     = libvirt_network.standalone_net.id
    wait_for_lease = false
  }

  disk {
    volume_id = libvirt_volume.vm_disk[each.key].id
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

resource "local_file" "ansible_inventory" {
  filename        = "${path.module}/generated/inventory.ini"
  file_permission = "0644"
  content = join("\n", compact([
    "[all:vars]",
    "ansible_user=lab",
    "ansible_ssh_private_key_file=${local.ssh_privkey_est}",
    "ansible_ssh_common_args='-o StrictHostKeyChecking=accept-new'",
    "",
    "[git]",
    var.enable_git_vm ? "vm-git ansible_host=${local.git_ip}" : "",
    "",
    "[data]",
    var.enable_data_vm ? "vm-data ansible_host=${local.data_ip}" : "",
    "",
    "[app]",
    var.enable_app_vm ? "vm-app ansible_host=${local.app_ip}" : "",
    ""
  ]))
}

resource "local_file" "ssh_config" {
  filename        = "${path.module}/generated/ssh_config"
  file_permission = "0600"
  content = join("\n\n", [
    for k, v in local.vms : <<-EOT
      Host ${v.hostname}
        HostName ${v.ip}
        User lab
        IdentityFile ${local.ssh_privkey_est}
        StrictHostKeyChecking accept-new
    EOT
  ])
}
