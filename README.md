<img width="1004" height="658" alt="image" src="https://github.com/user-attachments/assets/0e1efcb6-69d1-4022-b834-db00e437b51c" /># GKE Observability Platform

Two GKE Standard clusters, two replicated web applications, global HTTP routing,
Prometheus/Grafana, Cloud Logging and BigQuery in project
`compact-buckeye-517109-u1`.

<img width="1004" height="658" alt="image" src="https://github.com/user-attachments/assets/1631d025-fbb4-4c1b-afe4-edc3e8ddcb8a" />



## Assessment endpoints

- Application A: http://34.36.165.103/app-a
- Application B: http://34.36.165.103/app-b
- Grafana: http://35.222.169.126/d/gke-platform-assessment
- Original Nginx endpoint, preserved: http://173.255.118.188

These are billable lab resources, not production endpoints. HTTPS awaits a
domain under your control. Cloud Armor is configurable but disabled because the
project's `SECURITY_POLICIES` quota is zero.

## Documentation and evidence

- [Project report](docs/PROJECT-REPORT.md): architecture, decisions, assessment
  coverage, verification and explicit exceptions.
- [Assessment report (Word)](docs/GKE_Observability_Assessment_Report.docx) and
  [PDF copy](docs/GKE_Observability_Assessment_Report.pdf): the complete,
  submission-ready report with screenshots.
- [Setup](docs/SETUP.md) and [operations](docs/OPERATIONS.md).
- [Architecture diagram](docs/ARCHITECTURE.md).
- [Runtime verification results](docs/evidence/).
- [Google Cloud Console screenshots](docs/screenshots/console/): clusters,
  workloads, load balancer, trace, profiler, error reporting, BigQuery, log
  router, uptime checks, registry, secrets and VPC (captured 13 December 2026).
- [Dashboard export](grafana/dashboards/gke-observability-dashboard.json).
- [Nine BigQuery queries](bigquery/queries/).
- [Terraform and state instructions](terraform/README.md).

The Word report's final appendix keeps the original single-cluster build
screenshots (8 December 2026); the report body describes the current
two-cluster architecture.

## Components

| Component | Location |
|---|---|
| Storefront and catalog source, tests and Cloud Build | `apps/web/` |
| Primary manifests and secondary overlay | `kubernetes/` |
| VPC, clusters, NAT, IAM, logging and image registry | `terraform/` |
| Cross-cluster NEG load balancing, optional TLS/WAF, uptime | `terraform/edge/` |
| Deployment, dashboard publication and verification | `scripts/` |

Use explicit project IDs and Kubernetes contexts. Never apply the Terraform to
an existing environment without its remote state and a reviewed plan. Do not
reinstall or upgrade the existing monitoring release with fresh-install values.
Never commit credentials, Terraform state or secret values.
