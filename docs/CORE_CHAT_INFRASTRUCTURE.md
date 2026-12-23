# Core chat infrastructure

This document is the deployment contract for the OL-GA MVP Core API and the dedicated `Olga.Core.Worker`. The existing NLP API and NLP PostgreSQL polling worker remain separate resources and identities.

## Runtime flow

1. Core API writes business changes and `ops.outbox_event` in one PostgreSQL transaction.
2. The Core worker polls the outbox and sends each event to the `integration-events` topic with `MessageId=outbox_event_id`, enabling Service Bus duplicate suppression. After that durable publish succeeds, chat events are sent to SignalR on a best-effort basis; clients must recover a missed realtime event through REST/sync.
3. `core-nlp-completions` receives only `event_type = 'NlpMatchRequestCompleted.v1'` and the Core worker applies the completion to Core projections. Terraform creates the selective rule first, then idempotently removes Azure's generated catch-all `$Default` rule so first deployment does not require a state import.
4. `ProfileImageUploaded.v1` and `ChatFileUploaded.v1` are sent to `content-scan`. Where Defender for Storage is supported and enabled, the Core worker waits for its on-upload blob-index verdict before decoding any image, retries while the verdict is pending, and quarantines malicious or failed scans.
5. Malware-clean images are safely decoded, bounded, orientation-normalized, metadata-stripped, and sent to Azure AI Content Safety. Unsafe images are rejected; only malware-clean and moderation-approved chat files become downloadable.
6. The standard deployment provisions SignalR, Notification Hubs, and Content Safety. Defender for Storage is enabled only in supported Storage regions. SignalR coordinates and required-at-startup flags are injected into the Core API and Core worker. Notification Hub sending uses a Key Vault-backed send-only SAS connection; APNS/FCM provider credentials remain a protected operator step. Terraform preserves the externally managed `apns_credential` and `gcm_credential` blocks, and the Notification Hub has `prevent_destroy` enabled. After adding or rotating push credentials, review a fresh CI plan; never approve a previously saved plan that removes credentials or replaces the hub.

The primary development and production workloads remain in Malaysia West. Because Azure does not offer Notification Hubs, Azure AI Content Safety, or Defender for Storage malware scanning there, Terraform places those auxiliary services and malware-scanned Blob Storage in Southeast Asia. PostgreSQL, Key Vault, Service Bus, private endpoints, and Container Apps remain in Malaysia West. Their access controls, diagnostics, and runtime configuration continue to reference the actual resources.

Notification Hubs does not support routing its operational logs or metrics to the existing Log Analytics workspace through diagnostic settings. Azure Activity Log collection remains automatic, and production alerts query Notification Hubs platform metrics directly without diagnostic export.

Terraform intentionally does not create `embedding`, `notification`, `privacy-retention`, or `outbox` queues: no current Core or NLP process consumes them. Add an entity and entity-scoped RBAC only when the consuming code and deployment setting exist.

The current NLP worker writes `NlpMatchRequestCompleted.v1` to the NLP database outbox but does not yet contain a Service Bus publisher. Consequently, the filtered subscription is correctly provisioned but will not receive NLP completion messages until the NLP application adds a publisher using `MessageId=outbox_event_id`. Grant that publisher identity sender access only to `integration-events` when the code exists; do not broaden NLP access in advance.

The current Core source hosts the SignalR hub, publishes committed chat events, and sends eligible push notifications from the Core worker. Notification delivery still requires APNS and/or FCM provider credentials on the Notification Hub. No unused notification queue is provisioned.

## Dependency and configuration matrix

