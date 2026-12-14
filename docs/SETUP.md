# Setup and reproduction

## 1. Prerequisites

Use PowerShell 7.3+, gcloud, kubectl, Helm, Terraform 1.5+ and Node.js 22.15+.
Authenticate locally; never place tokens in files:

```powershell
gcloud auth login
$env:GOOGLE_OAUTH_ACCESS_TOKEN = gcloud auth print-access-token
```

The existing GCP project must have billing/credits and sufficient permissions
for GKE, networking, service accounts, IAM, Logging, BigQuery, Secret Manager,
Artifact Registry, Cloud Build, Trace, Profiler, Error Reporting and Monitoring.
Project/folder creation and organization IAM groups are organization inputs,
not resources invented by this repository.

Enable the corresponding APIs before planning:

```powershell
gcloud services enable container.googleapis.com compute.googleapis.com iam.googleapis.com iamcredentials.googleapis.com logging.googleapis.com monitoring.googleapis.com bigquery.googleapis.com secretmanager.googleapis.com artifactregistry.googleapis.com cloudbuild.googleapis.com cloudtrace.googleapis.com cloudprofiler.googleapis.com clouderrorreporting.googleapis.com telemetry.googleapis.com --project=compact-buckeye-517109-u1
```

## 2. Terraform state and adoption

Follow [Terraform instructions](../terraform/README.md). For this live project,
connect to the existing GCS backend. Do not create a second state for the same
resources. Review a saved plan and reject infrastructure deletion/replacement.
The included import blocks describe adoption of this project's original VPC,
primary subnet, cluster, node pool and Grafana identity.

## 3. Build the application image

Install dependencies and run focused tests:

```powershell
npm --prefix apps\web ci --ignore-scripts
npm --prefix apps\web test
```

Builds use a dedicated service account and a multi-stage Linux image. Native
profiler bindings and application tests are checked in Cloud Build:

```powershell
gcloud builds submit apps\web --config=apps\web\cloudbuild.yaml --service-account=projects/compact-buckeye-517109-u1/serviceAccounts/gke-platform-build@compact-buckeye-517109-u1.iam.gserviceaccount.com --substitutions=_IMAGE=us-central1-docker.pkg.dev/compact-buckeye-517109-u1/gke-platform/webapps:assessment-v2 --gcs-log-dir=gs://compact-buckeye-517109-u1_cloudbuild/build-logs --project=compact-buckeye-517109-u1
```

Tags are immutable. For a subsequent code change, use a new version/tag and
update both deployments and runtime service-version labels; do not overwrite
an existing tag.

Create the initial diagnostic secret version only if none exists. Generate a
random value locally and send it directly to Secret Manager; do not save or
print it:

```powershell
[Convert]::ToBase64String([Security.Cryptography.RandomNumberGenerator]::GetBytes(32)) |
  gcloud secrets versions add gke-assessment-diagnostic-key --data-file=- --project=compact-buckeye-517109-u1
```

## 4. Install monitoring on a fresh cluster only

```powershell
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update prometheus-community
gcloud container clusters get-credentials gke-observability-cluster --zone=us-central1-a --project=compact-buckeye-517109-u1
gcloud container clusters get-credentials gke-observability-secondary --zone=us-east1-b --project=compact-buckeye-517109-u1
```

Use `helm install monitoring prometheus-community/kube-prometheus-stack --version
94.5.0 --namespace monitoring --create-namespace --kube-context=<explicit-context>
-f <values> --wait`, selecting `kubernetes\monitoring\primary-values.yaml` or
`secondary-values.yaml`. The primary values describe a fresh installation, not
a safe override of an existing release. Preserve the existing Grafana PVC,
password and manually configured datasources.

## 5. Deploy applications, then the global edge

```powershell
.\scripts\Deploy-Applications.ps1
```

Kustomize applies ConfigMaps before deployments. The script rolls workloads
after configuration changes because `subPath` mounts do not hot-reload Nginx.
The secondary overlay does not create another public application LoadBalancer.

Wait for both Service NEG annotations and two ready endpoints per application,
then plan/apply the edge Terraform. Its data sources intentionally fail if
the four zonal NEGs do not exist yet.

## 6. Publish and verify the dashboard

In another terminal:

```powershell
kubectl --context=gke_compact-buckeye-517109-u1_us-central1-a_gke-observability-cluster -n monitoring port-forward svc/monitoring-grafana 13000:80 --address=127.0.0.1
```

Then:

```powershell
.\scripts\Publish-Dashboard.ps1
.\scripts\Test-Platform.ps1 -GlobalIp 34.36.165.103
```

The publisher reads the existing Grafana admin secret only in memory. It
preserves the original dashboard, publishes a separate assessment dashboard,
and verifies every required query through Grafana's own datasource API.

The bounded traffic Job can be created with a unique name to produce known
200s/503s. It generates 120 successes and 12 intentional failures per app and
then exits. Do not repeatedly apply an already completed Job expecting it to
rerun. Global uptime checks and local canary CronJobs maintain a low-rate
stream of real successful requests in both clusters.

For actual Trace/Profiler/Error Reporting evidence, allow ingestion and profile
collection, then create a local-only tunnel in another terminal:

```powershell
kubectl --context=gke_compact-buckeye-517109-u1_us-central1-a_gke-observability-cluster -n observability-lab port-forward svc/app-b 18081:80 --address=127.0.0.1
```

Run `.\scripts\Test-Telemetry.ps1`. It retrieves the diagnostic secret only in
memory, triggers one protected exception through the encrypted Kubernetes
tunnel, and verifies stored linked traces, wall/heap profiles and the exception
group through GCP APIs. It explicitly attributes read quota to this project.
Never send the diagnostic secret to the public HTTP endpoint. Stop both
port-forwards when verification is complete.

## 7. Optional domain and WAF

Point an owned domain's A record at `34.36.165.103`, set `domain` in the edge
plan, and wait for the managed certificate to become ACTIVE before claiming
HTTPS works. Domain registration/delegation is not automated without an owner.
Request `SECURITY_POLICIES` quota before setting `enable_cloud_armor=true`.
HTTP remains enabled; an HTTPS-only redirect is a separate production hardening
decision after certificate validation.
