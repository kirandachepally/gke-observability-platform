# Logging exports

The historic `gke-logs-to-bigquery` container sink and
`gke_observability_logs` dataset are preserved, not replaced.

Terraform manages two additional partitioned exports:

- `gke-application-logs` -> `gke_application_logs`: request records from the two
  applications in `observability-lab`, including both cluster names.
- `gke-platform-system-logs` -> `gke_platform_system_logs`: cluster, node and
  HTTP load-balancer logs.

Writer identities receive dataset-scoped `roles/bigquery.dataEditor`. Grafana
receives dataset-scoped Viewer plus project Job User. New datasets expire tables
after seven days. Inspect the Cloud Logging export-error metrics if ingestion
stops; a created sink is not proof of exported data.

The application table is `stdout`, partitioned rather than date-suffixed. All
sample queries bound timestamps. The schema and sanitized results are included
in `docs/evidence/`. HTTP status is `jsonPayload.http_status`, not the conflicting
historic `jsonPayload.status` field.