| Workload setting/output | Supplied by | Purpose |
| --- | --- | --- |
| `ConnectionStrings__PostgreSql` | Key Vault `postgresql-connection` reference | API/worker database access without exposing the value in tfvars or outputs |
| `IdentityProtection__MasterKeyBase64` | Key Vault `identity-protection-master-key` reference | Core API and worker ciphertext protection, including push-token decryption |
| `Storage__BlobServiceEndpoint` / `storage_blob_endpoint` | private Storage account endpoint | Private profile-image and chat-attachment access |
| `Storage__ManagedIdentityClientId` | Core API or Core worker user-assigned identity | Keyless Blob authentication |
| `Storage__PendingProfileImagesContainerName` | literal `profile-images-pending` | Reconciles the application default/name mismatch |
| `ServiceBus__FullyQualifiedNamespace` / `servicebus_fully_qualified_namespace` | Service Bus namespace | Managed-identity Service Bus client |
| `ServiceBus__ManagedIdentityClientId` | dedicated Core worker identity | Keyless Service Bus authentication |
| `ServiceBus__IntegrationTopicName` | `integration-events` topic | Transactional outbox publication |
| `ServiceBus__NlpCompletionSubscriptionName` | filtered `core-nlp-completions` subscription | NLP completion consumption |
| `ServiceBus__ContentScanQueueName` | `content-scan` queue | Profile-image and chat-attachment malware/moderation work |
| `AzureAd__Instance` / `Authority` | External ID environment input | Token authority |
| `AzureAd__TenantId`, `ClientId`, `Audience`, `Issuer` | External ID environment input | Exact token validation boundary |
| `AzureAd__RequiredScope` | literal `access_as_user` | Delegated API permission |
| `AzureAd__RequiredRoles` | `external_identity_required_roles` | Optional application roles after directory roles exist |
| `AdminAuthentication__Issuer`, `Audience`, `RequiredScope`, `AllowedRoles` | `admin_identity` | JWT boundary for Core admin route groups only |
| `SignalR__Endpoint` / `signalr_endpoint` | SignalR resource | Managed realtime endpoint supplied to the Core API and Core worker; no connection string is emitted |
| `SignalR__Required` | literal `true` when SignalR is enabled | Fails workload startup instead of silently degrading to an in-process or Service-Bus-only path |
| `SignalR__ManagedIdentityClientId` | Core API or Core worker user-assigned identity | Keyless SignalR authentication for connection handling and committed-event publication |
| `Outbox__Enabled` | literal `true` | Keeps transactional outbox publication active on every Core worker revision |
| `Push__NotificationHubName` | optional Notification Hub resource | Push routing coordinate |
| `Push__NotificationHubConnectionString` | Key Vault reference to the `core-worker-send` authorization rule | Send-only SAS authentication used by the Core worker |
| `ContentSafety__Endpoint`, `ContentSafety__Required` | Content Safety resource and enablement flag | Managed-identity image moderation with fail-closed startup validation |
| `MalwareScanning__Required` | Defender enablement flag | Requires Defender blob-index malware verdicts; `false` is honored only by a Development runtime |
| `core_worker_container_app_name` | dedicated Core worker Container App | Core image deployment target |
| `core_worker_identity_client_id` | dedicated Core worker identity | Core worker Azure SDK client ID |

The Core deployment identity has `Container Apps Contributor` only on the Core API and Core worker. When SignalR is enabled, the Core API receives `SignalR App Server` for connection handling and the Core worker receives `SignalR REST API Owner` for Management SDK publication. Notification Hubs does not provide managed-identity data-plane authorization, so Terraform injects a dedicated send-only SAS rule through a private Key Vault reference. New Core worker Blob access is container-scoped. Existing storage-account Blob assignments for Core, NLP, and the NLP worker are preserved to avoid a disruptive permission migration and are recorded as security debt. Other new runtime roles are scoped to the resources or messaging entities used by their code. The NLP worker and its existing deployment path are otherwise unchanged.

## Availability and scaling

- Development Core API remains scale-to-zero by default. The first request after idle may wait for Container Apps cold start plus application/database initialization.
- When Service Bus is enabled, the Core worker defaults to one development replica so PostgreSQL outbox polling continues. Setting it to zero is allowed only in development and intentionally pauses outbox, completion, and scan processing until a replica is started.
- Production requires at least two Core API replicas, two Core worker replicas, and Service Bus. The worker uses process health as its liveness signal: an unhandled startup/runtime failure exits the process and Container Apps restarts it. The current worker exposes no HTTP health endpoint.
- Production alerts cover API/worker replica loss, Service Bus backlog and dead letters, SignalR system errors/server connections plus 70% warning and 85% critical connection-capacity thresholds, Notification Hubs failures/invalid tokens, and PostgreSQL CPU/memory/storage pressure.
- A database-outbox age/count alert requires the Core worker to emit an Application Insights metric. Azure Monitor cannot query an application table with a native resource metric; add that metric in Core before claiming outbox-backlog monitoring is complete.

