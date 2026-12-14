SELECT resource.labels.namespace_name AS namespace, COUNT(*) AS log_count
FROM `compact-buckeye-517109-u1.gke_application_logs.stdout`
WHERE timestamp >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 24 HOUR)
GROUP BY namespace ORDER BY log_count DESC;