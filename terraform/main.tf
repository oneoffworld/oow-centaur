# Enable the GCP APIs the cluster needs. disable_on_destroy=false so tearing down
# the cluster doesn't disable APIs that other things in this shared project use.
locals {
  required_apis = [
    "container.googleapis.com",
    "compute.googleapis.com",
    "iam.googleapis.com",
    "logging.googleapis.com",
    "monitoring.googleapis.com",
  ]
}

resource "google_project_service" "apis" {
  for_each           = toset(local.required_apis)
  project            = var.project_id
  service            = each.value
  disable_on_destroy = false
}

# Dedicated VPC + subnet (isolation-by-convention: we never touch the default network).
resource "google_compute_network" "centaur" {
  name                    = "centaur-vpc"
  auto_create_subnetworks = false
  depends_on              = [google_project_service.apis]
}

resource "google_compute_subnetwork" "centaur" {
  name          = "centaur-subnet"
  ip_cidr_range = "10.10.0.0/20"
  region        = var.region
  network       = google_compute_network.centaur.id

  # Secondary ranges for VPC-native (alias IP) pods/services.
  secondary_ip_range {
    range_name    = "pods"
    ip_cidr_range = "10.20.0.0/16"
  }
  secondary_ip_range {
    range_name    = "services"
    ip_cidr_range = "10.30.0.0/20"
  }
}

# GKE Standard (NOT Autopilot): the chart's repoCache uses a hostPath volume
# (/var/lib/centaur/repos) which Autopilot disallows.
resource "google_container_cluster" "centaur" {
  name     = var.cluster_name
  location = var.zone

  # Manage the node pool separately; remove the default one.
  remove_default_node_pool = true
  initial_node_count       = 1

  network    = google_compute_network.centaur.id
  subnetwork = google_compute_subnetwork.centaur.id

  ip_allocation_policy {
    cluster_secondary_range_name  = "pods"
    services_secondary_range_name = "services"
  }

  # Workload Identity: lets workloads use GCP IAM without node SA keys.
  workload_identity_config {
    workload_pool = "${var.project_id}.svc.id.goog"
  }

  release_channel {
    channel = "REGULAR"
  }

  deletion_protection = false

  resource_labels = {
    app = "centaur"
  }

  depends_on = [google_project_service.apis]
}

resource "google_service_account" "nodes" {
  account_id   = "centaur-gke-nodes"
  display_name = "Centaur GKE node service account"
  depends_on   = [google_project_service.apis]
}

# Minimal roles for nodes to write logs/metrics and pull from Artifact Registry
# (harmless even though the spike pulls images from public ghcr).
resource "google_project_iam_member" "nodes" {
  for_each = toset([
    "roles/logging.logWriter",
    "roles/monitoring.metricWriter",
    "roles/monitoring.viewer",
    "roles/artifactregistry.reader",
  ])
  project = var.project_id
  role    = each.value
  member  = "serviceAccount:${google_service_account.nodes.email}"
}

resource "google_container_node_pool" "primary" {
  name       = "centaur-primary"
  location   = var.zone
  cluster    = google_container_cluster.centaur.name
  node_count = var.node_count

  node_config {
    machine_type    = var.machine_type
    disk_size_gb    = var.node_disk_gb
    disk_type       = "pd-balanced"
    service_account = google_service_account.nodes.email
    oauth_scopes    = ["https://www.googleapis.com/auth/cloud-platform"]

    labels = {
      app = "centaur"
    }

    workload_metadata_config {
      mode = "GKE_METADATA"
    }
  }

  management {
    auto_repair  = true
    auto_upgrade = true
  }
}
