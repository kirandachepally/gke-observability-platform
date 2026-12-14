terraform {
  required_version = ">= 1.5.0"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 6.0"
    }
  }
}

variable "project_id" {
  type = string
}
variable "domain" {
  type    = string
  default = ""
}
variable "enable_cloud_armor" {
  type        = bool
  default     = false
  description = "Enable after SECURITY_POLICIES quota is granted; the assessment project has quota zero."
}

provider "google" {
  project = var.project_id
  region  = "us-central1"
}

locals {
  zones = toset(["us-central1-a", "us-east1-b"])
  applications = {
    a = "observability-app-a"
    b = "observability-app-b"
  }
  endpoints = {
    for pair in setproduct(keys(local.applications), local.zones) :
    "${pair[0]}-${pair[1]}" => { app = pair[0], zone = pair[1] }
  }
}

data "google_compute_network_endpoint_group" "apps" {
  for_each = local.endpoints
  name     = local.applications[each.value.app]
  zone     = each.value.zone
}

resource "google_compute_global_address" "application" {
  name = "gke-platform-global"
}

resource "google_compute_health_check" "application" {
  name                = "gke-platform-http"
  check_interval_sec  = 5
  timeout_sec         = 5
  healthy_threshold   = 2
  unhealthy_threshold = 2
  http_health_check {
    port         = 80
    request_path = "/healthz"
  }
}

resource "google_compute_security_policy" "application" {
  count = var.enable_cloud_armor ? 1 : 0
  name  = "gke-platform-waf"
  rule {
    priority = 1000
    action   = "deny(403)"
    match {
      expr {
        expression = "evaluatePreconfiguredWaf('sqli-v33-stable')"
      }
    }
    description = "SQL injection inspection"
  }
  rule {
    priority = 2147483647
    action   = "allow"
    match {
      versioned_expr = "SRC_IPS_V1"
      config {
        src_ip_ranges = ["*"]
      }
    }
  }
}

resource "google_compute_backend_service" "application" {
  for_each              = local.applications
  name                  = "gke-platform-app-${each.key}"
  protocol              = "HTTP"
  port_name             = "http"
  load_balancing_scheme = "EXTERNAL_MANAGED"
  health_checks         = [google_compute_health_check.application.id]
  security_policy       = var.enable_cloud_armor ? google_compute_security_policy.application[0].id : null
  log_config {
    enable      = true
    sample_rate = 1
  }
  dynamic "backend" {
    for_each = local.zones
    content {
      group                 = data.google_compute_network_endpoint_group.apps["${each.key}-${backend.value}"].id
      balancing_mode        = "RATE"
      max_rate_per_endpoint = 100
    }
  }
}

resource "google_compute_url_map" "application" {
  name            = "gke-platform"
  default_service = google_compute_backend_service.application["a"].id
  host_rule {
    hosts        = ["*"]
    path_matcher = "applications"
  }
  path_matcher {
    name            = "applications"
    default_service = google_compute_backend_service.application["a"].id
    path_rule {
      paths   = ["/app-b", "/app-b/*"]
      service = google_compute_backend_service.application["b"].id
    }
  }
}

resource "google_compute_target_http_proxy" "application" {
  name    = "gke-platform-http"
  url_map = google_compute_url_map.application.id
}

resource "google_compute_global_forwarding_rule" "http" {
  name                  = "gke-platform-http"
  ip_address            = google_compute_global_address.application.id
  port_range            = "80"
  target                = google_compute_target_http_proxy.application.id
  load_balancing_scheme = "EXTERNAL_MANAGED"
}

resource "google_compute_managed_ssl_certificate" "application" {
  count = var.domain == "" ? 0 : 1
  name  = "gke-platform-tls"
  managed {
    domains = [var.domain]
  }
}

resource "google_compute_target_https_proxy" "application" {
  count            = var.domain == "" ? 0 : 1
  name             = "gke-platform-https"
  url_map          = google_compute_url_map.application.id
  ssl_certificates = [google_compute_managed_ssl_certificate.application[0].id]
}

resource "google_compute_global_forwarding_rule" "https" {
  count                 = var.domain == "" ? 0 : 1
  name                  = "gke-platform-https"
  ip_address            = google_compute_global_address.application.id
  port_range            = "443"
  target                = google_compute_target_https_proxy.application[0].id
  load_balancing_scheme = "EXTERNAL_MANAGED"
}

output "global_ip" {
  value = google_compute_global_address.application.address
}
