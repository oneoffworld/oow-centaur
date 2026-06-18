output "cluster_name" {
  value       = google_container_cluster.centaur.name
  description = "GKE cluster name."
}

output "cluster_location" {
  value       = google_container_cluster.centaur.location
  description = "GKE cluster location (zone)."
}

output "get_credentials_command" {
  value       = "gcloud container clusters get-credentials ${google_container_cluster.centaur.name} --zone ${google_container_cluster.centaur.location} --project ${var.project_id}"
  description = "Run this to point kubectl at the new cluster (requires gcloud auth login)."
}

output "cluster_endpoint" {
  value       = "https://${google_container_cluster.centaur.endpoint}"
  description = "GKE API server endpoint."
  sensitive   = true
}

output "cluster_ca_certificate" {
  value       = google_container_cluster.centaur.master_auth[0].cluster_ca_certificate
  description = "Base64 cluster CA certificate."
  sensitive   = true
}
