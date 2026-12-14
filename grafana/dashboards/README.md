# Assessment dashboard

The eight-panel JSON export includes all four required measurements:

1. BigQuery application 5xx percentage over time, separated by cluster/app.
2. Pod restarts by namespace.
3. Request-latency p50, p95 and p99 from per-pod request histograms.
4. Node CPU and memory trends.

Additional panels show request rate, availability and recent BigQuery errors.
Datasource variables are defined, rather than left as unresolved import
placeholders. Select the local or secondary Prometheus datasource using
`Cluster metrics`. Select the configured BigQuery datasource using
`Application logs`.

Use `scripts/Publish-Dashboard.ps1` to publish a separate dashboard without
overwriting the historical lab dashboard. It detects the existing BigQuery
datasource UID, configures the private secondary Prometheus datasource, and
validates every query through Grafana. Results are saved under `docs/evidence/`.

Zero error rate, zero restarts and an empty recent-error table are valid.
Empty request/utilization series, permission errors and missing datasource
bindings are not treated as success.
Request percentiles are histogram estimates in seconds, not exact individual
request timings.
