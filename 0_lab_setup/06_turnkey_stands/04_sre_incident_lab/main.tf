provider "libvirt" {
  uri = var.libvirt_uri
}

locals {
  is_k8s         = var.scenario == "pending_pods"
  is_tls         = var.scenario == "expired_tls"
  is_vm          = contains(["oom", "flapping_systemd"], var.scenario)
  vm_ip          = "192.168.202.15"
  gw_ip          = "192.168.202.1"
  tools_dir      = "${var.tools_repo_path}/1_linux/3_scripts_bash_python"
  ssh_key_path   = pathexpand(var.ssh_public_key_path)
  ssh_key_exists = fileexists(local.ssh_key_path)
  ssh_pubkey = (
    local.ssh_key_exists
    ? trimspace(file(local.ssh_key_path))
    : "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMissingKeyRunSshKeygenFirst lab@invalid"
  )
}

# ---------------------------------------------------------------------------
# Scenario 1: pending_pods (kind cluster + 3 distinct scheduling failures)
# ---------------------------------------------------------------------------
resource "kind_cluster" "incident" {
  count           = local.is_k8s ? 1 : 0
  name            = "sre-drill-pending"
  wait_for_ready  = true
  kubeconfig_path = "${path.module}/generated/kubeconfig"

  kind_config {
    kind        = "Cluster"
    api_version = "kind.x-k8s.io/v1alpha4"

    node {
      role = "control-plane"
    }

    node {
      role = "worker"
    }
  }
}

provider "kubernetes" {
  host                   = try(kind_cluster.incident[0].endpoint, "https://127.0.0.1:6443")
  client_certificate     = try(kind_cluster.incident[0].client_certificate, "")
  client_key             = try(kind_cluster.incident[0].client_key, "")
  cluster_ca_certificate = try(kind_cluster.incident[0].cluster_ca_certificate, "")
}

resource "kubernetes_namespace" "payments" {
  count = local.is_k8s ? 1 : 0

  metadata {
    name = "payments"
  }
}

resource "kubernetes_deployment" "cpu_starved" {
  count            = local.is_k8s ? 1 : 0
  wait_for_rollout = false

  metadata {
    name      = "checkout-cpu-starved"
    namespace = kubernetes_namespace.payments[0].metadata[0].name
  }

  spec {
    replicas = 1

    selector {
      match_labels = {
        app = "checkout-cpu-starved"
      }
    }

    template {
      metadata {
        labels = {
          app = "checkout-cpu-starved"
        }
      }

      spec {
        container {
          name  = "worker"
          image = "registry.k8s.io/pause:3.10"

          resources {
            requests = {
              cpu    = "64"
              memory = "256Mi"
            }
          }
        }
      }
    }
  }
}

resource "kubernetes_deployment" "missing_pvc" {
  count            = local.is_k8s ? 1 : 0
  wait_for_rollout = false

  metadata {
    name      = "billing-missing-pvc"
    namespace = kubernetes_namespace.payments[0].metadata[0].name
  }

  spec {
    replicas = 1

    selector {
      match_labels = {
        app = "billing-missing-pvc"
      }
    }

    template {
      metadata {
        labels = {
          app = "billing-missing-pvc"
        }
      }

      spec {
        container {
          name  = "app"
          image = "registry.k8s.io/pause:3.10"

          volume_mount {
            name       = "ledger"
            mount_path = "/data"
          }
        }

        volume {
          name = "ledger"
          persistent_volume_claim {
            claim_name = "nonexistent-fast-nvme-pvc"
          }
        }
      }
    }
  }
}

resource "kubernetes_deployment" "selector_mismatch" {
  count            = local.is_k8s ? 1 : 0
  wait_for_rollout = false

  metadata {
    name      = "fraud-gpu-selector"
    namespace = kubernetes_namespace.payments[0].metadata[0].name
  }

  spec {
    replicas = 1

    selector {
      match_labels = {
        app = "fraud-gpu-selector"
      }
    }

    template {
      metadata {
        labels = {
          app = "fraud-gpu-selector"
        }
      }

      spec {
        node_selector = {
          "accelerator" = "nvidia-h100"
        }

        container {
          name  = "detector"
          image = "registry.k8s.io/pause:3.10"
        }
      }
    }
  }
}

# ---------------------------------------------------------------------------
# Scenario 2: expired_tls (imminent-expiry + healthy X.509 PEM inventory)
# ---------------------------------------------------------------------------
resource "tls_private_key" "drill" {
  count       = local.is_tls ? 2 : 0
  algorithm   = "ECDSA"
  ecdsa_curve = "P256"
}

