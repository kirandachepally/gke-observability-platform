provider "google" {
  project = var.project_id
  region  = var.region
  zone    = var.zone
}

resource "google_compute_network" "platform" {
  name                    = "gke-observability-vpc"
  auto_create_subnetworks = false
  lifecycle {
    prevent_destroy = true
  }
}

resource "google_compute_subnetwork" "primary" {
  name                     = "gke-primary-subnet"
  region                   = var.region
  network                  = google_compute_network.platform.id
  ip_cidr_range            = "10.10.0.0/20"
  private_ip_google_access = true
  secondary_ip_range {
    range_name    = "gke-primary-pods"
    ip_cidr_range = "10.20.0.0/16"
  }
  secondary_ip_range {
    range_name    = "gke-primary-services"
    ip_cidr_range = "10.30.0.0/20"
  }
  lifecycle {
    prevent_destroy = true
  }
}

resource "google_container_cluster" "observability" {
  name                     = var.cluster_name
  location                 = var.zone
  deletion_protection      = true
  network                  = google_compute_network.platform.id
  subnetwork               = google_compute_subnetwork.primary.id
  initial_node_count       = 3
  remove_default_node_pool = true
  ip_allocation_policy {
    cluster_secondary_range_name  = "gke-primary-pods"
    services_secondary_range_name = "gke-primary-services"
  }
  workload_identity_config {
    workload_pool = "${var.project_id}.svc.id.goog"
  }
  release_channel {
    channel = "REGULAR"
  }
  logging_config {
    enable_components = ["SYSTEM_COMPONENTS", "WORKLOADS", "APISERVER", "CONTROLLER_MANAGER", "SCHEDULER"]
  }
  lifecycle {
    prevent_destroy = true
    # Existing node pools and monitoring settings are adopted without rolling nodes.
    ignore_changes = [initial_node_count, remove_default_node_pool, node_config, monitoring_config, dns_config]
  }

}

resource "google_container_node_pool" "primary" {
  name       = "gke-observability-pool"
  cluster    = google_container_cluster.observability.name
  location   = var.zone
  node_count = 3
  autoscaling {
    min_node_count = 3
    max_node_count = 4
  }
  node_config {
    machine_type = "e2-medium"
    disk_type    = "pd-standard"
    disk_size_gb = 30
    oauth_scopes = [
      "https://www.googleapis.com/auth/devstorage.read_only",
      "https://www.googleapis.com/auth/logging.write",
      "https://www.googleapis.com/auth/monitoring",
      "https://www.googleapis.com/auth/service.management.readonly",
      "https://www.googleapis.com/auth/servicecontrol",
      "https://www.googleapis.com/auth/trace.append"
    ]
    workload_metadata_config {
      mode = "GKE_METADATA"
    }
  }
  management {
    auto_repair  = true
    auto_upgrade = true
  }
  lifecycle {
    prevent_destroy = true
    ignore_changes  = [node_config, initial_node_count, node_count, placement_policy, queued_provisioning]
  }
}

resource "google_storage_bucket" "state" {
  name                        = "gke-platform-state-${var.project_id}"
  location                    = "US"
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  versioning {
    enabled = true
  }
  lifecycle {
    prevent_destroy = true
  }
}
resource "google_compute_subnetwork" "secondary" {
  name                     = "gke-east-subnet"
  region                   = var.secondary_region
  network                  = google_compute_network.platform.id
  ip_cidr_range            = "10.12.0.0/20"
  private_ip_google_access = true
  secondary_ip_range {
    range_name    = "gke-east-pods"
    ip_cidr_range = "10.22.0.0/16"
  }
  secondary_ip_range {
    range_name    = "gke-east-services"
    ip_cidr_range = "10.32.0.0/20"
  }
}

resource "google_compute_router" "secondary" {
  name    = "gke-east-router"
  region  = var.secondary_region
  network = google_compute_network.platform.id
}

