# Operations and troubleshooting

Always use `--project=compact-buckeye-517109-u1` for gcloud and explicit contexts:

- Primary: `gke_compact-buckeye-517109-u1_us-central1-a_gke-observability-cluster`
- Secondary: `gke_compact-buckeye-517109-u1_us-east1-b_gke-observability-secondary`

```powershell
kubectl --context=<context> get nodes
kubectl --context=<context> get deploy,pods,svc,hpa,pdb -n observability-lab
kubectl --context=<context> get servicemonitor web-apps -n observability-lab
kubectl --context=<context> logs deploy/nginx-app -c nginx-log-exporter -n observability-lab --tail=20
kubectl --context=<context> logs deploy/app-b -c web-application -n observability-lab --tail=20
```

## Assessment verification

```powershell
.\scripts\Test-Platform.ps1 -GlobalIp 34.36.165.103
.\scripts\Publish-Dashboard.ps1
```

The dashboard publisher needs the local-only Grafana port-forward documented in
[setup](SETUP.md). It checks query errors and nonempty results, not just HTTP
success or dashboard panel count. The dashboard's cluster selector chooses the
appropriate Prometheus datasource. BigQuery panels include both clusters.
It also rejects results without finite numeric samples; an empty recent-error
table is an explicitly permitted healthy result.

For stored Trace/Profiler/Error Reporting verification, use the protected,
local-only diagnostic tunnel and `Test-Telemetry.ps1` described in
[setup](SETUP.md). The route requires the Secret Manager key and deliberately
produces one HTTP 500. Never transmit this key over a public HTTP connection.

Run one SQL file safely on Windows:

```powershell
Get-Content bigquery\queries\08-application-error-rate.sql -Raw |
  bq --project_id=compact-buckeye-517109-u1 --location=US query --use_legacy_sql=false --maximum_bytes_billed=1073741824
```

Passing multiline SQL as a Windows `.cmd` argument can truncate it; stdin avoids
that issue. Do not rely on the current gcloud default project for BigQuery jobs.

## Troubleshooting 1: Prometheus target missing

**Symptom:** A metrics Service and endpoints existed, but Prometheus had no
target. **Cause:** No matching ServiceMonitor; Prometheus selected monitors with
`release: monitoring`. **Resolution:** Create the monitor with that label and
matching Service labels. **Validation:** Target UP and real metric samples.

## Troubleshooting 2: exporter listening but no request metrics

**Symptom:** The log exporter started UDP 5531 and HTTP 4040, but only build-info
and parse-error metrics existed, despite real Nginx requests.

**Investigation:** Both applications were reachable, parse errors stayed zero,
and the UDP receive queue accumulated data. Inspection of exporter v1.11.0
showed that it creates log followers for configured syslog tags. The listener
alone does not subscribe to a tag.

**Root causes:** The old configuration omitted `tags`, and its Nginx log format
also differed from the exporter parser.

**Resolution:** Subscribe to `tags = ["nginx_access"]`, use matching formats,
and roll the pods after ConfigMap changes. Run one exporter per application pod.

**Validation:** `nginx_http_response_count_total` and
`nginx_http_response_time_seconds_hist_bucket` appeared and increased. Grafana
latency queries then returned data. No fabricated histogram data was used.

## Troubleshooting 3: BigQuery shared-schema conflict

The historic shared stdout table already had a RECORD named
`jsonPayload.status`. Numeric HTTP statuses could not use the same schema.
The application now emits `http_status`, and a separate, filtered sink exports
only application request logs into partitioned `gke_application_logs.stdout`.
The original dataset is preserved. Validate schema and actual rows; sink
existence alone does not establish successful export.

## Troubleshooting 4: load-balancer propagation

Initial external requests returned 502/404 while both regional NEGs were
healthy. LB logs recorded `retriable_error`; the configuration and firewall were
correct. After propagation, both routes returned HTTP 200 with the expected
application header. Do not weaken firewall rules merely because a new global
configuration is still propagating.

## Troubleshooting 5: Application A missing from Prometheus panels

**Symptom:** The latency, request-rate and availability panels showed only
Application B in both clusters. **Cause:** The `app-metrics` Service selects
pods labelled `telemetry: web-app`. The `nginx-app` Deployment had the label on
its own metadata but not on the pod template, so its exporters were never
scraped. The earlier dashboard check only asserted non-empty series.
**Resolution:** Add `telemetry: web-app` to the pod template in
`kubernetes/app/nginx-app.yaml` and apply it to both clusters (rolling update).
**Validation:** Query `nginx_http_response_count_total` and `nginx_up` and
confirm both `app-b` and `nginx-app` series (Application A's `app` label) from
two pods in each cluster; do not rely on a series merely being non-empty.

## Controlled failover

```powershell
.\scripts\Test-Failover.ps1 -GlobalIp 34.36.165.103
```

This temporarily sets the primary NEG capacity to zero for each application,
requires three consecutive responses from known secondary pod names, and
restores the original capacity in `finally`. It does not delete pods, stop the
original LoadBalancer Service, or simulate a destructive regional outage.
Expect global configuration propagation time. Check the saved evidence and
confirm both backend capacities are restored before finishing.

## Recovery and costs

Applications are stateless and can be redeployed from source/manifests. Grafana
uses the preserved original PVC. Terraform state has GCS versioning and public
access prevention. These are not claims of a tested Grafana disk restore,
managed-database PITR, or GKE Backup/etcd backup.

GKE nodes/disks, a second cluster fee, Cloud NAT, load balancers, telemetry and
queries consume credits and can become billable. Credits are not a spending
cap. Configure billing budgets in the console and review them regularly.
Do not delete the shared VPC, the original project, cluster, dataset or Grafana
PVC as a cleanup shortcut. Review a Terraform destroy plan explicitly before
any future teardown.
