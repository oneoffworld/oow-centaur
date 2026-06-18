variable "project_id" {
  type        = string
  description = "Existing GCP project ID to deploy Centaur into."
}

variable "region" {
  type        = string
  description = "GCP region for the cluster and node pool."
  default     = "us-central1"
}

variable "zone" {
  type        = string
  description = "Zone for the (zonal) GKE cluster. Zonal keeps spike cost down vs regional."
  default     = "us-central1-a"
}

variable "cluster_name" {
  type        = string
  description = "Name of the GKE cluster."
  default     = "centaur"
}

variable "machine_type" {
  type        = string
  description = "Node machine type. Centaur's agent image is multi-GB and pulls onto each node."
  default     = "e2-standard-4"
}

variable "node_count" {
  type        = number
  description = "Number of nodes in the node pool."
  default     = 2
}

variable "node_disk_gb" {
  type        = number
  description = "Boot disk size per node (GB). Large to accommodate the multi-GB centaur-agent image."
  default     = 100
}
