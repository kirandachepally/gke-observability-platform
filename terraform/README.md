# Infrastructure as code

Two independent Terraform states are stored in the versioned, non-public bucket
`gke-platform-state-compact-buckeye-517109-u1`:

- `foundation`: VPC/subnets, clusters/node pools, NAT, IAM, logging, registry,
  application secret metadata and the state bucket.
- `edge`: global IP, four discovered pod NEGs, backend services, URL routing,
  health checks, uptime checks and optional TLS/Cloud Armor.

```powershell
$env:GOOGLE_OAUTH_ACCESS_TOKEN = gcloud auth print-access-token
terraform '-chdir=terraform' init '-backend-config=bucket=gke-platform-state-compact-buckeye-517109-u1' '-backend-config=prefix=foundation'
terraform '-chdir=terraform' plan '-var=project_id=compact-buckeye-517109-u1' '-out=reviewed.tfplan'
terraform '-chdir=terraform' apply reviewed.tfplan
terraform '-chdir=terraform\edge' init '-backend-config=bucket=gke-platform-state-compact-buckeye-517109-u1' '-backend-config=prefix=edge'
terraform '-chdir=terraform\edge' plan '-var=project_id=compact-buckeye-517109-u1' '-out=reviewed.tfplan'
```

The deployment uses the fixed assessment zones `us-central1-a` and `us-east1-b`.
Changing zones also requires reconciling edge NEG discovery and manifests.

## Existing environment safety

Import blocks adopt the original primary resources. Destruction protection
remains enabled. Existing primary node configuration, DNS and detailed
monitoring settings are intentionally preserved rather than forcing a node
rollout. The imported node pool's empty placement/queued-provisioning fields are
ignored because normalizing those API-returned blocks would force replacement.
Autoscaling owns node counts after deployment.

Do not delete the remote state or import the same resources into another state.
Never disable `prevent_destroy` simply to make a plan succeed. IAM permission
changes must be distinguished from actual cluster/subnet/data destruction.

## Reproducing in a different, empty project

The project, billing and APIs are prerequisites. Names, IAM annotations and SQL
project IDs in this assessment repository are project-specific and must be
changed consistently. Remove the existing-environment import blocks from
`imports.tf` and `logging.tf` when those resources do not exist.

Bootstrap the state bucket and Cloud Build source bucket before remote init.
Enable versioning, uniform access and public-access prevention on the state
bucket; import it into `google_storage_bucket.state` rather than attempting to
create a second bucket. The Cloud Build source/log bucket is used by a dedicated
builder with bucket-scoped Storage Admin, repository-scoped Artifact Registry
Writer, and project Log Writer. Application identities cannot write images.

Apply foundation, build the image and seed the diagnostic secret version,
install monitoring and deploy applications, and only then apply edge. Helm and
Kubernetes are declarative deliverables applied separately, not misrepresented
as Terraform-managed releases.

The older South America subnet, default VPC, existing Logging sink and historic
Grafana dashboards are intentionally left untouched.
