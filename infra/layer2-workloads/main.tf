# Read the outputs directly from your Layer 1 local state file
data "terraform_remote_state" "platform" {
  backend = "local"

  config = {
    path = "../layer1-platform/terraform.tfstate"
  }
}

data "google_client_config" "default" {}

# Look up the metadata details of your active project boundary
data "google_project" "current" {
  project_id = var.project_id
}

# Dynamically wire up K8s using the outputs from Layer 1
provider "kubernetes" {
  host                   = "https://${data.terraform_remote_state.platform.outputs.cluster_endpoint}"
  token                  = data.google_client_config.default.access_token
  cluster_ca_certificate = base64decode(data.terraform_remote_state.platform.outputs.cluster_ca_certificate)
}

# ====================================================================
# SECURITY ASSETS & CLIENT GENERATION
# ====================================================================

resource "google_iap_brand" "project_brand" {
  support_email     = "daniel.kemper01@gmail.com"
  application_title = "Auth Sandbox Internal expressapi"
  project           = var.project_id
}

resource "google_iap_client" "oauth_client" {
  display_name = "Auth Sbx Workload Client"
  brand        = google_iap_brand.project_brand.name
}

resource "google_iap_web_backend_service_iam_binding" "expressapi_m2m_access" {
  count               = var.iap_backend_numeric_id == "PENDING" ? 0 : 1
  project             = var.project_id
  web_backend_service = var.iap_backend_numeric_id
  role                = "roles/iap.httpsResourceAccessor"
  members             = ["serviceAccount:${data.terraform_remote_state.platform.outputs.expressapi_m2m_service_account_email}"]
}

# ====================================================================
# CRYPTOGRAPHIC & WORKLOAD MANIFESTS
# ====================================================================

resource "tls_private_key" "gateway_cert_key" {
  algorithm = "RSA"
  rsa_bits  = 2048
}

resource "tls_self_signed_cert" "gateway_cert" {
  private_key_pem = tls_private_key.gateway_cert_key.private_key_pem

  subject {
    common_name  = "api.${data.terraform_remote_state.platform.outputs.gateway_static_ip}.nip.io"
    organization = "Sandbox DevSecOps"
  }

  validity_period_hours = 8760
  allowed_uses          = ["key_encipherment", "digital_signature", "server_auth"]
  dns_names             = ["api.${data.terraform_remote_state.platform.outputs.gateway_static_ip}.nip.io"]
}

resource "kubernetes_secret" "gateway_tls_secret" {
  metadata {
    name      = "gke-auth-sandbox-certificate"
    namespace = "default"
  }
  type = "kubernetes.io/tls"
  data = {
    "tls.key" = tls_private_key.gateway_cert_key.private_key_pem
    "tls.crt" = tls_self_signed_cert.gateway_cert.cert_pem
  }
}

resource "kubernetes_secret" "iap_oauth_secret" {
  metadata {
    name      = "auth-sbx-expressapi-iap-oauth-secret"
    namespace = "default"
  }
  data = {
    client_secret = google_iap_client.oauth_client.secret
  }
}

resource "kubernetes_config_map" "iap_config" {
  metadata {
    name      = "auth-sbx-expressapi-iap-config"
    namespace = "default"
  }
  data = {
    client_id = google_iap_client.oauth_client.client_id
  }
}

resource "kubernetes_config_map" "expressapi_config" {
  metadata {
    name      = "auth-sbx-expressapi-auth-config"
    namespace = "default"
  }
  data = {
    IAP_EXPECTED_AUDIENCE = var.iap_backend_numeric_id == "PENDING" ? "PENDING_BOOTSTRAP" : "/projects/${data.google_project.current.number}/global/backendServices/${var.iap_backend_numeric_id}"
  }
}

resource "kubernetes_manifest" "gke_gateway" {
  manifest = {
    apiVersion = "gateway.networking.k8s.io/v1"
    kind       = "Gateway"
    metadata = {
      name      = "auth-sbx-external-http-gateway"
      namespace = "default"
    }
    spec = {
      gatewayClassName = "gke-l7-global-external-managed"
      addresses = [
        {
          type  = "NamedAddress"
          value = data.terraform_remote_state.platform.outputs.gateway_static_ip_name
        }
      ]
      listeners = [
        {
          name     = "https"
          protocol = "HTTPS"
          port     = 443
          hostname = "api.${data.terraform_remote_state.platform.outputs.gateway_static_ip}.nip.io"
          tls = {
            mode = "Terminate"
            certificateRefs = [
              {
                group = ""
                kind  = "Secret"
                name  = kubernetes_secret.gateway_tls_secret.metadata[0].name
              }
            ]
          }
        }
      ]
    }
  }
}

resource "kubernetes_manifest" "expressapi_iap_policy" {
  manifest = {
    apiVersion = "networking.gke.io/v1"
    kind       = "GCPBackendPolicy"
    metadata = {
      name      = "auth-sbx-expressapi-iap-policy"
      namespace = "default"
    }
    spec = {
      targetRef = {
        group = ""
        kind  = "Service"
        name  = "auth-sbx-expressapi-service"
      }
      default = {
        iap = {
          enabled            = true
          clientID           = google_iap_client.oauth_client.client_id
          oauth2ClientSecret = {
            name = "auth-sbx-expressapi-iap-oauth-secret"
          }
        }
      }
    }
  }
}

resource "kubernetes_manifest" "http_route" {
  manifest = {
    apiVersion = "gateway.networking.k8s.io/v1"
    kind       = "HTTPRoute"
    metadata = {
      name      = "auth-sbx-expressapi-route"
      namespace = "default"
    }
    spec = {
      parentRefs = [
        {
          # This MUST match the metadata.name of your Gateway resource exactly:
          name = "auth-sbx-external-http-gateway"
        }
      ]
      rules = [
        {
          matches = [{ path = { type = "PathPrefix", value = "/" } }]
          backendRefs = [
            {
              name = "auth-sbx-expressapi-service"
              port = 80
            }
          ]
        }
      ]
    }
  }
}

resource "kubernetes_manifest" "expressapi_service" {
  field_manager {
    force_conflicts = true
  }
  manifest = {
    apiVersion = "v1"
    kind       = "Service"
    metadata = {
      name      = "auth-sbx-expressapi-service"
      namespace = "default"
    }
    spec = {
      type = "ClusterIP"
      selector = {
        app = "auth-sbx-expressapi"
      }
      ports = [
        {
          port       = 80
          targetPort = 8080
          protocol   = "TCP"
        }
      ]
    }
  }
}

resource "kubernetes_manifest" "expressapi_deployment" {
  manifest = {
    apiVersion = "apps/v1"
    kind       = "Deployment"
    metadata = {
      name      = "auth-sbx-expressapi-deployment"
      namespace = "default"
    }
    spec = {
      replicas = 1
      selector = {
        matchLabels = {
          app = "auth-sbx-expressapi"
        }
      }
      template = {
        metadata = {
          labels = {
            app = "auth-sbx-expressapi"
          }
        }
        spec = {
          containers = [
            {
              name  = "expressapi-app"
              image = "us-central1-docker.pkg.dev/gke-auth-sbx-internal-express/gke-auth-sandbox-expressapi-repo/expressapi-auth-sandbox-app:v1"
              ports = [
                {
                  containerPort = 8080
                }
              ]
              env = [
                {
                  name  = "PORT"
                  value = "8080"
                }
              ]
              envFrom = [
                {
                  configMapRef = {
                    name = "auth-sbx-expressapi-auth-config"
                  }
                }
              ]
            }
          ]
        }
      }
    }
  }
}