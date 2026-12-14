resource "google_artifact_registry_repository" "application" {
  repository_id = "gke-platform"
  location      = var.region
  format        = "DOCKER"
  docker_config {
    immutable_tags = true
  }
}

data "google_project" "current" {
  project_id = var.project_id
}

resource "google_service_account" "builder" {
  account_id   = "gke-platform-build"
  display_name = "Application image builder"
}

resource "google_artifact_registry_repository_iam_member" "builder" {
  repository = google_artifact_registry_repository.application.name
  location   = var.region
  role       = "roles/artifactregistry.writer"
  member     = "serviceAccount:${google_service_account.builder.email}"
}

resource "google_artifact_registry_repository_iam_member" "primary_nodes" {
  repository = google_artifact_registry_repository.application.name
  location   = var.region
  role       = "roles/artifactregistry.reader"
  member     = "serviceAccount:${data.google_project.current.number}-compute@developer.gserviceaccount.com"
}

resource "google_storage_bucket_iam_member" "build_sources" {
  bucket = "${var.project_id}_cloudbuild"
  role   = "roles/storage.admin"
  member = "serviceAccount:${google_service_account.builder.email}"
}

resource "google_project_iam_member" "build_logs" {
  project = var.project_id
  role    = "roles/logging.logWriter"
  member  = "serviceAccount:${google_service_account.builder.email}"
}

resource "google_service_account" "application" {
  account_id   = "gke-platform-apps"
  display_name = "Application telemetry and diagnostic secret access"
}

resource "google_project_iam_member" "application" {
  for_each = toset(["roles/cloudtrace.agent", "roles/cloudprofiler.agent", "roles/errorreporting.writer"])
  project  = var.project_id
  role     = each.value
  member   = "serviceAccount:${google_service_account.application.email}"
}

resource "google_service_account_iam_member" "application" {
  service_account_id = google_service_account.application.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "serviceAccount:${var.project_id}.svc.id.goog[observability-lab/web-apps]"
}

resource "google_secret_manager_secret" "diagnostic" {
  secret_id = "gke-assessment-diagnostic-key"
  replication {
    auto {}
  }
}

resource "google_secret_manager_secret_iam_member" "application" {
  secret_id = google_secret_manager_secret.diagnostic.id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.application.email}"
}
