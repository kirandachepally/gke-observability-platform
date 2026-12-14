# GKE Observability Platform - Implementation Report

## 1. Assessment outcome

Project: `compact-buckeye-517109-u1` (display name: gke-observability-lab).
Verification date: 10 December 2026.

The four core submission requirements are delivered: accessible applications,
a Grafana dashboard export, runnable BigQuery examples, and documented real
troubleshooting. The original single-cluster prototype has been extended to
two clusters in different regions, two instrumented applications, global
load balancing and working logs, metrics, traces, profiles and error reporting.

This is a working assessment lab, not a fully compliant enterprise landing
zone. Section 10 identifies requirements that remain conditional, optional or
outside the implemented scope. No claim of 100% enterprise readiness is made.

## 2. Live resources and access

- Application A (storefront): http://34.36.165.103/app-a
- Application B (catalog): http://34.36.165.103/app-b
- Grafana dashboard: http://35.222.169.126/d/gke-platform-assessment
- Original Nginx endpoint, retained: http://173.255.118.188
- Primary cluster: `gke-observability-cluster`, zone `us-central1-a`.
- Secondary cluster: `gke-observability-secondary`, zone `us-east1-b`.
- Both clusters are GKE Standard, with three e2-medium nodes at verification.
  Node pools autoscale from three to four nodes.
- Each app starts with two pods per cluster; CPU-based HPA allows two to four.
- Grafana retains its original 10 GiB persistent volume and original dashboard.
- Secondary Prometheus uses private IP `10.12.0.10:9090`, not a public endpoint.

The clusters are zonal clusters in two regions, not two regional,
multi-zone clusters. Endpoint availability was verified at the stated time;
these resources must remain running for an assessor to access them.

Grafana requires authentication. Credentials are retrieved locally from its
Kubernetes Secret and are not included in this report or repository.

## 3. Architecture and customer flow

The [architecture diagram](ARCHITECTURE.md) shows the deployed topology.

1. A client reaches the static global IP over HTTP.
2. The global external Application Load Balancer selects the application
   backend: `/app-b` and `/app-b/*` use B; the default backend uses A.
3. Each backend contains a standalone pod NEG in both cluster zones.
   Health checks use `/healthz`; unhealthy endpoints are excluded.
4. Traffic reaches the Nginx container in the selected pod on port 80.
   Nginx proxies the application route to its Node.js runtime on port 3000.
5. Application A calls Application B through the same cluster's Kubernetes
   Service, propagating OpenTelemetry trace context, then renders the catalog.
6. The response returns through the load balancer. Nginx records structured
   access logs and exports request counters and latency histograms.

The global load balancer uses directly configured NEGs, not Fleet
Multi-Cluster Ingress or Multi-Cluster Services. There is no separate ingress
controller hop. This implements cross-region, health-based application
routing without claiming those Fleet products are installed.

The original custom VPC and primary subnet were adopted rather than replaced.
The secondary uses a dedicated subnet, alias pod/service IP ranges, private
nodes, Private Google Access and Cloud NAT. Private Google Access is not
Private Service Access; there is no privately addressed managed database here.
Primary nodes remain public to avoid a disruptive migration.

## 4. Applications and deployment

Source and focused tests are under [apps/web](../apps/web/). The independent
storefront and catalog share an image but have different application identities
and behavior. Neither keeps persistent application state.

Each pod contains four containers: Nginx, the Node.js runtime, an access-log
exporter and a stub-status exporter. Per-pod exporters avoid incorrectly
combining unrelated counters behind a Service. Deployments have resource
requests/limits, readiness/liveness probes, two replicas, PodDisruptionBudgets
and rolling-update behavior. ConfigMaps supply Nginx and parser configuration.

The runtime loads its diagnostic key from Secret Manager before becoming
ready. Workload Identity supplies short-lived Google credentials; no
service-account JSON keys are distributed to pods. The application identity
has secret-scoped accessor permission and telemetry-writer roles.

The immutable image is `webapps:assessment-v2` in the project's `gke-platform`
Artifact Registry repository. Cloud Build
`31e25710-c002-4d82-9e1f-a67b9ff521a3` passed the three application tests,
the native profiler/dependency-load check and an npm installation reporting
zero known vulnerabilities at build time.

Image digest:
`sha256:154d7241d7bc6bc32a58f6ca526765f99d28987630d132563ecb21b6a16c7f9e`.

The lock file pins dependencies. Patched `protobufjs` and CommonJS-compatible
`uuid` overrides address transitive dependencies without moving the profiler
to an incompatible dependency major. Audit results are point-in-time, not a
guarantee that future advisories cannot affect the image.

## 5. Logs, BigQuery and dashboard

### Logging and schema

Cloud Logging receives GKE workload/system logs. Primary control-plane logging
includes API server, controller manager and scheduler. Separate sinks export
application requests and configured platform/load-balancer logs.

