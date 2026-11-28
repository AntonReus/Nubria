resource "google_project_service" "apis" {
  for_each           = local.apis
  project            = var.project_id
  service            = each.value
  disable_on_destroy = false
}

resource "google_compute_network" "main" {
  name                    = "cloud-native-vpc"
  auto_create_subnetworks = false
  depends_on              = [google_project_service.apis]
}

resource "google_compute_subnetwork" "public" {
  name                     = "cloud-native-public"
  description              = "Public workload tier; external IP exposure is controlled per resource and firewall policy."
  region                   = var.region
  network                  = google_compute_network.main.id
  ip_cidr_range            = "10.11.0.0/24"
  private_ip_google_access = false
}

resource "google_compute_subnetwork" "services" {
  name                     = "cloud-native-services"
  region                   = var.region
  network                  = google_compute_network.main.id
  ip_cidr_range            = "10.10.0.0/20"
  private_ip_google_access = true
}

resource "google_compute_global_address" "private_services" {
  name          = "cloud-native-private-services"
  purpose       = "VPC_PEERING"
  address_type  = "INTERNAL"
  prefix_length = 16
  network       = google_compute_network.main.id
}

resource "google_service_networking_connection" "private_services" {
  network                 = google_compute_network.main.id
  service                 = "servicenetworking.googleapis.com"
  reserved_peering_ranges = [google_compute_global_address.private_services.name]
  depends_on              = [google_project_service.apis]
}

resource "google_sql_database_instance" "mysql" {
  name                = "cloud-native-mysql"
  region              = var.region
  database_version    = "MYSQL_8_0"
  deletion_protection = var.database_deletion_protection

  settings {
    tier              = "db-custom-2-7680"
    availability_type = "REGIONAL"
    disk_type         = "PD_SSD"
    disk_size         = 20
    disk_autoresize   = true

    backup_configuration {
      enabled                        = true
      binary_log_enabled             = true
      transaction_log_retention_days = 7
      backup_retention_settings {
        retained_backups = 7
        retention_unit   = "COUNT"
      }
    }

    ip_configuration {
      ipv4_enabled    = false
      private_network = google_compute_network.main.id
    }
  }

  depends_on = [google_service_networking_connection.private_services]
}

resource "google_sql_database" "users" {
  name     = var.database_name
  instance = google_sql_database_instance.mysql.name
}

resource "google_secret_manager_secret" "users_db_password" {
  secret_id = "users-db-password"
  replication {
    auto {}
  }
  depends_on = [google_project_service.apis]
}

resource "google_artifact_registry_repository" "services" {
  location      = var.region
  repository_id = "services"
  description   = "Container images for the Cloud-Native Blueprint services"
  format        = "DOCKER"
  depends_on    = [google_project_service.apis]
}

resource "google_service_account" "users" {
  account_id   = "users-service"
  display_name = "Cloud Native Blueprint users service"
  depends_on   = [google_project_service.apis]
}

resource "google_service_account" "analytics" {
  account_id   = "analytics-service"
  display_name = "Cloud Native Blueprint analytics service"
  depends_on   = [google_project_service.apis]
}

resource "google_service_account" "pubsub_push" {
  account_id   = "pubsub-push"
  display_name = "Cloud Native Blueprint Pub/Sub push identity"
  depends_on   = [google_project_service.apis]
}

resource "google_project_iam_member" "users_cloudsql_client" {
  project = var.project_id
  role    = "roles/cloudsql.client"
  member  = "serviceAccount:${google_service_account.users.email}"
}

resource "google_secret_manager_secret_iam_member" "users_db_password_accessor" {
  project   = var.project_id
  secret_id = google_secret_manager_secret.users_db_password.secret_id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.users.email}"
}

resource "google_pubsub_topic" "user_events" {
  name       = "user-events"
  depends_on = [google_project_service.apis]
}

resource "google_pubsub_topic_iam_member" "users_publisher" {
  project = var.project_id
  topic   = google_pubsub_topic.user_events.name
  role    = "roles/pubsub.publisher"
  member  = "serviceAccount:${google_service_account.users.email}"
}

resource "google_cloud_run_v2_service" "analytics" {
  name                = "analytics-service"
  location            = var.region
  ingress             = "INGRESS_TRAFFIC_ALL"
  deletion_protection = true

  template {
    service_account                  = google_service_account.analytics.email
    max_instance_request_concurrency = 40
    scaling {
      max_instance_count = 10
    }

    containers {
      image = var.analytics_image
      ports {
        container_port = 8000
      }
      env {
        name  = "OTEL_SERVICE_NAME"
        value = "analytics-service"
      }
      env {
        name  = "OTEL_LOGS_EXPORTER"
        value = "none"
      }
      dynamic "env" {
        for_each = local.otel_environment
        content {
          name  = env.value.name
          value = env.value.value
        }
      }
      resources {
        limits = {
          cpu    = "1"
          memory = "512Mi"
        }
      }
      startup_probe {
        initial_delay_seconds = 5
        timeout_seconds       = 3
        period_seconds        = 10
        failure_threshold     = 12
        http_get {
          path = "/health"
        }
      }
    }
  }

  depends_on = [google_project_service.apis]
}

