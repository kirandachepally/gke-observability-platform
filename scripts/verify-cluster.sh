#!/usr/bin/env bash
set -euo pipefail
PROJECT_ID="${PROJECT_ID:-compact-buckeye-517109-u1}"
CLUSTER="${CLUSTER_NAME:-gke-observability-cluster}"
ZONE="${ZONE:-us-central1-a}"
gcloud config set project "$PROJECT_ID"
gcloud container clusters get-credentials "$CLUSTER" --zone "$ZONE" --project "$PROJECT_ID"
kubectl get nodes -o wide
kubectl get pods -n monitoring
kubectl get pods,svc -n observability-lab
kubectl get servicemonitors -A
