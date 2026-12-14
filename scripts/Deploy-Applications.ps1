#Requires -Version 7.3
param([string]$ProjectId = 'compact-buckeye-517109-u1')
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$root = Split-Path $PSScriptRoot
foreach ($cluster in @(
    @{ Name = 'gke-observability-cluster'; Zone = 'us-central1-a'; Overlay = 'kubernetes' },
    @{ Name = 'gke-observability-secondary'; Zone = 'us-east1-b'; Overlay = 'kubernetes\overlays\secondary' }
)) {
    gcloud container clusters get-credentials $cluster.Name --zone=$($cluster.Zone) --project=$ProjectId --quiet
    $context = "gke_${ProjectId}_$($cluster.Zone)_$($cluster.Name)"
    kubectl --context=$context apply --dry-run=server -k (Join-Path $root $cluster.Overlay)
    kubectl --context=$context apply -k (Join-Path $root $cluster.Overlay)
    # ConfigMap subPath mounts require a rollout to pick up configuration changes.
    kubectl --context=$context rollout restart deployment/nginx-app deployment/app-b -n observability-lab
    kubectl --context=$context rollout status deployment/nginx-app -n observability-lab --timeout=240s
    kubectl --context=$context rollout status deployment/app-b -n observability-lab --timeout=240s
    kubectl --context=$context apply -f (Join-Path $root 'kubernetes\monitoring\web-apps-servicemonitor.yaml')
}