- Application dataset: `gke_application_logs`.
- Application table: `stdout`, partitioned rather than date-suffixed.
- Platform dataset: `gke_platform_system_logs`.
- Location: US. New datasets set a seven-day default table expiration.
- The original `gke_observability_logs` dataset and sink remain untouched.

Important fields in the captured application schema:

- `timestamp`: TIMESTAMP; use bounded time predicates.
- `resource.labels.cluster_name`: STRING; separates clusters.
- `resource.labels.namespace_name`: STRING.
- `jsonPayload.app`, `method`, `path`: STRING.
- `jsonPayload.http_status`, `request_time`: FLOAT in the actual exported schema.
- `request_time` is in seconds.

The [schema export](evidence/application-log-schema.json) records the actual
table schema. The [nine SQL examples](../bigquery/queries/) include platform
log exploration, application error percentages and approximate request-latency
percentiles. Verification returned request rows for both applications in both
clusters. Windows examples pipe multiline SQL to bq stdin to avoid truncation.

Application error rate means the percentage of recorded requests returning
5xx, not the percentage of Error Reporting exception groups. Latency SQL uses
approximate percentiles; Grafana's metric percentiles use histogram estimates.

### Grafana coverage

The [portable dashboard export](../grafana/dashboards/gke-observability-dashboard.json)
contains eight panels, exceeding the four required measurements:

- BigQuery application 5xx percentage over time, grouped by cluster and app.
- Pod restart counts by namespace.
- Request latency p50, p95 and p99 from real per-pod histograms.
- Node CPU utilization.
- Node memory utilization.
- Application request rate.
- Nginx availability.
- Recent application errors from BigQuery.

Datasource variables bind to the existing BigQuery datasource and either
cluster's Prometheus. Grafana accesses BigQuery through its existing Workload
Identity identity, with dataset Viewer and project Job User permissions.
Secondary Prometheus is reached privately from the primary cluster.

The publisher validated 18 target queries through Grafana's datasource API,
including finite numeric measurements, not merely successful dashboard import.
Zero errors/restarts are valid; an empty recent-error table is valid only when
there are no recent error rows. Healthy scheduled local canaries provide real
request traffic in both clusters so standby latency series remain measurable.

The JSON export fulfills the screenshot-or-export deliverable. Original
screenshots are retained in the Word report as explicitly historical evidence.

## 6. Tracing, profiling and exception reporting

The runtime initializes OpenTelemetry HTTP instrumentation before importing
application HTTP code and exports authenticated OTLP to Google's Telemetry API.
Cloud Trace contains stored, parent-linked spans for A's inbound request,
A's outbound catalog request and B's inbound request in both clusters.

Cloud Profiler contains WALL and HEAP profiles for both applications in
`us-central1-a` and `us-east1-b`. These are actual stored profiles, not an
inference from a running agent. No separate CPU-profile type is claimed.

A protected diagnostic route deliberately reports an application exception
and returns HTTP 500. It was invoked through a local-only Kubernetes
port-forward, using the Secret Manager value held in memory. Error Reporting
contains the resulting controlled exception group. The secret was not sent
over the public HTTP endpoint or saved in evidence.

The [telemetry verification](evidence/telemetry-verification.json) records
sanitized trace IDs and span parentage, stored profile types and the exception
group ID. It contains no diagnostic key, access token or Grafana password.

## 7. Verification and resilience

The [verification evidence](evidence/) contains timestamped observations:

- Both clusters' nodes Ready; both applications have multiple available pods.
- Both HPAs report active metrics.
- A bounded 90-second CPU load on primary Application B drove desired replicas
  from the two-pod minimum to four; three pods were already available at the
  recorded observation. [HPA evidence](evidence/hpa-verification.json) includes
  actual CPU metrics and conditions. Load stopped automatically.
- Both global application routes return HTTP 200 and the expected app identity.
- All nine BigQuery examples return data; latency rows cover all four
  application/cluster combinations.
- All 18 Grafana target-query checks pass across Prometheus and BigQuery.
- Cross-service traces and wall/heap profiles exist for both clusters.
- A controlled exception is stored in Error Reporting.
- Both Terraform roots pass format/validation checks and live plans report
  no infrastructure changes.
- The three focused application tests pass locally and in Cloud Build.

Controlled failover was tested for each application by setting primary NEG
capacity to zero, obtaining three consecutive HTTP 200 responses from known
secondary pod names, and restoring the original capacity. The saved
[failover evidence](evidence/failover-verification.json) records restoration.
This tests routing under an administrative capacity drain; it is not a
destructive regional outage, a measured recovery-time guarantee or a
cross-region database recovery test. It preceded the instrumentation image
rollout; the edge configuration remained unchanged.

Global Cloud Monitoring uptime checks and a healthy local canary CronJob
provide continued low-rate checks. They do not replace incident alert
notification channels, a formal SLO or production load testing.

