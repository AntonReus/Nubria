# Blueprint de Arquitectura Cloud-Native

Template cloud-native de referencia para mostrar cómo llevar dos microservicios desde desarrollo local hasta una infraestructura GCP reproducible. Combina arquitectura hexagonal, eventos, Terraform, CI/CD con identidad federada y observabilidad.

> **Alcance:** el stack local y las validaciones automatizadas están diseñados para ejecutarse de extremo a extremo. El despliegue GCP es una plantilla documentada y requiere configurar una cuenta/proyecto; este repositorio no afirma tener un entorno cloud público desplegado.

## Qué demuestra

- Diseño de servicios desacoplados en TypeScript/Node.js y Python/FastAPI.
- Persistencia MySQL y comunicación asíncrona con Pub/Sub.
- Infraestructura GCP reproducible con Terraform y permisos por servicio.
- CI con pruebas, auditoría de dependencias, escaneo de contenedores y prueba integrada local.
- Observabilidad basada en logs y OpenTelemetry.

## Arquitectura

```mermaid
flowchart LR
    Client[Cliente HTTP] -->|POST /users| Users[users-service<br/>Node.js + TypeScript]
    Users -->|crear usuario| MySQL[(MySQL / Cloud SQL privada)]
    Users -->|user.created| PubSub{{Pub/Sub}}
    PubSub -->|push autenticado| Analytics[analytics-service<br/>Python + FastAPI]
    Analytics -->|log estructurado| Logs[Cloud Logging]
    Users -. OTLP .-> OTel[OpenTelemetry Collector]
    Analytics -. OTLP .-> OTel
    OTel -. local .-> Debug[Consola debug]
    Users -. GCP .-> Monitoring[Cloud Monitoring]
    Analytics -. GCP .-> Monitoring
    LB[Balanceador HTTPS opcional] --> Users
```

Consulta [docs/architecture.md](./docs/architecture.md) para el flujo, las decisiones y las limitaciones conocidas, y [docs/security.md](./docs/security.md) para el modelo de seguridad.

### Componentes

- `users-service`: API HTTP y adaptadores MySQL y Pub/Sub.
- `analytics-service`: receptor HTTP para mensajes push de Pub/Sub; Cloud Run aplica IAM en GCP.
- `infra/terraform`: VPC con subredes separadas por tier, acceso privado a servicios, Cloud SQL, Secret Manager, Pub/Sub, cuentas de servicio, Cloud Run y balanceador HTTPS opcional.
- `.github/workflows`: validaciones de pull request y despliegue manual con aprobación de entorno.

## Requisitos

- Docker y Docker Compose.
- Node.js 22.15+ y npm para desarrollo local.
- Python 3.12+ para desarrollo local.
- Terraform 1.6+ y Google Cloud CLI para desplegar.

## Ejecutar y probar localmente

```powershell
Copy-Item .env.example .env
docker compose up --build --detach
```

La API queda en `http://localhost:3000` (configurable con `USERS_PORT` si el puerto está ocupado). Para crear un usuario:

```powershell
Invoke-RestMethod -Method Post -Uri http://localhost:3000/users `
  -ContentType 'application/json' `
  -Body '{"email":"dev@example.com","name":"Dev"}'
```

El servicio crea el esquema al iniciar. Pub/Sub Emulator entrega el evento al receptor de analítica; los servicios exportan trazas y métricas al collector local. El collector registra los datos recibidos en su salida de consola.

Endpoints: `GET /health`, `GET /ready` y `POST /users`. El endpoint de analítica `/events` está destinado al push autenticado de Pub/Sub, no a llamadas de clientes.

Prueba el flujo completo (health/readiness, escritura MySQL, rechazo de duplicados y entrega del evento a Analytics):

```powershell
node scripts/smoke-test.mjs
```

Al terminar, detén los servicios con `docker compose down`. Los datos locales de MySQL se conservan en el volumen nombrado; usa `docker compose down --volumes` solo si quieres borrarlos.

## Despliegue en GCP

1. Crea un proyecto GCP y configura Application Default Credentials:

   ```sh
   gcloud auth application-default login
   gcloud config set project PROJECT_ID
   ```

2. Crea un bucket GCS dedicado para el estado, habilita versionado y limita su IAM al equipo/deployer de infraestructura. El bucket debe existir antes de inicializar Terraform:

   ```sh
   gcloud storage buckets create gs://STATE_BUCKET \
     --project=PROJECT_ID --location=us-central1 --uniform-bucket-level-access
   gcloud storage buckets update gs://STATE_BUCKET --versioning
   ```

   Inicializa el backend remoto:

   ```sh
   cd infra/terraform
   terraform init -backend-config="bucket=STATE_BUCKET" -backend-config="prefix=cloud-native-blueprint"
   ```