## Authentication and security

### Member session deployment

Apply database migration 024_member_sessions.sql first. Core and NLP must use the same database and the runtime olga_dml_writer permission role. Neither API accepts X-Member-Id as authentication. Deploy both APIs and the session-enabled mobile client as one coordinated release; old clients must sign in again and cannot continue using header identity.

Core issues a seven-day opaque session after successful verified email/phone registration or lookup. Only its hash is stored. No signing key or additional identity provider is needed. Expiry requires sign-in; logout revokes the current session, and inactive/deleting accounts fail validation on every request. Admin Portal authentication remains workforce JWT-based; NLP internal evaluation additionally requires Olga.PlatformAdmin, its delegated scope and an active database admin principal.

Both APIs set transaction-local olga.actor_id from their verified caller; background jobs retain their existing attribution. Direct SQL and EF writes use audited transactions. Keep existing ETag and Idempotency-Key headers.

Validation is reserved for CI/deployment. Do not apply infrastructure or migrations just to inspect these changes.

CI verification (not run locally):

- Core repository: `dotnet test Olga.Core.slnx`
- NLP repository: `dotnet test Olga.Nlp.sln`
- Mobile app directory: `npm test -- --runInBand` and `npx tsc --noEmit`
- Migrated CI database, from the database directory: `psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f tests/verify_member_sessions.sql`

### Authentication requirements and remaining security debt

The previous temporary unauthenticated member API exception is no longer permitted in dev or prd. Core and NLP must enforce verified member sessions in application code with no Terraform or GitHub opt-out. `X-Member-Id` and default-member identity selection are not accepted authentication.

