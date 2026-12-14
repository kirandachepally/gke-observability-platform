SELECT timestamp, jsonPayload.http_status AS http_status,
       resource.labels.namespace_name AS namespace,
       resource.labels.cluster_name AS cluster,
       jsonPayload.app AS app, jsonPayload.path AS path
FROM `compact-buckeye-517109-u1.gke_application_logs.stdout`
WHERE timestamp >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 24 HOUR)
  AND jsonPayload.http_status >= 500
ORDER BY timestamp DESC LIMIT 50;