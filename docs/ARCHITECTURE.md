# Architecture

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

## Traffic

The static global IP is `34.36.165.103`. There is no owned domain or active TLS
certificate. The optional managed certificate is created only when `domain` is
provided to the edge Terraform.

The global load balancer routes directly to standalone pod NEGs in both zones.
This intentionally replaces Fleet Multi-Cluster Ingress: the same regional
health-based routing is implemented explicitly, without claiming MCI or MCS is
installed. There is no extra Nginx ingress controller between this load balancer
and the pod. Nginx is the application-local reverse proxy.

Each application pod contains Nginx, a request-log exporter, a stub-status
exporter, and the application runtime. Exporters scrape their own pod; they do
not sample a Kubernetes Service's independent counters.

## Network and identity

The existing custom VPC and primary subnet were imported, not recreated. The
secondary uses `gke-east-subnet`, node range `10.12.0.0/20`, pod range
`10.22.0.0/16`, service range `10.32.0.0/20`, Private Google Access and Cloud NAT.
The unused pre-existing South America subnet is preserved.

Secondary Prometheus is exposed only at private IP `10.12.0.10`, restricted to
primary node/pod ranges. Grafana accesses BigQuery through its existing Workload
Identity service account. Application pods use a separate telemetry identity,
with accessor permission only on the diagnostic secret.

Private Google Access is not Private Service Access; the latter is unnecessary
without a privately addressed managed database. Existing primary nodes remain
public to avoid an unrequested node migration.
