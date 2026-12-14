output "cluster_name" { value = google_container_cluster.observability.name }
output "cluster_location" { value = google_container_cluster.observability.location }
output "secondary_cluster_name" { value = google_container_cluster.secondary.name }
output "secondary_cluster_location" { value = google_container_cluster.secondary.location }
output "secondary_prometheus_ip" { value = google_compute_address.secondary_prometheus.address }
