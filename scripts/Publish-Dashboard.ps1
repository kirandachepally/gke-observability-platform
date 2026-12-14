#Requires -Version 7.3
param(
    [string]$Context = 'gke_compact-buckeye-517109-u1_us-central1-a_gke-observability-cluster',
    [string]$GrafanaUrl = 'http://127.0.0.1:13000',
    [string]$SecondaryPrometheusUrl = 'http://10.12.0.10:9090',
    [string]$EvidenceDirectory = (Join-Path $PSScriptRoot '..\docs\evidence')
)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true

$secret = kubectl --context=$Context get secret monitoring-grafana -n monitoring -o json | ConvertFrom-Json
$user = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($secret.data.'admin-user'))
$password = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($secret.data.'admin-password'))
$headers = @{ Authorization = 'Basic ' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("${user}:$password")) }
$sources = Invoke-RestMethod "$GrafanaUrl/api/datasources" -Headers $headers
$bigQuery = @($sources | Where-Object type -eq 'grafana-bigquery-datasource')
if ($bigQuery.Count -ne 1) {
    throw 'Exactly one BigQuery datasource must be configured with Workload Identity before publishing.'
}
$secondary = @{
    name = 'Prometheus Secondary'
    uid = 'prometheus-secondary'
    type = 'prometheus'
    access = 'proxy'
    url = $SecondaryPrometheusUrl
    jsonData = @{ httpMethod = 'POST'; timeInterval = '30s' }
}
$method = if ($sources.uid -contains $secondary.uid) { 'Put' } else { 'Post' }
$url = if ($method -eq 'Put') { "$GrafanaUrl/api/datasources/uid/$($secondary.uid)" } else { "$GrafanaUrl/api/datasources" }
$null = Invoke-RestMethod $url -Headers $headers -Method $method -ContentType 'application/json' -Body ($secondary | ConvertTo-Json -Depth 10)
$dashboard = Get-Content (Join-Path $PSScriptRoot '..\grafana\dashboards\gke-observability-dashboard.json') -Raw | ConvertFrom-Json -AsHashtable
$dashboard.templating.list[1].current = @{ text = $bigQuery[0].name; value = $bigQuery[0].uid }
$payload = @{ dashboard = $dashboard; overwrite = $true; message = 'Assessment dashboard with validated log and metric panels' }
$published = Invoke-RestMethod "$GrafanaUrl/api/dashboards/db" -Headers $headers -Method Post -ContentType 'application/json' -Body ($payload | ConvertTo-Json -Depth 40)
$results = @()
$to = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
$from = $to - 3600000
foreach ($source in @('prometheus', 'prometheus-secondary')) {
    foreach ($panel in $dashboard.panels) {
        if ($source -eq 'prometheus-secondary' -and $panel.datasource.type -ne 'prometheus') {
            continue
        }
        $queries = foreach ($target in $panel.targets) {
            $query = $target.Clone()
            $query.datasource = if ($panel.datasource.type -eq 'prometheus') {
                @{ type = 'prometheus'; uid = $source }
            } else {
                @{ type = 'grafana-bigquery-datasource'; uid = $bigQuery[0].uid }
            }
            $query.intervalMs = 15000
            $query.maxDataPoints = 240
            $query
        }
        $body = @{ from = "$from"; to = "$to"; queries = @($queries) } | ConvertTo-Json -Depth 20
        $response = Invoke-RestMethod "$GrafanaUrl/api/ds/query" -Headers $headers -Method Post -ContentType 'application/json' -Body $body
        foreach ($result in $response.results.PSObject.Properties) {
            if ($result.Value.error) {
                throw "Panel '$($panel.title)' ($source): $($result.Value.error)"
            }
            $frames = @($result.Value.frames)
            $rows = ($frames | ForEach-Object { if ($_.data.values.Count -gt 0) { $_.data.values[0].Count } } | Measure-Object -Sum).Sum
            if ($panel.id -eq 8 -and $rows -lt 1) {
                $results += [ordered]@{ panel = $panel.title; source = $bigQuery[0].uid; query = $result.Name; rows = 0; meaning = 'No errors in selected time range' }
                continue
            }
            if ($rows -lt 1) {
                throw "Panel '$($panel.title)' ($source) returned no data. Generate traffic and allow ingestion/scraping before retrying."
            }
            $numbers = @(
                foreach ($frame in $frames) {
                    for ($i = 0; $i -lt $frame.schema.fields.Count; $i++) {
                        if ($frame.schema.fields[$i].type -eq 'number') {
                            foreach ($value in $frame.data.values[$i]) {
                                if ($null -ne $value -and [double]::IsFinite([double]$value)) { [double]$value }
                            }
                        }
                    }
                }
            )
            if ($numbers.Count -lt 1) { throw "Panel '$($panel.title)' has no finite numeric measurements" }
            if ($panel.id -eq 7 -and @($numbers | Where-Object { $_ -ne 1 }).Count -gt 0) {
                throw "Nginx availability is not healthy for every application in $source"
            }
            $uid = if ($panel.datasource.type -eq 'prometheus') { $source } else { $bigQuery[0].uid }
            $results += [ordered]@{ panel = $panel.title; source = $uid; query = $result.Name; rows = $rows }
        }
    }
}
$null = New-Item -ItemType Directory -Path $EvidenceDirectory -Force
[ordered]@{
    verifiedAt = [DateTimeOffset]::UtcNow.ToString('o')
    dashboardUid = $published.uid
    checks = $results
} | ConvertTo-Json -Depth 20 | Set-Content (Join-Path $EvidenceDirectory 'dashboard-verification.json') -Encoding utf8
Write-Output "Published and verified $($results.Count) panel queries: $($published.url)"
