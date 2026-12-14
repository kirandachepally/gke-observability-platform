SELECT resource.labels.cluster_name AS cluster,
       jsonPayload.app AS app,
       APPROX_QUANTILES(jsonPayload.request_time, 100)[OFFSET(50)] AS p50_seconds,
       APPROX_QUANTILES(jsonPayload.request_time, 100)[OFFSET(95)] AS p95_seconds,
       APPROX_QUANTILES(jsonPayload.request_time, 100)[OFFSET(99)] AS p99_seconds
FROM `compact-buckeye-517109-u1.gke_application_logs.stdout`
WHERE timestamp >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 24 HOUR)
GROUP BY cluster, app;
