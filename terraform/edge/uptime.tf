resource "google_monitoring_uptime_check_config" "application" {
  for_each     = local.applications
  display_name = "GKE application ${each.key} global endpoint"
  timeout      = "10s"
  period       = "60s"
  monitored_resource {
    type = "uptime_url"
    labels = {
      project_id = var.project_id
      host       = var.domain == "" ? google_compute_global_address.application.address : var.domain
    }
  }
  http_check {
    path           = "/app-${each.key}"
    port           = var.domain == "" ? 80 : 443
    use_ssl        = var.domain != ""
    validate_ssl   = var.domain != ""
    request_method = "GET"
  }
  content_matchers {
    content = each.key == "a" ? "Application A" : "app-b"
    matcher = "CONTAINS_STRING"
  }
  depends_on = [google_compute_global_forwarding_rule.http]
}