Follow the [member session deployment steps](#member-session-deployment) for database migration 024 and the coordinated Core, NLP, and mobile release. Core admin routes retain their separate workforce JWT, scope, role, and database-principal checks. Infrastructure configuration alone does not verify the behavior of deployed application images; deployment verification must confirm that unauthenticated member requests are rejected.

### Operations and verification

- Remove development identity shortcuts.
- Protect or disable Swagger in prd.
- Add negative authentication tests.
- Add object-ownership authorization tests.
- Ensure both APIs enforce member sessions in dev and prd and cannot enable a legacy member selector through configuration.
- Confirm unauthenticated requests are rejected after enforcement.
- Verify logs and telemetry redact authorization headers, access/refresh tokens, authorization codes, OTP values, and mask email/mobile values.
- Review per-environment budget, traffic, failure, and latency alerts.

### Legacy Blob RBAC

The existing Core API, NLP API, and NLP worker retain storage-account-scoped `Storage Blob Data Contributor` assignments so this chat-infrastructure rollout does not revoke permissions from deployed workloads. The new Core worker uses container-scoped `Storage Blob Data Owner` assignments for `profile-images-pending`, `profile-images`, and `chat-files` so malware scanning can read Defender blob-index tags. After each existing workload's Blob usage is confirmed, replace its broad assignment with explicitly required container scopes in a separate staged migration.

## MVP infrastructure coverage

The infrastructure boundary for the non-Phase-2 chat backlog is covered as follows. This table describes platform readiness, not end-to-end feature completion; database, Core API, worker, and mobile behavior still have to implement their contracts.

| Requirement | Infrastructure coverage |
| --- | --- |
| CHAT-01 one-to-one text chat | Core API availability, dedicated Core worker, transactional-outbox transport, and optional managed SignalR are available. |
| CHAT-02 sent/delivered/read status | SignalR is available for low-latency receipt events; PostgreSQL remains the durable source of truth. |
| CHAT-03 connection lifecycle | The always-running production Core worker can execute expiry/lifecycle work. State transitions and scheduling belong to Core and PostgreSQL; no separate Azure queue is provisioned without a consumer. |
| CHAT-04 push notifications | Optional Notification Hubs, worker sender identity, protected APNS/FCM setup, diagnostics, and alerts are available. |
| CHAT-05 block and disconnect | External ID configuration and the production authentication gate protect the server boundary. Disconnect/block enforcement and the Bluetooth kill switch are application responsibilities and require no additional Azure resource. |
| CHAT-06 message deletion | The Core worker can execute asynchronous deletion/retention work. Policy and per-member deletion semantics belong to Core and PostgreSQL. |
| CHAT-07 chat search | MVP PostgreSQL search requires no separate cloud search resource. |
| CHAT-08 archive and pin | No additional Azure resource is required. |
| CHAT-09 privacy and access control | External ID settings, fail-closed production gate, private PostgreSQL/Blob access, HTTPS ingress, managed identities, Key Vault references, and scoped new RBAC are provided. Existing broad Blob assignments remain documented security debt. |
| CHAT-10 offline delivery and retries | Durable Service Bus entities, duplicate detection, dead-lettering, a dedicated worker, minimum production replicas, diagnostics, and backlog/dead-letter alerts are provided. Client queueing and cursor recovery remain application responsibilities. |
| CHAT-11 account deletion and retention | The Core worker supplies execution capacity. A privacy-retention queue is intentionally absent until a real consumer exists; the current design may use PostgreSQL background jobs instead. |
| CHAT-12 history on a new device | Private PostgreSQL, 35-day production backups, optional production zone-redundant high availability, and durable API hosting are provided. Restore policy and cursor synchronization remain application responsibilities. |
| CHAT-13 failed-message and retry states | Service Bus retry/dead-letter infrastructure is provided for backend events. User-visible retry state belongs to Core and mobile clients. |
| CHAT-14 basic chat interface | No additional Azure infrastructure is required. |

SignalR, Notification Hubs, and Content Safety are provisioned with the Core consumers. Defender for Storage is also provisioned when the selected Storage region supports it. APNS/FCM provider credentials remain required before push delivery can succeed.

## APNS and FCM credentials

Terraform creates the namespace, hub, send-only backend authorization rule, and the following reserved secret names, but does not accept or configure provider credentials:

- `notification-hubs-apns-credential`
- `notification-hubs-fcm-v1-credential`

For each environment, a protected operator must:

1. Store the APNS token credential and FCM v1 service-account credential under those names in that environment's Key Vault. Never put them in tfvars, GitHub variables, plan summaries, outputs, or source.
2. Configure the matching Notification Hub through an approved protected credential procedure (Portal or a separately reviewed secret-consuming workflow). Provider limitations mean this remains outside Terraform state.
3. Deploy the Core worker, which consumes the Key Vault-backed send-only connection through `Push__NotificationHubConnectionString`, then send a non-sensitive test notification without exposing the connection string.
4. Verify failed-send and invalid-token diagnostics and alerts, and remove invalid device registrations in the application workflow.

Use separate APNS keys/FCM projects and Key Vault secrets for dev and production. Rotation must update Key Vault and the provider configuration without revealing values in logs.

For production, configure `nh-olga-prod` with FCM v1 credentials from the company-owned Firebase
project `olga-prod` (project number `900198494407`) and APNS token authentication using team
`Y3X4KPFWM9`, bundle `com.olga.connect`, and the Production endpoint. The Firebase Android and iOS
apps both use `com.olga.connect`. Keep the existing `olga-dev` project and dev hub configuration.
The Android `google-services.json` and iOS `GoogleService-Info.plist` are app configuration files;
use the separate Firebase service-account JSON and Apple APNS `.p8` key for the Notification Hub.

## Phase 2 files

`chat-files` remains private, behind the Storage private endpoint, with public blob access and shared-key access disabled. The Core worker receives container-scoped managed-identity access; the Core API retains its pre-existing storage-account assignment pending a separately reviewed RBAC migration. The API streams authorized downloads and never returns a SAS URL. Downloads remain blocked until Defender for Storage reports a clean malware verdict and, for images, Azure AI Content Safety approves the normalized image. In development and production, when malware scanning is enabled and the primary region is Malaysia West, `storage_location` defaults to Southeast Asia; it may be overridden with another reviewed Defender-supported region. Production planning fails unless its effective Storage region can enable the required scanner. Rejected, failed, and timed-out scans remain quarantined.

Azure Storage accounts cannot be relocated in place. Changing an existing environment's `storage_location` forces account replacement, so operators must inspect the saved plan and copy or explicitly discard existing blobs before approving the apply. Do not treat this regional change as a routine in-place update.

