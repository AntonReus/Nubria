variable "project_id" {
  description = "Google Cloud project ID."
  type        = string
}

variable "region" {
  description = "Region for Cloud Run, Cloud SQL, and Artifact Registry."
  type        = string
  default     = "us-central1"
}

variable "users_image" {
  description = "Immutable container image URI for users-service."
  type        = string
}

variable "analytics_image" {
  description = "Immutable container image URI for analytics-service."
  type        = string
}

variable "domain_name" {
  description = "Optional DNS name for the public HTTPS load balancer. Empty keeps users-service private."
  type        = string
  default     = ""
}

variable "database_name" {
  description = "Cloud SQL database name."
  type        = string
  default     = "users"
}

variable "database_user" {
  description = "Application database username created separately in MySQL."
  type        = string
  default     = "users_app"
}

variable "otel_exporter_otlp_endpoint" {
  description = "Optional OTLP/HTTP collector endpoint reachable from Cloud Run, without a trailing slash."
  type        = string
  default     = ""
}

variable "database_deletion_protection" {
  description = "Protect the Cloud SQL instance from accidental deletion."
  type        = bool
  default     = true
}

locals {
  apis = toset([
    "artifactregistry.googleapis.com",
    "cloudresourcemanager.googleapis.com",
    "compute.googleapis.com",
    "iam.googleapis.com",
    "iamcredentials.googleapis.com",
    "logging.googleapis.com",
    "monitoring.googleapis.com",
    "pubsub.googleapis.com",
    "run.googleapis.com",
    "secretmanager.googleapis.com",
    "servicenetworking.googleapis.com",
    "sqladmin.googleapis.com",
  ])

  otel_environment = var.otel_exporter_otlp_endpoint == "" ? [
    { name = "OTEL_TRACES_EXPORTER", value = "none" },
    { name = "OTEL_METRICS_EXPORTER", value = "none" },
    ] : [
    { name = "OTEL_EXPORTER_OTLP_ENDPOINT", value = var.otel_exporter_otlp_endpoint },
    { name = "OTEL_TRACES_EXPORTER", value = "otlp" },
    { name = "OTEL_METRICS_EXPORTER", value = "otlp" },
  ]

  load_balancer_enabled = var.domain_name != ""
  users_ingress         = local.load_balancer_enabled ? "INGRESS_TRAFFIC_INTERNAL_LOAD_BALANCER" : "INGRESS_TRAFFIC_ALL"
}
