# GKE Multi-Cluster Observability Platform

Two private GKE clusters running two stateless web apps behind HTTPS load balancers, with centralized logs in BigQuery, Prometheus metrics, and a Grafana dashboard. All infrastructure is managed with Terraform.

## Features

- Two GKE Standard clusters (`gke-observe-primary`, `gke-observe-secondary`) built from one Terraform `for_each`
- Two apps with 2+ pods per cluster, autoscaling (HPA 2-5 at 60% CPU), PodDisruptionBudgets, and zero-downtime rollouts
- Public HTTPS through GCE Ingress with container-native NEGs and Google-managed certificates
- Logs exported to BigQuery by two sinks (application logs and GKE cluster logs)
- Grafana dashboard with 6 panels from BigQuery and two Prometheus data sources
- Cloud Trace, Cloud Profiler, Error Reporting, Managed Prometheus, and uptime checks
- Security by default: private nodes, Workload Identity, Binary Authorization, NetworkPolicy, no service-account keys

## Architecture

```mermaid
flowchart TB
  user[Customer] --> lb[Global external Application Load Balancer]
  lb -->|/app-a and default| ba[Application A backend service]
  lb -->|/app-b| bb[Application B backend service]
  subgraph primary["Primary: us-central1-a"]
    a1[Storefront: 2-4 pods]
    b1[Catalog: 2-4 pods]
    a1 -->|Traced HTTP| b1
    p1[Prometheus]
    g[Grafana with existing persistent disk]
    a1 --> p1
    b1 --> p1
    p1 --> g
  end
  subgraph secondary["Secondary: us-east1-b, private nodes"]
    a2[Storefront: 2-4 pods]
    b2[Catalog: 2-4 pods]
    a2 -->|Traced HTTP| b2
    p2[Prometheus with private internal load balancer]
    a2 --> p2
    b2 --> p2
    nat[Cloud NAT for internet egress]
  end
  ba -->|Zonal NEGs and health checks| a1
  ba -->|Zonal NEGs and health checks| a2
  bb -->|Zonal NEGs and health checks| b1
  bb -->|Zonal NEGs and health checks| b2
  p2 -->|Private cross-region connection| g
  primary --> logs[Cloud Logging]
  secondary --> logs
  logs --> appBQ[Partitioned BigQuery application logs]
  logs --> sysBQ[System and load balancer log dataset]
  appBQ --> g
  apps[Node.js applications] --> trace[OpenTelemetry to Cloud Trace]
  apps --> profiler[Cloud Profiler]
  apps --> errors[Error Reporting]
  apps -->|Workload Identity| secrets[Secret Manager]
```

Request path: **Client → Google global load balancer → NEG → pod**. `/api/quote` goes to `checkout`; everything else goes to `storefront`. Each pod writes a JSON request log (to Cloud Logging, then BigQuery) and exposes Prometheus metrics.

| App | Endpoint | Replicas per cluster |
|---|---|---|
| `storefront` | `GET /api/catalog` | 2 (HPA 2-5) |
| `checkout` | `GET /api/quote` | 2 (HPA 2-5) |

Both apps are built from one dependency-free Python image, with the role chosen by `APP_NAME`.

## Repository structure

```text
terraform/       network, clusters, IAM, log sinks, Binary Authorization
app/             Python web server, tests, Dockerfile
k8s/             deployments, ingress, network policy, monitors
observability/   Grafana dashboard.json and Helm values
bigquery/        view schema and sample queries
scripts/         PowerShell deploy and verify scripts
docs/            architecture, setup, troubleshooting
evidence/        screenshots and query results
```

## Prerequisites

- `gcloud` (with `bq` and `gke-gcloud-auth-plugin`), Terraform 1.6+, `kubectl`, Helm 3, Docker, Python 3.12+, PowerShell 7
- A GCP project with billing enabled
- Your public IP as a `/32` to restrict control plane access

## Quick start

**1. Authenticate and configure**

```powershell
gcloud auth login
gcloud auth application-default login
gcloud config set project YOUR_PROJECT_ID
Copy-Item terraform\terraform.tfvars.example terraform\terraform.tfvars
```

Set `project_id`, `operator_cidrs = ["YOUR_IP/32"]`, and `allow_billable_resources = true` in `terraform.tfvars`.

**2. Provision infrastructure**

```powershell
terraform -chdir=terraform init
terraform -chdir=terraform plan -out=tfplan
terraform -chdir=terraform apply tfplan
```

**3. Build and deploy**

```powershell
./scripts/Build-Image.ps1
./scripts/Deploy-Apps.ps1
```

**4. Install observability and generate data**

```powershell
./scripts/Install-Observability.ps1
./scripts/Send-Traffic.ps1
./scripts/Initialize-BigQuery.ps1
```

**5. Verify**

```powershell
./scripts/Test-Deployment.ps1
curl http://<LB_IP>/api/catalog
```

More detail in [`docs/setup.md`](docs/setup.md).

## Grafana

Grafana is not exposed publicly. Use port-forwarding:

```powershell
gcloud container clusters get-credentials gke-observe-primary --zone us-central1-a --project YOUR_PROJECT_ID
kubectl -n monitoring port-forward svc/grafana 3000:80
```

Open <http://localhost:3000> and log in as `admin`. The password is in the `grafana` Secret in the `monitoring` namespace.

| Panel | Source |
|---|---|
| Application 5xx error rate | BigQuery |
| Pod restarts by namespace | Prometheus |
| Request latency p50 / p95 / p99 | Prometheus |
| CPU utilization | Prometheus |
| Memory utilization | Prometheus |
| Request throughput | Prometheus |

The dashboard export is in [`observability/dashboard.json`](observability/dashboard.json).

## BigQuery log analysis

[`bigquery/queries.sql`](bigquery/queries.sql) has five sample queries:

1. Error count and error % per minute, by cluster and app
2. Log-based latency percentiles
3. Recent 5xx failures for triage
4. GKE cluster logs by source and severity
5. Warning-or-worse cluster log volume per 10 minutes

```bash
bq query --use_legacy_sql=false --maximum_bytes_billed=1073741824 < bigquery/queries.sql
```

Replace `__PROJECT_ID__`, `__DATASET__`, and `__CLUSTER_DATASET__` before running.

## Troubleshooting example

**Grafana `CrashLoopBackOff` during install**

- **Cause:** the plugin was written as `grafana-bigquery-datasource 3.6.0`. The installer expects `id@version`, so it tried to install a plugin named `3.6.0`.
- **Fix:** use `grafana-bigquery-datasource@3.6.0`, remove the stuck Helm release (`helm -n monitoring uninstall observability`), and reinstall.
- **Prevention:** pin plugins as `id@version` and use `helm upgrade --install --atomic`.

Full write-up in [`docs/troubleshooting.md`](docs/troubleshooting.md).

## Known limitations

- The secondary cluster is in another zone of `us-central1`, not a separate region
- No Multi-Cluster Ingress (needs paid GKE Enterprise), so cross-cluster failover is manual
- Cloud Armor is coded but blocked by free-trial quota (`enable_cloud_armor`)
- No folders or Shared VPC (no Cloud Organization)

## Clean up

```powershell
cd terraform
terraform destroy -var-file .\terraform.tfvars
```

`terraform.tfvars` and Terraform state are git-ignored. No secrets are stored in this repo.
