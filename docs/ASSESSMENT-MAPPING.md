# Assessment mapping

## Required submission artifacts

| Requirement | Evidence | State |
|---|---|---|
| Working clusters and accessible endpoint | [Runtime checks](evidence/platform-verification.json); http://34.36.165.103/app-a and /app-b | Verified |
| Grafana screenshot or export | [Eight-panel JSON export](../grafana/dashboards/gke-observability-dashboard.json), [18 query checks](evidence/dashboard-verification.json) | Delivered and queried |
| BigQuery examples demonstrating analysis | [Nine SQL examples](../bigquery/queries/), [actual schema](evidence/application-log-schema.json), runtime results | Verified |
| Issue encountered and resolved | [Exporter tag/parser root cause and other scenarios](OPERATIONS.md) | Documented from actual investigation |

## Architecture coverage

| Area | Implemented | Limitation or substitution |
|---|---|---|
| Project/governance | Existing project; scoped application/build/Grafana identities | Project/folder and organization groups not created |
| Network | Custom VPC, per-cluster alias-IP subnet, secondary private nodes/NAT, private Prometheus | Primary nodes public; no custom DNS/ops subnet/full flow logging |
| GKE | Two Standard clusters in different regions; node autoscaling | Both clusters zonal, not multi-zone regional |
| Applications | Independent storefront/catalog, two replicas each per cluster, probes, HPA/PDB, ConfigMaps | Stateless; no database required |
| Global routing | Global IP, per-app routing, healthy zonal NEGs, controlled drain verified | Direct NEGs instead of Fleet MCI/MCS; no owned-domain HTTPS |
| Required Grafana panels | BigQuery 5xx rate, restart counts, p50/p95/p99 latency, CPU/memory | Self-hosted Grafana, not Grafana Cloud |
| Logging | Application and system sinks, partitioned BigQuery requests, control-plane logs | Not complete VPC/firewall/SIEM coverage |
| Trace/profiling/errors | [Stored linked traces, WALL/HEAP profiles, controlled exception](evidence/telemetry-verification.json) | No separate CPU-profile type claimed |
| Resilience | Cross-region routing, replicated apps, PDBs, [capacity-drain proof](evidence/failover-verification.json) | Not a destructive region-outage or stateful-recovery test |
| Security | Workload Identity, scoped secret access, immutable images, private monitoring | WAF quota zero; no Binary Authorization or mesh/mTLS |
| Backups | Versioned protected Terraform state; original Grafana PVC preserved | No GKE Backup, database PITR or disk-restore drill |
| IaC | Managed/adopted foundation and edge, protected remote state, declarative manifests | Project/bootstrap/Helm/Kubernetes deployment are separate steps |
| Documentation | [Report](PROJECT-REPORT.md), [diagram](ARCHITECTURE.md), [setup](SETUP.md), [operations](OPERATIONS.md), updated Word report | All exceptions stated explicitly |

The core assessment deliverables are complete. The broader enterprise reference
architecture is substantially implemented but is not represented as 100% complete.
