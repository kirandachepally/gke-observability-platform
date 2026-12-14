SELECT resource.labels.namespace_name AS namespace, COUNT(*) AS error_count
FROM `compact-buckeye-517109-u1.gke_application_logs.stdout`
WHERE timestamp >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 24 HOUR)
  AND jsonPayload.http_status >= 500
GROUP BY namespace ORDER BY error_count DESC;