SELECT resource.labels.container_name AS container, COUNT(*) AS log_count
FROM `compact-buckeye-517109-u1.gke_application_logs.stdout`
WHERE timestamp >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 24 HOUR)
GROUP BY container ORDER BY log_count DESC LIMIT 10;