## 8. Troubleshooting scenario

### Issue: exporter running but latency metrics absent

The original log exporter listened on UDP 5531 and HTTP 4040, yet no request
histograms appeared. Real application requests succeeded, parser errors stayed
zero, and the UDP receive queue accumulated messages.

The exporter requires a configured syslog-tag subscription. The original
configuration omitted `tags`, so opening a UDP listener alone did not create
a log follower. The Nginx log format also differed from the exporter parser.

Resolution: configure `tags = ["nginx_access"]`, align the producer/parser
formats, run one exporter per pod, and roll pods after subPath ConfigMap
changes. Request counters and histogram buckets then increased under real
traffic, and the Grafana p50/p95/p99 queries returned measurements.

Other real issues and resolutions are documented in
[operations](OPERATIONS.md): missing ServiceMonitor selection labels,
BigQuery's historic `jsonPayload.status` schema conflict, and initial global
load-balancer propagation errors. Numeric request status now uses
`http_status` in an isolated application sink. Existing logs were preserved.

## 9. Reproduction, state and operations

Follow [setup](SETUP.md) and the [Terraform runbook](../terraform/README.md).
The repository is project-specific; it is not a one-command, arbitrary-project
landing-zone module.

Terraform manages the adopted foundation plus the new secondary infrastructure,
IAM, sinks, registry and edge resources. GCS remote state is stored in
`gke-platform-state-compact-buckeye-517109-u1`, with separate `foundation` and
`edge` prefixes, object versioning, uniform access and public-access prevention.
Never initialize a second state against the same live infrastructure.

Project creation, organization inputs, API enablement, initial state/build
buckets, diagnostic secret version, Cloud Build execution, Helm installation
and Kubernetes deployment have documented separate steps. Kubernetes and Helm
configuration is declarative but is not falsely described as Terraform-managed.
Some historic resources remain intentionally outside the new Terraform states.

Provision/adopt the foundation, build the image and seed the secret, install
monitoring, deploy both applications, then create the edge after NEGs exist.
Publish and verify Grafana last. Review plans before applying, especially when
adopting existing resources; never bypass destruction protection to force a plan.

Stateless workloads can be rebuilt/redeployed. Versioned Terraform state is
not an application-data backup. The retained Grafana disk has not undergone a
restore drill. Do not delete the original cluster, datasets or PVC as cleanup.

## 10. Explicit exceptions and production gaps

- DNS/HTTPS: no owned domain was supplied. The live edge is HTTP only.
  Optional Terraform config supports a managed certificate after domain
  ownership/DNS are provided. HTTP-to-HTTPS redirection is not implemented.
- Cloud Armor: the project's SECURITY_POLICIES quota is zero. WAF configuration
  exists behind an optional flag but is not active. Request quota first.
- Governance: the project already existed. No organization/folder landing zone
  or Dev/Ops/SRE/CI organization groups were created without supplied identities.
- Multi-cluster products: standalone NEGs implement global routing; Fleet MCI,
  MCS and service mesh/mTLS are not installed.
- Network: separate cluster subnets and private secondary nodes are implemented;
  primary-private-node migration, a dedicated ops subnet, Shared VPC, custom
  Cloud DNS and complete VPC/firewall flow-log coverage are not implemented.
- Security: workload identities, scoped secret access and private monitoring
  are implemented. Binary Authorization and image-attestation enforcement are
  not implemented. Public lab HTTP endpoints are not production hardened.
- Stateful DR: apps are stateless; Cloud SQL/Memorystore/Firestore and associated
  HA/PITR are not provisioned. GKE Backup/etcd backups, Artifact Registry backup
  policies and a tested Grafana disk restore are not implemented.
- Observability: self-hosted Grafana on GKE is cloud-hosted, not Grafana Cloud.
  Prometheus is self-managed, not Managed Service for Prometheus. Full enterprise
  SIEM integration, incident notification routing and formal SLOs remain outside
  the lab.
- Infrastructure reproducibility: core infrastructure is managed, but the
  entire project and all retained legacy/Helm/Kubernetes resources are not
  created by one Terraform apply.

These are explicit limitations or design substitutions, not silent claims
that free-tier exemptions have completed missing requirements.

## 11. Costs and handover

Deployment of the billable assessment lab was authorized using available
credits. Two clusters, six nodes, disks, load balancers, Cloud NAT, Artifact
Registry, builds, BigQuery and telemetry can consume credits and incur charges.
Credits are not a spending cap. Configure billing budgets and review usage.

The repository includes setup/operations instructions, source/tests, IaC,
dashboard export, sample SQL and sanitized verification evidence. The Word
report is a complete, standalone assessment report that follows the structure
of the assessment brief and includes live endpoint screenshots; the original
8 December 2026 build screenshots are kept in its final appendix.