resource "google_compute_router_nat" "secondary" {
  name                               = "gke-east-nat"
  router                             = google_compute_router.secondary.name
  region                             = var.secondary_region
  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "LIST_OF_SUBNETWORKS"
  subnetwork {
    name                    = google_compute_subnetwork.secondary.id
    source_ip_ranges_to_nat = ["ALL_IP_RANGES"]
  }
}

resource "google_service_account" "nodes" {
  account_id   = "gke-platform-nodes"
  display_name = "GKE secondary nodes"
}

resource "google_project_iam_member" "nodes" {
  for_each = toset(["roles/logging.logWriter", "roles/monitoring.metricWriter", "roles/monitoring.viewer", "roles/artifactregistry.reader"])
  project  = var.project_id
  role     = each.value
  member   = "serviceAccount:${google_service_account.nodes.email}"
}

resource "google_container_cluster" "secondary" {
  name                     = "gke-observability-secondary"
  location                 = var.secondary_zone
  network                  = google_compute_network.platform.id
  subnetwork               = google_compute_subnetwork.secondary.id
  deletion_protection      = true
  remove_default_node_pool = true
  initial_node_count       = 1
  ip_allocation_policy {
    cluster_secondary_range_name  = "gke-east-pods"
    services_secondary_range_name = "gke-east-services"
  }
  private_cluster_config {
    enable_private_nodes    = true
    enable_private_endpoint = false
    master_ipv4_cidr_block  = "172.20.0.0/28"
  }
  workload_identity_config {
    workload_pool = "${var.project_id}.svc.id.goog"
  }
  release_channel {
    channel = "REGULAR"
  }
  logging_config {
    enable_components = ["SYSTEM_COMPONENTS", "WORKLOADS", "APISERVER", "CONTROLLER_MANAGER", "SCHEDULER"]
  }
  monitoring_config {
    enable_components = ["SYSTEM_COMPONENTS"]
    managed_prometheus {
      enabled = true
    }
  }
  depends_on = [google_compute_router_nat.secondary, google_project_iam_member.nodes]
}

resource "google_container_node_pool" "secondary" {
  name       = "web-pool"
  cluster    = google_container_cluster.secondary.name
  location   = var.secondary_zone
  node_count = 3
  autoscaling {
    min_node_count = 3
    max_node_count = 4
  }
  management {
    auto_repair  = true
    auto_upgrade = true
  }
  node_config {
    machine_type    = "e2-medium"
    disk_type       = "pd-standard"
    disk_size_gb    = 30
    service_account = google_service_account.nodes.email
    oauth_scopes    = ["https://www.googleapis.com/auth/cloud-platform"]
    workload_metadata_config {
      mode = "GKE_METADATA"
    }
    shielded_instance_config {
      enable_secure_boot          = true
      enable_integrity_monitoring = true
    }
  }
  lifecycle {
    ignore_changes = [node_count]
  }
}

resource "google_compute_address" "secondary_prometheus" {
  name         = "gke-east-prometheus"
  region       = var.secondary_region
  subnetwork   = google_compute_subnetwork.secondary.id
  address_type = "INTERNAL"
  address      = "10.12.0.10"
}

resource "google_compute_firewall" "health_checks" {
  name               = "gke-platform-lb-health"
  network            = google_compute_network.platform.name
  source_ranges      = ["130.211.0.0/22", "35.191.0.0/16"]
  destination_ranges = ["10.20.0.0/16", "10.22.0.0/16"]
  allow {
    protocol = "tcp"
    ports    = ["80"]
  }
  log_config {
    metadata = "EXCLUDE_ALL_METADATA"
  }
}

resource "google_compute_firewall" "monitoring" {
  name               = "gke-platform-internal-monitoring"
  network            = google_compute_network.platform.name
  source_ranges      = ["10.10.0.0/20", "10.20.0.0/16"]
  destination_ranges = ["10.12.0.0/20", "10.22.0.0/16"]
  allow {
    protocol = "tcp"
    ports    = ["9090"]
  }
}
