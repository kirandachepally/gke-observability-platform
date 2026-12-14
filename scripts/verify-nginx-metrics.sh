#!/usr/bin/env bash
set -euo pipefail
kubectl get deploy,svc,pods -n observability-lab -o wide
kubectl get servicemonitor nginx-exporter -n observability-lab -o yaml
echo "Prometheus queries: nginx_up, nginx_http_requests_total, rate(nginx_http_requests_total[5m])"
