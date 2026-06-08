resource "google_project_service" "services" {
  for_each = toset([
    "container.googleapis.com",
    "iap.googleapis.com",
    "compute.googleapis.com"
  ])
  service            = each.key
  disable_on_destroy = false
}

resource "google_compute_network" "vpc" {
  name                    = "gke-auth-sbx-vpc"
  auto_create_subnetworks = false
  depends_on              = [google_project_service.services]
}

resource "google_compute_subnetwork" "subnet" {
  name          = "gke-auth-sbx-subnet"
  ip_cidr_range = "10.0.0.0/16"
  region        = var.region
  network       = google_compute_network.vpc.id
}

resource "google_compute_global_address" "gateway_ip" {
  name         = "auth-sbx-gateway-static-ip"
  address_type = "EXTERNAL"
  ip_version   = "IPV4"
  project      = var.project_id
  depends_on = [google_project_service.services]
}

resource "google_container_cluster" "primary" {
  name             = "gke-auth-sbx-expressapi-cluster"
  location         = var.region
  network          = google_compute_network.vpc.id
  subnetwork       = google_compute_subnetwork.subnet.id
  enable_autopilot = true

  deletion_protection = false

  release_channel {
    channel = "REGULAR"
  }

  gateway_api_config {
    channel = "CHANNEL_STANDARD"
  }
}

resource "google_service_account" "express_m2m" {
  account_id   = "gke-auth-sandbox-express-m2m"
  display_name = "GKE Auth Sandbox express API M2M Invoker"
  project      = var.project_id
}