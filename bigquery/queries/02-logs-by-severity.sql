SELECT CASE WHEN jsonPayload.http_status >= 500 THEN 'ERROR'
            WHEN jsonPayload.http_status >= 400 THEN 'WARNING'
            ELSE 'INFO' END AS severity,
       COUNT(*) AS log_count
FROM `compact-buckeye-517109-u1.gke_application_logs.stdout`
WHERE timestamp >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 24 HOUR)
GROUP BY severity ORDER BY log_count DESC;