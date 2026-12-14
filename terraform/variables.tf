variable "project_id" {
  type = string
}
variable "region" {
  type    = string
  default = "us-central1"
}
variable "zone" {
  type    = string
  default = "us-central1-a"
}
variable "cluster_name" {
  type    = string
  default = "gke-observability-cluster"
}
variable "secondary_region" {
  type    = string
  default = "us-east1"
}
variable "secondary_zone" {
  type    = string
  default = "us-east1-b"
}
