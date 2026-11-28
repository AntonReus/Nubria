output "users_service_url" {
  description = "Cloud Run URL for users-service; invoke it through the load balancer when configured."
  value       = google_cloud_run_v2_service.users.uri
}

output "analytics_service_url" {
  description = "Private Cloud Run URL for analytics-service."
  value       = google_cloud_run_v2_service.analytics.uri
}

output "load_balancer_ip" {
  description = "External HTTPS load balancer IP, or null when no domain_name was configured."
  value       = try(google_compute_global_address.users_lb[0].address, null)
}

output "public_subnet" {
  description = "Reserved public workload subnet; public exposure still requires an external IP and explicit firewall policy."
  value       = google_compute_subnetwork.public.name
}

output "private_subnet" {
  description = "Private service subnet used for Cloud Run direct VPC egress."
  value       = google_compute_subnetwork.services.name
}

output "artifact_registry_repository" {
  description = "Docker repository path for service images."
  value       = "${var.region}-docker.pkg.dev/${var.project_id}/${google_artifact_registry_repository.services.repository_id}"
}

output "database_connection_name" {
  description = "Cloud SQL connection name for administrative connection setup."
  value       = google_sql_database_instance.mysql.connection_name
}

output "database_password_secret" {
  description = "Secret Manager secret ID; add its first version out of band."
  value       = google_secret_manager_secret.users_db_password.secret_id
}