resource "tls_self_signed_cert" "imminent_expiry" {
  count                 = local.is_tls ? 1 : 0
  private_key_pem       = tls_private_key.drill[0].private_key_pem
  validity_period_hours = 24

  subject {
    common_name  = "legacy-gateway.example.invalid"
    organization = "SRE Incident Lab"
  }

  dns_names = ["legacy-gateway.example.invalid"]

  allowed_uses = [
    "key_encipherment",
    "digital_signature",
    "server_auth",
  ]
}

resource "tls_self_signed_cert" "healthy" {
  count                 = local.is_tls ? 1 : 0
  private_key_pem       = tls_private_key.drill[1].private_key_pem
  validity_period_hours = 2160

  subject {
    common_name  = "api.example.invalid"
    organization = "SRE Incident Lab"
  }

  dns_names = ["api.example.invalid"]

  allowed_uses = [
    "key_encipherment",
    "digital_signature",
    "server_auth",
  ]
}

resource "local_file" "imminent_cert" {
  count           = local.is_tls ? 1 : 0
  filename        = "${path.module}/generated/certs/legacy-gateway-expiring.pem"
  file_permission = "0644"
  content         = tls_self_signed_cert.imminent_expiry[0].cert_pem
}

resource "local_file" "healthy_cert" {
  count           = local.is_tls ? 1 : 0
  filename        = "${path.module}/generated/certs/api-healthy.pem"
  file_permission = "0644"
  content         = tls_self_signed_cert.healthy[0].cert_pem
}

# ---------------------------------------------------------------------------
# Scenarios 3 & 4: KVM VM incidents (`oom` and `flapping_systemd`)
# ---------------------------------------------------------------------------
resource "libvirt_pool" "incident" {
  count = local.is_vm ? 1 : 0
  name  = "turnkey-incident-pool"
  type  = "dir"
  target {
    path = var.storage_pool_path
  }
}

resource "libvirt_volume" "base_image" {
  count  = local.is_vm ? 1 : 0
  name   = "ubuntu-24.04-base.qcow2"
  pool   = libvirt_pool.incident[0].name
  source = var.base_image_url
  format = "qcow2"
}

resource "libvirt_network" "incident_net" {
  count     = local.is_vm ? 1 : 0
  name      = "turnkey-incident-net"
  mode      = "nat"
  domain    = "incident.lab"
  addresses = ["192.168.202.0/24"]

  dhcp {
    enabled = true
  }

  dns {
    enabled = true
  }
}

resource "libvirt_volume" "incident_disk" {
  count          = local.is_vm ? 1 : 0
  name           = "incident-${var.scenario}.qcow2"
  pool           = libvirt_pool.incident[0].name
  base_volume_id = libvirt_volume.base_image[0].id
  size           = 15 * 1024 * 1024 * 1024
  format         = "qcow2"
}

resource "libvirt_cloudinit_disk" "incident_init" {
  count = local.is_vm ? 1 : 0
  name  = "incident-${var.scenario}-init.iso"
  pool  = libvirt_pool.incident[0].name

  network_config = templatefile("${path.module}/templates/netplan.yaml.tftpl", {
    ip_address = local.vm_ip
    gateway_ip = local.gw_ip
  })

  user_data = templatefile("${path.module}/templates/vm_incident.cloudinit.yaml.tftpl", {
    hostname       = "incident-${replace(var.scenario, "_", "-")}"
    ssh_public_key = local.ssh_pubkey
    scenario       = var.scenario
  })
}

resource "libvirt_domain" "incident_vm" {
  count  = local.is_vm ? 1 : 0
  name   = "incident-${replace(var.scenario, "_", "-")}"
  memory = 1536
  vcpu   = 2

  cloudinit = libvirt_cloudinit_disk.incident_init[0].id

  network_interface {
    network_id     = libvirt_network.incident_net[0].id
    wait_for_lease = false
  }

  disk {
    volume_id = libvirt_volume.incident_disk[0].id
  }

  console {
    type        = "pty"
    target_port = "0"
    target_type = "serial"
  }

  lifecycle {
    precondition {
      condition     = local.ssh_key_exists
      error_message = "SSH public key not found at var.ssh_public_key_path. Generate it with: ssh-keygen -t ed25519 -f ~/.ssh/lab_key -N \"\""
    }
  }
}
