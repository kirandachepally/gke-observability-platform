SELECT TIMESTAMP_TRUNC(timestamp, MINUTE) AS time,
       resource.labels.cluster_name AS cluster,
       jsonPayload.app AS app,
       COUNT(*) AS requests,
       COUNTIF(jsonPayload.http_status >= 500) AS server_errors,
       100.0 * SAFE_DIVIDE(COUNTIF(jsonPayload.http_status >= 500), COUNT(*)) AS error_rate_percent
FROM `compact-buckeye-517109-u1.gke_application_logs.stdout`
WHERE timestamp >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 24 HOUR)
GROUP BY time, cluster, app
ORDER BY time, cluster, app;