resource "google_cloud_run_v2_service" "users" {
  name                = "users-service"
  location            = var.region
  ingress             = local.users_ingress
  deletion_protection = true

  template {
    service_account                  = google_service_account.users.email
    max_instance_request_concurrency = 40
    scaling {
      max_instance_count = 10
    }
    vpc_access {
      egress = "PRIVATE_RANGES_ONLY"
      network_interfaces {
        network    = google_compute_network.main.id
        subnetwork = google_compute_subnetwork.services.id
      }
    }
    containers {
      image = var.users_image
      ports {
        container_port = 3000
      }
      env {
        name  = "DB_NAME"
        value = google_sql_database.users.name
      }
      env {
        name  = "DB_USER"
        value = var.database_user
      }
      env {
        name  = "DB_SOCKET_PATH"
        value = "/cloudsql/${google_sql_database_instance.mysql.connection_name}"
      }
      env {
        name  = "PUBSUB_PROJECT_ID"
        value = var.project_id
      }
      env {
        name  = "PUBSUB_TOPIC"
        value = google_pubsub_topic.user_events.name
      }
      env {
        name  = "OTEL_SERVICE_NAME"
        value = "users-service"
      }
      env {
        name = "DB_PASSWORD"
        value_source {
          secret_key_ref {
            secret  = google_secret_manager_secret.users_db_password.secret_id
            version = "latest"
          }
        }
      }
      dynamic "env" {
        for_each = local.otel_environment
        content {
          name  = env.value.name
          value = env.value.value
        }
      }
      resources {
        limits = {
          cpu    = "1"
          memory = "512Mi"
        }
      }
      startup_probe {
        initial_delay_seconds = 5
        timeout_seconds       = 3
        period_seconds        = 10
        failure_threshold     = 12
        http_get {
          path = "/health"
        }
      }
      volume_mounts {
        name       = "cloudsql"
        mount_path = "/cloudsql"
      }
    }
    volumes {
      name = "cloudsql"
      cloud_sql_instance {
        instances = [google_sql_database_instance.mysql.connection_name]
      }
    }
  }

  depends_on = [
    google_project_service.apis,
    google_project_iam_member.users_cloudsql_client,
    google_secret_manager_secret_iam_member.users_db_password_accessor,
  ]
}

resource "google_pubsub_subscription" "analytics_events" {
  name  = "analytics-events"
  topic = google_pubsub_topic.user_events.name

  push_config {
    push_endpoint = "${google_cloud_run_v2_service.analytics.uri}/events"
    oidc_token {
      service_account_email = google_service_account.pubsub_push.email
      audience              = google_cloud_run_v2_service.analytics.uri
    }
  }

  retry_policy {
    minimum_backoff = "10s"
    maximum_backoff = "600s"
  }

  depends_on = [
    google_cloud_run_v2_service_iam_member.analytics_pubsub_invoker,
    google_service_account_iam_member.pubsub_token_creator,
  ]
}

resource "google_project_service_identity" "pubsub" {
  provider = google-beta
  project  = var.project_id
  service  = "pubsub.googleapis.com"
  depends_on = [
    google_project_service.apis["pubsub.googleapis.com"],
  ]
}

resource "google_service_account_iam_member" "pubsub_token_creator" {
  service_account_id = google_service_account.pubsub_push.name
  role               = "roles/iam.serviceAccountTokenCreator"
  member             = "serviceAccount:${google_project_service_identity.pubsub.email}"
}

resource "google_cloud_run_v2_service_iam_member" "analytics_pubsub_invoker" {
  project  = var.project_id
  location = google_cloud_run_v2_service.analytics.location
  name     = google_cloud_run_v2_service.analytics.name
  role     = "roles/run.invoker"
  member   = "serviceAccount:${google_service_account.pubsub_push.email}"
}

resource "google_cloud_run_v2_service_iam_member" "users_public_invoker" {
  count    = local.load_balancer_enabled ? 1 : 0
  project  = var.project_id
  location = google_cloud_run_v2_service.users.location
  name     = google_cloud_run_v2_service.users.name
  role     = "roles/run.invoker"
  member   = "allUsers"
}

resource "google_compute_global_address" "users_lb" {
  count = local.load_balancer_enabled ? 1 : 0
  name  = "users-service-lb"
}

resource "google_compute_managed_ssl_certificate" "users" {
  count = local.load_balancer_enabled ? 1 : 0
  name  = "users-service-certificate"
  managed {
    domains = [var.domain_name]
  }
}

resource "google_compute_region_network_endpoint_group" "users" {
  count                 = local.load_balancer_enabled ? 1 : 0
  name                  = "users-service-neg"
  region                = var.region
  network_endpoint_type = "SERVERLESS"
  cloud_run {
    service = google_cloud_run_v2_service.users.name
  }
}

resource "google_compute_backend_service" "users" {
  count                 = local.load_balancer_enabled ? 1 : 0
  name                  = "users-service-backend"
  protocol              = "HTTPS"
  load_balancing_scheme = "EXTERNAL_MANAGED"
  backend {
    group = google_compute_region_network_endpoint_group.users[0].id
  }
}

resource "google_compute_url_map" "users" {
  count           = local.load_balancer_enabled ? 1 : 0
  name            = "users-service-url-map"
  default_service = google_compute_backend_service.users[0].id
}

resource "google_compute_target_https_proxy" "users" {
  count            = local.load_balancer_enabled ? 1 : 0
  name             = "users-service-https-proxy"
  url_map          = google_compute_url_map.users[0].id
  ssl_certificates = [google_compute_managed_ssl_certificate.users[0].id]
}

resource "google_compute_global_forwarding_rule" "users" {
  count                 = local.load_balancer_enabled ? 1 : 0
  name                  = "users-service-https"
  target                = google_compute_target_https_proxy.users[0].id
  ip_address            = google_compute_global_address.users_lb[0].id
  port_range            = "443"
  load_balancing_scheme = "EXTERNAL_MANAGED"
}
