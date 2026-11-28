# Architecture and design notes

## Service boundaries

| Service | Responsibility | Inbound adapter | Outbound adapters |
| --- | --- | --- | --- |
| `users-service` | Validate and persist users; publish `user.created` | HTTP (`/users`, `/health`, `/ready`) | MySQL, Google Pub/Sub |
| `analytics-service` | Validate and process user-created events | Pub/Sub push (`/events`) | Structured application logs |

Application logic depends on ports rather than on HTTP, SQL, or Pub/Sub implementations. The `users` table is owned by `users-service`; Analytics consumes an event contract and does not query that database.

## Create-user flow

1. The HTTP adapter validates the request shape and delegates to `CreateUser`.
2. The domain normalizes and validates the email/name and assigns an ID.
3. The MySQL adapter persists the user.
4. The Pub/Sub adapter publishes a versionable event payload with `eventId`, `eventType`, `occurredAt`, and `data`.
5. Pub/Sub push delivers a base64-encoded envelope to Analytics, which validates and logs the event.

## Key decisions

- **Cloud Run instead of GKE:** the services are stateless HTTP workloads; Cloud Run reduces cluster operations for this template. GKE becomes relevant when workloads need Kubernetes APIs, custom scheduling, or richer cluster-level controls.
- **Pub/Sub push instead of direct service-to-service calls:** the producer does not need Analytics to be available synchronously. Delivery is asynchronous and retryable; consumers must tolerate duplicate delivery.
- **Cloud SQL with private IP:** application database traffic stays on private networking. The users service uses a dedicated service account and Secret Manager access rather than a committed password.
- **Cloud Run private by default:** the analytics receiver is invoked by a dedicated Pub/Sub push identity. Public user traffic is an explicit optional load-balancer configuration, not an implicit service default.
- **OpenTelemetry locally, native GCP telemetry in cloud:** local Compose routes OTLP to the collector; GCP logs and metrics use Cloud Logging/Monitoring by default. A remote OTLP collector is opt-in.

## Reliability boundaries and next steps

- User persistence and event publication are currently two sequential operations, not one atomic transaction. A Pub/Sub failure after a successful database insert can leave a persisted user without a published event. A transactional outbox is the recommended next step for workloads that require guaranteed event publication.
- Pub/Sub provides at-least-once delivery. Analytics should be idempotent before adding side effects or durable processing.
- Analytics currently demonstrates event validation and structured logging; it is a foundation for analytics/ML work, not a production analytics store or model-serving system.
- The local smoke test verifies the API, MySQL persistence, duplicate conflict response, and event delivery through the Pub/Sub emulator.

## Deployment assumptions

The Terraform configuration provisions GCP resources, but project setup, Workload Identity Federation, the remote state bucket, and the application SQL user require operator configuration. The optional public load balancer exposes the users service; add application-level authentication and authorization before treating it as a production API.
