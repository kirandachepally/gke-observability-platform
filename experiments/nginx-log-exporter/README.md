# Log exporter experiment: promoted into the application deployment

The original listener-only experiment has been resolved. The missing syslog tag
subscription and mismatched log formats are documented in
[operations](../../docs/OPERATIONS.md).

Production lab configuration now lives in `kubernetes/app/log-exporter-config.yaml`.
Both applications run a per-pod exporter, Prometheus scrapes their individual
endpoints, and the assessment dashboard queries real response counters and
latency histograms. Do not redeploy the old experimental configuration.