3. Crea el Artifact Registry y las APIs/recursos base antes de publicar imágenes:

   ```sh
   terraform apply -target=google_artifact_registry_repository.services \
     -var="project_id=PROJECT_ID" \
     -var="users_image=us-docker.pkg.dev/cloudrun/container/hello" \
     -var="analytics_image=us-docker.pkg.dev/cloudrun/container/hello"
   ```

4. Construye y publica ambas imágenes en el repositorio `services` de Artifact Registry, usando etiquetas inmutables (por ejemplo, el SHA del commit). Configura las variables `users_image` y `analytics_image` con las referencias completas.

5. Aplica la infraestructura:

   ```sh
   terraform apply \
     -var="project_id=PROJECT_ID" \
     -var="users_image=REGION-docker.pkg.dev/PROJECT_ID/services/users:TAG" \
     -var="analytics_image=REGION-docker.pkg.dev/PROJECT_ID/services/analytics:TAG"
   ```

6. Crea el usuario de aplicación en MySQL usando Cloud SQL Studio o una conexión administrativa segura. No uses la cuenta `root` desde el servicio. Otorga solo los permisos necesarios en la base `users` (por ejemplo `SELECT`, `INSERT`, `UPDATE`, `DELETE`, `CREATE` e `INDEX`) y carga en el secreto la misma contraseña que configures como `USERS_DB_PASSWORD` en GitHub:

   ```sh
   printf '%s' 'CONTRASEÑA_SEGURA' | gcloud secrets versions add users-db-password --data-file=-
   ```

   El secreto se crea vacío intencionalmente: su valor nunca se guarda en Terraform ni en el repositorio. La cuenta de ejecución de `users-service` solo recibe acceso de lectura al secreto.

7. El acceso a Cloud Run permanece privado por defecto. Para habilitar el balanceador público HTTPS, proporciona un dominio que controles y crea un registro DNS A apuntando a la IP que entrega Terraform:

   ```sh
   terraform apply -var="project_id=PROJECT_ID" \
     -var="users_image=..." -var="analytics_image=..." \
     -var="domain_name=api.example.com"
   ```

   El certificado administrado puede tardar en aprovisionarse después de que DNS apunte a la IP. Sin `domain_name`, los servicios no permiten invocaciones anónimas. Pub/Sub usa una cuenta de servicio dedicada y OIDC para invocar únicamente `analytics-service`.

### GitHub Actions

El workflow `deploy.yml` es manual y requiere configurar Workload Identity Federation (sin claves JSON), la variable de repositorio `GCP_PROJECT_ID`, `GCP_WORKLOAD_IDENTITY_PROVIDER` y `GCP_DEPLOYER_SERVICE_ACCOUNT`, además del entorno protegido `production`. El job crea Artifact Registry si hace falta, publica imágenes escaneadas y aplica Terraform. Define aprobación, ramas permitidas y secretos de entorno en GitHub. No habilites `terraform apply` desde pull requests no confiables.

El despliegue necesita preparar una vez el usuario SQL con sus permisos y configurar `USERS_DB_PASSWORD` en GitHub con la contraseña correspondiente. El primer intento del workflow crea la base, secreto y Artifact Registry; si el usuario aún no existe, el job se detiene para que puedas crearlo en Cloud SQL Studio, y luego puedes volver a ejecutarlo. Configura `OTEL_EXPORTER_OTLP_ENDPOINT` en Terraform cuando tengas un collector OTLP accesible desde Cloud Run; de forma predeterminada Cloud Run envía logs y métricas nativas a Cloud Logging/Monitoring y la exportación OTLP queda desactivada.

## Calidad y seguridad

- `npm test` y `npm run build` en el servicio TypeScript.
- `pytest` y Ruff en el servicio Python.
- Terraform format/validate en CI.
- Escaneo Trivy de imágenes antes del despliegue.
- Prueba end-to-end en CI usando Docker Compose, MySQL y el emulador Pub/Sub.
- IAM por servicio, Cloud SQL con IP privada, secreto fuera del estado y despliegue CI con OIDC.
- No se incluye autenticación de usuarios finales. Añade identidad/autorización de negocio antes de exponer una API pública; el balanceador no sustituye esa capa.
- Cloud SQL usa alta disponibilidad regional y protección contra borrado de forma predeterminada; ajusta tamaño/costo para desarrollo. En GCP, una subred no es pública por sí sola: la exposición requiere una IP externa y reglas de firewall explícitas.

Comandos de validación local:

```sh
cd services/users && npm ci && npm audit --audit-level=high && npm test && npm run build
cd ../analytics && pip install -r requirements-dev.txt
ruff check app tests && pytest
cd ../.. && docker compose up --build --detach
node scripts/smoke-test.mjs
docker compose down
```

El workflow de CI ejecuta estas verificaciones en trabajos separados y agrega escaneo de imágenes de contenedor.

## Estructura

```text
services/
  users/       # Node.js + TypeScript, hexagonal
  analytics/   # Python + FastAPI, hexagonal
infra/terraform/
observability/otel-collector-config.yaml
.github/workflows/
```
