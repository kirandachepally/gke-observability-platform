# Implementation status - verified 10 December 2026

## Delivered and verified

- Two GKE Standard zonal clusters in separate regions; three Ready nodes each.
- Two independent instrumented web apps, replicated in both clusters, with
  probes, resource limits, PDBs, active CPU HPAs and node-pool autoscaling.
- Bounded CPU scale test: primary app-b HPA desired four replicas; three
  available at the saved observation, above the two-replica minimum.
- Global HTTP load balancer using standalone NEGs; both routes HTTP 200.
- Controlled primary-capacity drain: three secondary responses per app and
  primary capacities restored.
- Per-pod request counters and histograms; p50/p95/p99 latency is no longer
  pending. The missing syslog-tag subscription and parser mismatch were fixed.
- Eight-panel Grafana export; 18 datasource queries validated, including
  BigQuery errors, restarts, latency, CPU and memory.
- Application/system BigQuery sinks; actual application schema captured;
  all nine SQL examples return data, covering both apps in both clusters.
- Stored parent-linked A-to-B traces in both clusters, WALL/HEAP profiles for
  both apps in both zones, and a controlled Error Reporting exception.
- Workload Identity, secret-scoped Secret Manager access, dedicated build
  identity, immutable image and tested Cloud Build.
- Global uptime checks and local healthy synthetic canaries.
- Existing primary resources/PVC/logging retained; adopted Terraform resources
  protected; both remote states versioned in GCS; both live plans show no drift.

## Conditional or not implemented

- Domain ownership/DNS/TLS pending; live endpoint is HTTP.
- Cloud Armor configurable but disabled: SECURITY_POLICIES quota is zero.
- Fleet MCI/MCS replaced by explicit cross-cluster NEG routing, not installed.
- No invented organization/folder/IAM-group landing zone.
- No service mesh, Binary Authorization, managed database/PITR, GKE Backup,
  complete network flow logging or tested Grafana disk restore.
- Primary nodes remain public; clusters are zonal rather than multi-zone.
- Helm/Kubernetes and prerequisite bootstrap steps are separate from Terraform.

See the [full report](PROJECT-REPORT.md), [assessment mapping](ASSESSMENT-MAPPING.md)
and [timestamped evidence](evidence/) for scope and proof. This supersedes the
original single-cluster status, which is retained only in the Word baseline.
