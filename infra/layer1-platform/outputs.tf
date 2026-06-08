output "project_id" {
  value = var.project_id
}

output "region" {
  value = var.region
}

output "gateway_static_ip" {
  value = google_compute_global_address.gateway_ip.address
}

output "gateway_static_ip_name" {
  value = google_compute_global_address.gateway_ip.name
}

output "cluster_endpoint" {
  value = google_container_cluster.primary.endpoint
}

output "cluster_ca_certificate" {
  value = google_container_cluster.primary.master_auth[0].cluster_ca_certificate
}

output "expressapi_m2m_service_account_email" {
  value = google_service_account.express_m2m.email
}