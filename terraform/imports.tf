import {
  to = google_compute_network.platform
  id = "projects/${var.project_id}/global/networks/gke-observability-vpc"
}
import {
  to = google_compute_subnetwork.primary
  id = "projects/${var.project_id}/regions/${var.region}/subnetworks/gke-primary-subnet"
}
import {
  to = google_container_cluster.observability
  id = "projects/${var.project_id}/locations/${var.zone}/clusters/${var.cluster_name}"
}
import {
  to = google_container_node_pool.primary
  id = "projects/${var.project_id}/locations/${var.zone}/clusters/${var.cluster_name}/nodePools/gke-observability-pool"
}
