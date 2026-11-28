# Security model and operational checklist

## Controls in this template

- Cloud Run runs as separate service accounts. The users identity receives Cloud SQL client access, Pub/Sub publisher access on its topic, and accessor access only to the database-password secret.
- Pub/Sub push uses a dedicated service account and an OIDC token; that identity receives `roles/run.invoker` only for `analytics-service`.
- Cloud SQL has no public IPv4 address and connects through private networking.
- Terraform creates the secret resource but does not manage its value. CI authentication uses GitHub Actions Workload Identity Federation instead of a service-account key.
- CI runs npm audit and Trivy high/critical container image scans.
- Analytics validates the Pub/Sub push envelope and event schema before processing.

## Required before a real production deployment

- Configure GitHub's protected `production` environment, restrict deployment branches, and require human approval.
- Restrict the Workload Identity Federation provider to the intended GitHub repository and workflow identity; grant the deployer only the roles needed to deploy this stack.
- Protect the Terraform state bucket with uniform bucket-level access, versioning, and narrowly scoped IAM. State can contain sensitive infrastructure metadata.
- Store a strong database password in Secret Manager, rotate it, and grant access only to the users runtime identity.
- Add end-user authentication, authorization, rate limiting, and abuse protection before exposing `POST /users` publicly. Cloud Run invoker permissions alone do not authenticate application users.
- Define alerting, retention, backup/restore drills, incident response, and a cost budget for the target environment.
- Consider a transactional outbox and idempotent event processing before adding business-critical event side effects.

Local Compose passwords and the local Pub/Sub emulator are development-only. In Compose, `/events` is reachable on the private container network without Cloud Run IAM; do not expose it directly. Do not reuse local values or trust the emulator as a substitute for validating production IAM and delivery behavior.
