locals {
  nip_domain = "127.0.0.1.nip.io"
  app_host   = "app.${local.nip_domain}"
  git_host   = "git.${local.nip_domain}"
  argo_host  = "argocd.${local.nip_domain}"
  graf_host  = "grafana.${local.nip_domain}"
}

resource "random_password" "postgres" {
  length  = 20
  special = false
}

resource "random_password" "gitea_admin" {
  length  = 20
  special = false
}

resource "random_password" "grafana_admin" {
  length  = 20
  special = false
}

resource "kind_cluster" "this" {
  name            = var.cluster_name
  wait_for_ready  = true
  kubeconfig_path = "${path.module}/generated/kubeconfig"

  kind_config {
    kind        = "Cluster"
    api_version = "kind.x-k8s.io/v1alpha4"

    node {
      role = "control-plane"

      kubeadm_config_patches = [
        yamlencode({
          kind = "InitConfiguration"
          nodeRegistration = {
            kubeletExtraArgs = {
              "node-labels" = "ingress-ready=true"
            }
          }
        })
      ]

      extra_port_mappings {
        container_port = 80
        host_port      = var.ingress_http_port
        protocol       = "TCP"
      }

      extra_port_mappings {
        container_port = 443
        host_port      = var.ingress_https_port
        protocol       = "TCP"
      }
    }

    dynamic "node" {
      for_each = range(var.worker_count)
      content {
        role = "worker"
      }
    }
  }
}

provider "kubernetes" {
  host                   = kind_cluster.this.endpoint
  client_certificate     = kind_cluster.this.client_certificate
  client_key             = kind_cluster.this.client_key
  cluster_ca_certificate = kind_cluster.this.cluster_ca_certificate
}

provider "helm" {
  kubernetes {
    host                   = kind_cluster.this.endpoint
    client_certificate     = kind_cluster.this.client_certificate
    client_key             = kind_cluster.this.client_key
    cluster_ca_certificate = kind_cluster.this.cluster_ca_certificate
  }
}

resource "helm_release" "ingress_nginx" {
  name             = "ingress-nginx"
  repository       = "https://kubernetes.github.io/ingress-nginx"
  chart            = "ingress-nginx"
  namespace        = "ingress-nginx"
  create_namespace = true
  wait             = true
  timeout          = 300

  values = [
    file("${path.module}/templates/values/ingress-nginx.yaml.tftpl")
  ]
}

resource "helm_release" "postgresql" {
  count            = var.enable_postgres ? 1 : 0
  name             = "postgresql"
  repository       = "https://charts.bitnami.com/bitnami"
  chart            = "postgresql"
  namespace        = "data"
  create_namespace = true
  wait             = true
  timeout          = 300

  values = [
    templatefile("${path.module}/templates/values/postgresql.yaml.tftpl", {
      db_password = random_password.postgres.result
    })
  ]
}

resource "helm_release" "redis" {
  count            = var.enable_redis ? 1 : 0
  name             = "redis"
  repository       = "https://charts.bitnami.com/bitnami"
  chart            = "redis"
  namespace        = "data"
  create_namespace = true
  wait             = true
  timeout          = 300

  set {
    name  = "architecture"
    value = "standalone"
  }

  set {
    name  = "auth.enabled"
    value = "false"
  }
}

resource "helm_release" "gitea" {
  count            = var.git_flavor == "gitea" ? 1 : 0
  name             = "gitea"
  repository       = "https://dl.gitea.com/charts/"
  chart            = "gitea"
  namespace        = "git"
  create_namespace = true
  wait             = true
  timeout          = 360

  values = [
    templatefile("${path.module}/templates/values/gitea.yaml.tftpl", {
      git_host       = local.git_host
      http_port      = var.ingress_http_port
      admin_password = random_password.gitea_admin.result
    })
  ]

  depends_on = [helm_release.ingress_nginx]
}

