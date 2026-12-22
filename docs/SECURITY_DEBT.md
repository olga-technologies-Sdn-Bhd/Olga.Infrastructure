# Authentication requirements and remaining security debt

The previous temporary unauthenticated member API exception is no longer permitted in dev or prd. Core and NLP must enforce verified member sessions in application code with no Terraform or GitHub opt-out. `X-Member-Id` and default-member identity selection are not accepted authentication.

Follow [MEMBER_SESSIONS.md](MEMBER_SESSIONS.md) for database migration 024 and the coordinated Core, NLP, and mobile release. Core admin routes retain their separate workforce JWT, scope, role, and database-principal checks. Infrastructure configuration alone does not verify the behavior of deployed application images; deployment verification must confirm that unauthenticated member requests are rejected.

## Operations and verification

- Remove development identity shortcuts.
- Protect or disable Swagger in prd.
- Add negative authentication tests.
- Add object-ownership authorization tests.
- Ensure both APIs enforce member sessions in dev and prd and cannot enable a legacy member selector through configuration.
- Confirm unauthenticated requests are rejected after enforcement.
- Verify logs and telemetry redact authorization headers, access/refresh tokens, authorization codes, OTP values, and mask email/mobile values.
- Review per-environment budget, traffic, failure, and latency alerts.

## Legacy Blob RBAC

The existing Core API, NLP API, and NLP worker retain storage-account-scoped `Storage Blob Data Contributor` assignments so this chat-infrastructure rollout does not revoke permissions from deployed workloads. The new Core worker uses container-scoped `Storage Blob Data Owner` assignments for `profile-images-pending`, `profile-images`, and `chat-files` so malware scanning can read Defender blob-index tags. After each existing workload's Blob usage is confirmed, replace its broad assignment with explicitly required container scopes in a separate staged migration.
