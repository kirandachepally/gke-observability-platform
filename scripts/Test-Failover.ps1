#Requires -Version 7.3
param(
    [string]$ProjectId = 'compact-buckeye-517109-u1',
    [Parameter(Mandatory)][string]$GlobalIp
)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$secondaryContext = "gke_${ProjectId}_us-east1-b_gke-observability-secondary"
$results = @()
foreach ($app in @('a', 'b')) {
    $service = "gke-platform-app-$app"
    $neg = "observability-app-$app"
    $selector = if ($app -eq 'a') { 'app=nginx-app' } else { 'app=app-b' }
    $pods = kubectl --context=$secondaryContext get pods -n observability-lab -l $selector -o json | ConvertFrom-Json
    $expectedPods = @($pods.items.metadata.name)
    if ($expectedPods.Count -lt 2) { throw 'Secondary application must have at least two pods before draining primary capacity' }
    $backend = gcloud compute backend-services describe $service --global --project=$ProjectId --format=json --quiet | ConvertFrom-Json
    $primary = @($backend.backends | Where-Object group -like '*/zones/us-central1-a/*')
    if ($primary.Count -ne 1 -or $backend.backends.Count -ne 2) {
        throw "Expected one primary and one secondary backend for $service"
    }
    $originalCapacity = $primary[0].capacityScaler
    try {
        gcloud compute backend-services update-backend $service --global --project=$ProjectId --network-endpoint-group=$neg --network-endpoint-group-zone=us-central1-a --capacity-scaler=0 --quiet
        $verified = $false
        $deadline = [DateTimeOffset]::UtcNow.AddMinutes(5)
        $consecutive = 0
        while ([DateTimeOffset]::UtcNow -lt $deadline) {
            $response = Invoke-WebRequest "http://$GlobalIp/app-$app" -TimeoutSec 15 -NoProxy -SkipHttpErrorCheck
            $pod = "$($response.Headers['X-Backend-Pod'])"
            if ($response.StatusCode -eq 200 -and $pod -in $expectedPods) {
                $consecutive++
                if ($consecutive -ge 3) {
                    $results += @{ application = "app-$app"; primaryCapacity = 0; status = 200; secondaryPod = $pod; consecutiveResponses = $consecutive }
                    $verified = $true
                    break
                }
            } else {
                $consecutive = 0
            }
            Start-Sleep -Seconds 10
        }
        if (-not $verified) { throw "Secondary routing for $service was not verified within five minutes" }
    } finally {
        gcloud compute backend-services update-backend $service --global --project=$ProjectId --network-endpoint-group=$neg --network-endpoint-group-zone=us-central1-a --capacity-scaler=$originalCapacity --quiet
    }
}
$evidence = Join-Path $PSScriptRoot '..\docs\evidence'
$null = New-Item -ItemType Directory -Path $evidence -Force
[ordered]@{
    verifiedAt = [DateTimeOffset]::UtcNow.ToString('o')
    scenario = 'Controlled primary capacity drain, not a destructive regional outage'
    primaryCapacityRestored = $true
    applications = $results
} | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $evidence 'failover-verification.json') -Encoding utf8
Write-Output 'Both applications served from secondary during primary capacity drain; original capacity restored.'
