#Requires -Version 7.3
param(
    [string]$ProjectId = 'compact-buckeye-517109-u1',
    [string]$DiagnosticUrl = 'http://127.0.0.1:18081/app-b/simulate-error'
)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$uri = [uri]$DiagnosticUrl
if (-not $uri.IsLoopback -or $uri.Scheme -ne 'http') {
    throw 'The diagnostic URL must use a local-only kubectl port-forward, never public HTTP.'
}
$token = gcloud auth print-access-token
$headers = @{ Authorization = "Bearer $token"; 'x-goog-user-project' = $ProjectId }
$secret = Invoke-RestMethod "https://secretmanager.googleapis.com/v1/projects/$ProjectId/secrets/gke-assessment-diagnostic-key/versions/latest:access" -Headers $headers
$key = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($secret.payload.data)).Trim()
try {
    $diagnostic = Invoke-WebRequest $DiagnosticUrl -Headers @{ 'x-assessment-key' = $key } -SkipHttpErrorCheck -NoProxy -TimeoutSec 20
    if ($diagnostic.StatusCode -ne 500) { throw 'The protected diagnostic did not generate the expected HTTP 500.' }
} finally {
    Remove-Variable key, secret
}
$start = [uri]::EscapeDataString([DateTimeOffset]::UtcNow.AddMinutes(-30).ToString('o'))
$end = [uri]::EscapeDataString([DateTimeOffset]::UtcNow.ToString('o'))
$traces = Invoke-RestMethod "https://cloudtrace.googleapis.com/v1/projects/$ProjectId/traces?startTime=$start&endTime=$end&view=COMPLETE&pageSize=1000" -Headers $headers
$linked = foreach ($cluster in @('gke-observability-cluster', 'gke-observability-secondary')) {
    $match = $traces.traces | Where-Object {
        $a = @($_.spans | Where-Object { $_.labels.'service.name' -eq 'app-a' -and $_.labels.'k8s.cluster.name' -eq $cluster })
        @($_.spans | Where-Object {
            $_.labels.'service.name' -eq 'app-b' -and $_.labels.'k8s.cluster.name' -eq $cluster -and $_.parentSpanId -in $a.spanId
        }).Count -gt 0
    } | Select-Object -First 1
    if (-not $match) { throw "No stored parent-linked app-a to app-b trace found in $cluster. Allow trace ingestion, then retry." }
    @{
        cluster = $cluster
        traceId = $match.traceId
        spans = @($match.spans | ForEach-Object {
            @{ name = $_.name; service = $_.labels.'service.name'; spanId = $_.spanId; parentSpanId = $_.parentSpanId }
        })
    }
}
$profiles = Invoke-RestMethod "https://cloudprofiler.googleapis.com/v2/projects/$ProjectId/profiles?pageSize=1000&fields=profiles(profileType,deployment),nextPageToken" -Headers $headers
$profileSummary = @($profiles.profiles | ForEach-Object {
    "$($_.deployment.target)/$($_.deployment.labels.zone)/$($_.profileType)"
} | Sort-Object -Unique)
foreach ($app in @('app-a', 'app-b')) {
    foreach ($zone in @('us-central1-a', 'us-east1-b')) {
        foreach ($type in @('WALL', 'HEAP')) {
            if ("$app/$zone/$type" -notin $profileSummary) { throw "No stored $type profile found for $app in $zone. Allow profiling, then retry." }
        }
    }
}
$errors = Invoke-RestMethod "https://clouderrorreporting.googleapis.com/v1beta1/projects/$ProjectId/groupStats?timeRange.period=PERIOD_1_HOUR" -Headers $headers
$group = $errors.errorGroupStats | Where-Object { $_.representative.message -like '*Controlled assessment exception in app-b*' } | Select-Object -First 1
if (-not $group) { throw 'Controlled exception is not yet visible in Error Reporting. Allow ingestion, then retry.' }
$evidence = Join-Path $PSScriptRoot '..\docs\evidence'
$null = New-Item -ItemType Directory -Path $evidence -Force
[ordered]@{
    verifiedAt = [DateTimeOffset]::UtcNow.ToString('o')
    secretManager = 'Accessed through API; value never saved'
    diagnosticStatus = $diagnostic.StatusCode
    traces = @($linked)
    storedProfileTypes = $profileSummary
    errorReporting = @{ groupId = $group.group.groupId; count = $group.count; message = 'Controlled assessment exception in app-b' }
} | ConvertTo-Json -Depth 15 | Set-Content (Join-Path $evidence 'telemetry-verification.json') -Encoding utf8
Write-Output 'Verified parent-linked traces, wall/heap profiles for both apps in both clusters, and a stored Error Reporting exception.'