resource "helm_release" "gitlab" {
  count            = var.git_flavor == "gitlab" ? 1 : 0
  name             = "gitlab"
  repository       = "https://charts.gitlab.io/"
  chart            = "gitlab"
  namespace        = "git"
  create_namespace = true
  wait             = true
  timeout          = 900

  values = [
    templatefile("${path.module}/templates/values/gitlab.yaml.tftpl", {
      nip_domain = local.nip_domain
    })
  ]

  depends_on = [helm_release.ingress_nginx]
}

resource "helm_release" "argocd" {
  count            = var.enable_argocd ? 1 : 0
  name             = "argocd"
  repository       = "https://argoproj.github.io/argo-helm"
  chart            = "argo-cd"
  namespace        = "argocd"
  create_namespace = true
  wait             = true
  timeout          = 360

  values = [
    templatefile("${path.module}/templates/values/argocd.yaml.tftpl", {
      argo_host = local.argo_host
    })
  ]

  depends_on = [helm_release.ingress_nginx]
}

resource "helm_release" "monitoring" {
  count            = var.enable_monitoring ? 1 : 0
  name             = "vm-k8s-stack"
  repository       = "https://victoriametrics.github.io/helm-charts/"
  chart            = "victoria-metrics-k8s-stack"
  namespace        = "monitoring"
  create_namespace = true
  wait             = true
  timeout          = 420

  values = [
    templatefile("${path.module}/templates/values/monitoring.yaml.tftpl", {
      graf_host      = local.graf_host
      admin_password = random_password.grafana_admin.result
    })
  ]

  depends_on = [helm_release.ingress_nginx]
}

resource "kubernetes_namespace" "demo_app" {
  count = var.enable_demo_app ? 1 : 0

  metadata {
    name = "demo-app"
  }

  depends_on = [kind_cluster.this]
}

resource "kubernetes_deployment" "demo_app" {
  count = var.enable_demo_app ? 1 : 0

  metadata {
    name      = "capstone-demo"
    namespace = kubernetes_namespace.demo_app[0].metadata[0].name
    labels = {
      app = "capstone-demo"
    }
  }

  spec {
    replicas = 2

    selector {
      match_labels = {
        app = "capstone-demo"
      }
    }

    template {
      metadata {
        labels = {
          app = "capstone-demo"
        }
      }

      spec {
        container {
          name  = "app"
          image = var.demo_app_image
          args  = ["-listen=:8080", "-text=sre-platform-ok"]

          port {
            container_port = 8080
          }

          env {
            name  = "DB_HOST"
            value = "postgresql.data.svc.cluster.local"
          }

          env {
            name  = "DB_NAME"
            value = "appdb"
          }

          resources {
            requests = {
              cpu    = "50m"
              memory = "64Mi"
            }
            limits = {
              cpu    = "200m"
              memory = "128Mi"
            }
          }

          readiness_probe {
            http_get {
              path = "/"
              port = 8080
            }
            initial_delay_seconds = 3
            period_seconds        = 5
          }
        }
      }
    }
  }
}

resource "kubernetes_service" "demo_app" {
  count = var.enable_demo_app ? 1 : 0

  metadata {
    name      = "capstone-demo"
    namespace = kubernetes_namespace.demo_app[0].metadata[0].name
  }

  spec {
    selector = {
      app = "capstone-demo"
    }

    port {
      port        = 80
      target_port = 8080
    }
  }
}

resource "kubernetes_ingress_v1" "demo_app" {
  count = var.enable_demo_app ? 1 : 0

  metadata {
    name      = "capstone-demo"
    namespace = kubernetes_namespace.demo_app[0].metadata[0].name
  }

  spec {
    ingress_class_name = "nginx"

    rule {
      host = local.app_host

      http {
        path {
          path      = "/"
          path_type = "Prefix"

          backend {
            service {
              name = kubernetes_service.demo_app[0].metadata[0].name
              port {
                number = 80
              }
            }
          }
        }
      }
    }
  }

  depends_on = [helm_release.ingress_nginx]
}
