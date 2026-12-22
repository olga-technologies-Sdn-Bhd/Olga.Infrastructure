# OLGA Connect Azure infrastructure

Terraform project for isolated OLGA Connect development and production environments. GitHub uses `dev` and `prd`; Terraform retains its established internal values `dev` and `prod`.

GitHub Actions validation, planning, deployment, environment setup, and incident guidance are documented in [docs/TERRAFORM_CI_CD.md](docs/TERRAFORM_CI_CD.md). The Core worker, chat messaging, realtime, push, credential handoff, and configuration matrix are in [docs/CORE_CHAT_INFRASTRUCTURE.md](docs/CORE_CHAT_INFRASTRUCTURE.md). Microsoft Entra External ID Email OTP and Google setup is documented in [docs/ENTRA_EXTERNAL_ID.md](docs/ENTRA_EXTERNAL_ID.md), the independent Apple federation workflow is documented in [docs/APPLE_EXTERNAL_ID.md](docs/APPLE_EXTERNAL_ID.md), Twilio Verify phone authentication is documented in [docs/TWILIO_VERIFY.md](docs/TWILIO_VERIFY.md), and the mobile integration steps are in [docs/MOBILE_ENTRA_EXTERNAL_ID.md](docs/MOBILE_ENTRA_EXTERNAL_ID.md). Member session deployment and security follow-up are covered in the [Core infrastructure runbook](docs/CORE_CHAT_INFRASTRUCTURE.md#authentication-and-security).

## Provisioned baseline

- Resource group, mandatory tags, monthly budget alerts
- Log Analytics and Application Insights
- Azure Container Registry with managed-identity image pulls
- VNet-integrated Container Apps and private-endpoint subnets
- PostgreSQL 17 Flexible Server with private application connectivity, IP-restricted DBeaver access, Microsoft Entra administration, 7-day development backup, `vector`, and `pg_stat_statements`
- Private Key Vault and Blob Storage with purpose-specific containers
- Optional Service Bus Standard integration topic, filtered Core subscription, and consumed work queue with duplicate detection and dead-letter behavior
- Core and NLP APIs with external HTTPS ingress
- Always-on NLP PostgreSQL polling worker with managed-identity access to ACR, Key Vault, and Azure OpenAI
- Dedicated Core outbox/completion/content-scan worker with its own managed identity when Service Bus is enabled
- Standard chat services using Service Bus, SignalR, Notification Hubs, and Content Safety, plus Defender for Storage on-upload malware scanning in supported Storage regions; optional Azure OpenAI, API Management, and Static Web Apps
- Optional Twilio Verify SMS configuration for Core using externally provisioned, versionless Key Vault secret references

## Prerequisites

- Terraform 1.9 or later
- Azure CLI authenticated to the target tenant
- An approved Azure subscription and deployment region
- Contributor plus User Access Administrator permissions for the initial deployment
- Remote-state storage bootstrapped once

Terraform grants every principal listed for the active environment in `platform_administrator_principal_ids_by_environment` resource-group `Contributor` plus the data-plane roles required by the provisioned services: monitoring read, ACR push/delete, Key Vault administration, Blob data ownership, and—when enabled—Service Bus, Content Safety, Azure OpenAI, SignalR, and Notification Hubs administration. PostgreSQL data access remains controlled by `postgres_access_by_environment.entra_admin`. These assignments do not bypass private endpoints, service firewalls, or IP allowlists. The Terraform deployment identity needs `User Access Administrator` (or `Owner`) to create the assignments.

## First development deployment

For local deployment, create `olga-connect-dev.auto.tfvars` with the required non-secret values declared in `variables.tf`. Terraform loads this file automatically, and Git ignores it.

External tenant creation is included in `bootstrap/external-tenant`. The manual **External ID - Plan Initial Dev Tenant Creation** workflow performs a guarded plan; Microsoft requires the initial tenant creation apply to use a delegated user token, so that one-time apply runs locally. After the tenant exists, the protected **External ID - Configure Google Provider** workflow uses an environment-specific GitHub OIDC application to create or rotate the Google provider and associate it with the existing customer user flow through Microsoft Graph. It verifies that Email OTP remains associated and does not run Terraform or modify the existing applications, service principals, owners, attributes, or native-authentication settings. The Google secret is read only from the matching GitHub Environment secret and never enters Terraform. Production uses an independent tenant, OIDC identity, Google credential, and GitHub Environment configuration.

The separate protected **External ID - Configure Apple Provider** workflow creates or rotates only Apple and adds it to that environment's existing customer user flow. It records and verifies preservation of every current provider association, consumes the `.p8` key only from the matching GitHub Environment secret, and does not rerun or depend on Google. Dev and prd use independent Apple Service IDs and signing credentials; see [docs/APPLE_EXTERNAL_ID.md](docs/APPLE_EXTERNAL_ID.md).

Twilio Verify is disabled by default. Before enabling it in dev, store the API key secret and OLGA signing key as protected secrets in the `dev` GitHub Environment and run **Twilio Verify - Configure Key Vault Credentials** from `develop`. The workflow writes new versions under the two exact Key Vault names documented in [docs/TWILIO_VERIFY.md](docs/TWILIO_VERIFY.md) without printing or passing their values to Terraform. Then set the non-secret Account SID, API Key SID, Verify Service SID, and runtime settings in the `TWILIO_VERIFY` JSON object in the `dev-plan` GitHub Environment. Terraform never accepts or creates secret credential values.

```powershell
.\scripts\bootstrap-state.ps1 `
  -SubscriptionId 'e0bb013f-a8af-4d60-9c5b-0140b361f257' `
  -Location 'malaysiawest' `
  -Environment 'dev' `
  -StorageAccountName '<globally-unique-state-account>' > backend.hcl

# Create olga-connect-dev.auto.tfvars and fill its required non-secret values.

terraform init -backend-config=backend.hcl
terraform fmt -recursive
terraform validate
terraform plan -out=dev.tfplan
terraform apply dev.tfplan
```

The initial dev configuration uses a $150 monthly budget with alerts at 50%, 80%, and 100% of actual spend plus 100% of forecasted spend; a December 1, 2026 review date; PostgreSQL `B_Standard_B1ms`; 32 GiB database storage; and 0.1 GB/day telemetry caps. Azure OpenAI, NLP application delivery, and the Free-tier admin Static Web App are enabled. The standard chat platform provisions Service Bus, SignalR, Notification Hubs, and Content Safety by default; API Management remains optional.

The first apply uses Microsoft's public Container Apps bootstrap image. Application repositories own subsequent immutable image revisions; Terraform owns identities, secrets, registry authentication, ingress, and ports. Core and NLP are independently configurable and both use port `8080` by default:

```hcl
core_application_delivery_enabled = true
core_health_probes_enabled         = true
core_api_min_replicas              = 0
nlp_application_delivery_enabled  = true
nlp_health_probes_enabled          = true
nlp_api_min_replicas               = 0
```

The infrastructure apply creates one deployment identity per repository and trusts only that repository's immutable subject for the matching GitHub Environment. Core and NLP receive `AcrPush`. The Core deployment identity receives `Container Apps Contributor` scoped only to the Core API, while the NLP deployment identity receives `Container Apps Contributor` scoped separately to both the NLP API and NLP worker. The database deployment identity receives `Container Apps Jobs Operator` scoped only to the migration job. After apply, copy each corresponding deployment identity client-ID output to that repository's GitHub Environment as `AZURE_CLIENT_ID`.

The Core and NLP images expose `/health` and `/ready` on port `8080`, so Terraform enables both liveness and database-readiness probes by default. Keep these probes enabled for future releases; a new revision must not receive traffic or remain active when its process or PostgreSQL dependency is unhealthy.

When minimum replica values are omitted, dev keeps one Core API replica warm and lets the NLP API scale to zero. Both production APIs default to two replicas for availability. In production, Core scales to five replicas at 50 concurrent requests per replica with 0.5 vCPU/1 GiB each, and NLP scales to five at 25 concurrent requests per replica with 1 vCPU/2 GiB each. Service Bus also creates a separate Core worker with a default of one replica in dev and two in production.

The NLP worker runs one replica at 0.25 vCPU/0.5 GiB in dev and two replicas at 1 vCPU/2 GiB each in production.

SignalR per-message diagnostics are off by default in dev and on in production. Connectivity logs and application logging still run. SignalR and Service Bus export resource logs to Log Analytics. Their platform metrics are available in Azure Monitor Metrics Explorer and feed the production metric alerts directly. Use the GitHub Environment variable `SIGNALR_MESSAGING_LOGS_ENABLED` (Terraform `signalr_messaging_logs_enabled`) to override the default, for example to investigate delivery in dev. Check billable ingestion and diagnostic dependencies before changing production logging.

Production also uses a zone-redundant Container Apps environment, Premium zone-redundant ACR, ZRS Blob Storage, and PostgreSQL General Purpose compute with 128 GiB storage, automatic storage growth, and 35-day retention. The production PostgreSQL standby is disabled by default for the MVP cost baseline and can be restored with `postgres_prod_high_availability_enabled`; geo-redundant backup remains separately configurable and disabled in Malaysia West because Azure does not support it there. The production resource-group budget is $700 per month with the same actual and forecast alerts as dev. Production telemetry retains 90 days, has a 5-GB daily cap with full sampling, and alerts the configured `budget_alert_emails` recipients for replica loss, container CPU/memory pressure, and PostgreSQL CPU/memory/storage pressure. Confirm SKU and availability-zone support in the selected Azure region during the reviewed production plan.

The Core and NLP APIs have external HTTPS ingress. Member session authentication is mandatory in dev and prd, with no deployment toggle. Deploy database migration 024 and the session-enabled mobile client with the Core/NLP release; see [member session deployment](docs/CORE_CHAT_INFRASTRUCTURE.md#member-session-deployment). Admin authentication is configured independently through `admin_identity` and applies only to `/v1/admin/*` and `/v1/platform-admin/*`.

The API URL outputs use each Container App's stable ingress hostname rather than a revision-specific hostname, so application releases do not change the published URL. They remain available with:

```powershell
terraform output -raw core_swagger_url
terraform output -raw nlp_swagger_url
```

## Admin portal deployment

The admin portal is a React/Vite client-side SPA, so Azure Static Web Apps hosts it without a long-running App Service plan or a container image. The Static Web Apps region is configured separately from the primary workload region; development uses `eastasia` and the Free plan. The production example uses the Standard plan so an SLA and network restrictions can be adopted without changing hosting technology.

After the infrastructure apply, retrieve the site values:

```powershell
terraform output -raw admin_static_web_app_name
terraform output -raw admin_static_web_app_url
```

Use the URL, or the approved custom-domain origin, as `admin_identity.redirect_uri` and the Microsoft Entra SPA redirect origin. Infrastructure injects that configured origin and the Static Web App default origin into Core CORS. In the admin portal repository's matching GitHub Environment, set `ADMIN_API_BASE_URL`, the `ADMIN_AUTH_*` variables, and `AZURE_STATIC_WEB_APPS_API_TOKEN`. Retrieve the deployment token from the Static Web App in Azure Portal; do not store it in Terraform variables, outputs, or source control. The portal's existing deployment workflow builds once, writes the environment-specific `config.json` and security policy, and uploads `dist` to this resource.

Do not treat the portal's client-side MSAL role check as authorization. Olga.Core validates the admin access token and requires `Olga.PlatformAdmin` or `Olga.CommunityAdmin` plus the configured scope on `/v1/admin/*`; `/v1/platform-admin/*` requires `Olga.PlatformAdmin`. The database remains authoritative for principal status and community access. Populate `admin_identity` and the matching portal `ADMIN_AUTH_*` values before enabling the portal.

The application images must serve Swagger at `/swagger/index.html`. Development deployments already set `ASPNETCORE_ENVIRONMENT=Development`; if an application restricts Swagger to Development, keep that restriction explicit in the application repository before exposing a production deployment.

Do not use application deployment identities for Terraform or at runtime. The Container Apps continue to use `id-olga-core-<environment>` and `id-olga-nlp-<environment>` for ACR pull and Key Vault access.

## Database deployment

PostgreSQL uses a private endpoint for Container Apps and the database migration job. Direct DBeaver administration is enabled only for the exact `/32` addresses declared per environment in `postgres-access.auto.tfvars`; there is no broad Azure-services firewall exception. Key Vault accepts the same `/32`; platform administrators receive Key Vault data-plane administration, while the PostgreSQL administrator retains explicit read access to the `postgresql-connection` secret. Use its `olga_migration_admin` credentials for unrestricted OLGA schema administration, including table and procedure DDL and DML. Microsoft Entra database authentication remains enabled for future identity-based access. Update the firewall entry and re-apply Terraform whenever the administrator's public IP changes.

The database delivery job reads the migration-administrator connection from the private Key Vault through its dedicated managed identity; GitHub never receives the database password. Fresh environments use the database repository's generated full-setup script, which includes the v3.2 admin/community schema. Existing v3.0 environments run `migrations/010_v3_0_to_v3_1_admin_community.sql`, deploy the matching community-aware Core API and worker, and then run `migrations/011_v3_1_to_v3_2_admin_community_contract.sql`. Later manual database changes remain an operator responsibility and must be recorded as reviewed SQL before production execution.

Changing the already-created dev server from delegated-subnet networking to this private-endpoint/public-firewall model requires PostgreSQL replacement. Back up any required dev data and inspect the saved Terraform plan for the server replacement before approving apply. Production uses the same private-endpoint, exact-IP firewall, Entra administrator, and single-secret authorization model; replace the current administrator/IP values before creating prod if its approved operator or egress IP differs.

## Application readiness

- Core API expects port `8080`, `/health`, `/ready`, `ConnectionStrings__PostgreSql`, and `ServiceAuthorization__Token`.
- Core worker expects the exact Service Bus and Blob settings documented in `docs/CORE_CHAT_INFRASTRUCTURE.md`; it is a separate Container App and identity from the NLP worker.
- NLP API expects the same probes and secrets. It uses `EmbeddingProvider=Azure` and `EmbeddingProcessing__Mode=Queued`; evaluation endpoints retain direct managed-identity access to Azure OpenAI.
- NLP API and worker use `AzureOpenAI__ModelVersion` for the stable application model identifier stored in `nlp.nlp_model_version`. This is distinct from `azure_openai_model_version`, which selects the Azure model catalog version.
- The NLP worker polls PostgreSQL and uses the same private Azure OpenAI endpoint with its own managed identity.
- API Management is not enabled by default; enable it after the OpenAPI import, OIDC validation, throttling, and policy configuration are defined.

## Mobile identity boundary

Microsoft Entra External ID continues to own Email OTP, Google and Apple federation, and the tokens issued for those methods. Twilio Verify owns SMS OTP generation, delivery, and verification only. OLGA Core owns phone-identity linking and issues the separate OLGA access and refresh tokens after successful phone possession verification. Terraform does not store provider credentials, OTPs, access tokens, refresh tokens, authorization codes, or customer identities.

Phone authentication is not complete in infrastructure alone. The Core application must implement the versioned send/check endpoints, idempotency, throttling, Twilio calls, phone-identity linking, and OLGA token issuance. The database repository must add the reviewed migrations for normalized phone identities and refresh-token/session persistence before the feature is exposed to customers.

### React Native / Expo authentication handoff

The mobile application uses Microsoft Entra's browser-delegated Authorization Code flow with PKCE for Email OTP, Google, and Apple. A generic action opens the hosted chooser; optional provider-specific actions use `domain_hint=google` or `domain_hint=apple` against the same Entra authorization endpoint. All methods return through the same registered callback and token exchange. Do not add direct Google or Apple SDKs.

The mobile build needs only the environment's non-secret Entra client ID, tenant ID, authority, redirect URI, and API scope. It must never contain the Google secret, Apple Service ID, Apple provider object ID, Team ID, Key ID, `.p8` key, OTPs, authorization codes, or tokens. Use an Expo development or standalone build for callback testing because Expo Go cannot claim the required custom scheme.

The complete runtime values, Expo configuration, `useEntraLogin` hook, provider routing contract, refresh/sign-out behavior, and physical-device verification checklist are maintained in [docs/MOBILE_ENTRA_EXTERNAL_ID.md](docs/MOBILE_ENTRA_EXTERNAL_ID.md).

Member/mobile Core routes and the NLP API require verified member sessions in every environment. `X-Member-Id` and default-member identity selection are not accepted authentication. Admin routes retain their separate workforce JWT boundary. Verify the deployed applications reject unauthenticated member requests as part of the coordinated release.

## Infrastructure decisions

- Terraform is the sole owner of Azure resources in this environment; Portal edits must be reconciled into code.
- Each environment uses an isolated resource group, state key, PostgreSQL server, identities, and secrets.
- PostgreSQL, Blob Storage, and Key Vault use private networking; runtime services enter through the Container Apps VNet.
- GitHub Actions authenticates with OIDC. Stored Azure client secrets are prohibited.
- Database schema deployment is a separate gated operation; API startup never performs DDL.
- Development and production examples provision private Azure OpenAI and configure queued NLP
  processing with `text-embedding-3-small`; fake inline embeddings are local-development behavior,
  not the deployed baseline.
- API Management remains feature-gated. Azure OpenAI and the admin site remain configurable, but
  the reviewed development and production examples enable them.
- The initial database password enables schema bootstrap. Replace runtime database password use with Entra workload authentication before production.
- Exactly two deployment environments are supported externally: `dev` and `prd`. The established Terraform values remain `dev` and `prod`; CI maps `prd` to `prod`, and unsupported values fail validation.
- External tenant creation is isolated in `bootstrap/external-tenant` and uses the existing AzAPI provider with separate state. `bootstrap/external-directory` creates the Email OTP user-flow and application baseline. Independent Microsoft Graph workflows create or rotate Google and Apple and associate them with that existing flow, so provider credentials never enter Terraform state; later directory plans retain the associations by using only the non-secret provider object IDs.
- Core outbox and completion processing runs in a dedicated Core worker Container App and user-assigned identity. The existing NLP worker remains a separate PostgreSQL-polling workload.
- Service Bus contains only entities with a current consumer: `integration-events`, the filtered `core-nlp-completions` subscription, and `content-scan`. RBAC is entity-scoped; Core API and NLP identities do not receive namespace-wide messaging roles.
- Service Bus, SignalR, Notification Hubs, and Content Safety remain explicit cost-bearing feature
  flags; the reviewed development and production examples enable all four for the standard chat
  baseline. SignalR and Service Bus remain in Malaysia West; because Notification Hubs and Content
  Safety are unavailable there, only those two services use Southeast Asia. External provider
  credentials remain outside Terraform state.
- Notification Hubs data-plane access uses a dedicated send-only SAS authorization rule because
  the service does not support managed-identity data-plane roles. Terraform stores its connection
  string as sensitive remote state and in the private Key Vault. The URI is prepared for the later
  Core integration without changing the current Core API or worker configuration.
- Notification Hubs has no diagnostic setting targeting Log Analytics because its metric export is
  disabled and its operational logs do not support that destination. Azure Activity Log and direct
  platform-metric alerts provide the supported monitoring baseline.
- Entra External ID manages Email OTP, Google, and Apple login. Core and NLP must enforce verified member sessions in dev and prd with no deployment opt-out; see the [authentication and security runbook](docs/CORE_CHAT_INFRASTRUCTURE.md#authentication-and-security).
- Microsoft Entra External ID remains the authority for Email OTP, Google, and Apple. Twilio Verify is an optional, separately credentialed provider for SMS phone-possession verification; OLGA Core, not Twilio, links phone identities and issues OLGA access and refresh tokens. Each environment uses a distinct Twilio account/subaccount, Verify Service, restricted API key, signing key, and Key Vault secrets. Terraform carries only the non-secret Account SID, API Key SID, Verify Service SID, and runtime settings; it never owns provider credential values or OTP values.
- Twilio credentials are provisioned out-of-band into the existing private Key Vault and exposed to Core through versionless references using the existing Core managed identity and RBAC. Enabling Twilio creates no new Azure service, identity, endpoint, queue, worker, firewall rule, or role assignment. The Container Apps subnet has no Terraform-managed egress restriction, so Core can use outbound HTTPS to `verify.twilio.com:443`.
