# Terraform CI/CD

The repository uses one OLGA-style workflow, `.github/workflows/terraform-validate-plan-apply.yml`, for validation, speculative planning, and deployment. Every push or manual deployment creates a new saved plan and applies only that plan. Pull-request plans are never applied or reused after merge.

## Branch and environment mapping

| Event | Branch/input | GitHub target | Terraform `environment` | Action |
| --- | --- | --- | --- | --- |
| Pull request | `develop` | `dev` | `dev` | Validate, lint, scan, speculative plan |
| Push/merge | `develop` | `dev` | `dev` | Validate, create new plan, apply exact plan |
| Manual | `dev` or `prd` | selected | `dev` or `prod` | Same gates and a fresh plan |

The external production name remains `prd`, while the established Terraform value remains `prod`. CI explicitly maps `prd` to `prod`; any other dispatch value is rejected. Automatic CI/CD runs only for `develop`; production is executed only through a manual `prd` dispatch from an approved `main` ref.

Fork pull requests receive no Azure token. They run formatting, initialization without a backend, validation, TFLint, and Trivy; a maintainer must reproduce their cloud plan from a trusted branch.

## GitHub Environments

Create four GitHub Environments:

- `dev-plan` and `prd-plan`: read-only Azure planning identities plus remote-state access.
- `dev`: dev apply identity. Restrict deployment branches to `develop`.
- `prd`: production apply identity. Restrict to `main`, require reviewers, and prevent self-review.

Separate plan environments allow the production plan and destructive-action count to exist before the protected `prd` approval is requested.

Configure these environment-scoped variables in every matching plan/apply environment:

| Variable | Purpose |
| --- | --- |
| `AZURE_CLIENT_ID` | Client ID of the environment's managed identity or Entra application |
| `AZURE_TENANT_ID` | Entra tenant ID |
| `AZURE_SUBSCRIPTION_ID` | Target subscription |
| `TFSTATE_RESOURCE_GROUP` | Existing state resource group, typically `rg-olga-tfstate` |
| `TFSTATE_STORAGE_ACCOUNT` | Existing state storage account |
| `TFSTATE_CONTAINER` | State container, typically `tfstate` |
| `TFSTATE_KEY` | `olga/dev.tfstate` or `olga/prd.tfstate` |
| `AZURE_LOCATION` | Azure deployment region, such as `malaysiawest` |
| `OWNER` | Resource owner tag, such as `olga-platform` |
| `COST_CENTER` | Cost allocation tag, such as `olga-connect` |
| `EXPIRY_DATE` | Review/expiry date in `YYYY-MM-DD` format |
| `EXTERNAL_IDENTITY` | Non-secret object containing the matching external tenant ID/subdomain/domain, redirect URI, mobile client ID, and API client ID |
| `PRIVACY_DELETION_ENTRA_CLIENT_ID` | Dedicated deletion application's client ID in the matching External ID tenant. Required in `dev-plan` and `prd-plan`. |
| `PRIVACY_DELETION_ENTRA_SECRET_URI` | Key Vault secret URI for that application's client secret. Required in `dev-plan` and `prd-plan`. Store the credential value in the runtime Key Vault. |
| `TWILIO_VERIFY` | Optional non-secret Twilio Verify object containing the `AC...` Account SID, `SK...` API Key SID, `VA...` Verify Service SID, country, and TTL. Omit to keep the feature disabled. |

### Optional Apple App Review sign-in

Set `APP_REVIEW_MEMBER_ID` in the plan environment and `APP_REVIEW_CODE` as an eight-digit secret in the matching apply environment. With a member ID configured, the protected Terraform workflow writes the code on manual runs and on `develop` pushes with infrastructure changes. A manual run also restores a missing secret when Terraform has no changes. The apply identity needs `Microsoft.KeyVault/vaults/secrets/write` on the environment vault. The plan and state contain only the reference and member ID. See [Apple review setup and rotation](APP_REVIEW.md).

### Account deletion setup (dev and prd)

Complete these steps independently in each environment, starting with dev.

1. In the matching **External ID tenant**, create a single-tenant app registration named `olga_privacy_deletion_dev` or `olga_privacy_deletion_prd`. Under API permissions, add Microsoft Graph application permission `User.ReadWrite.All` and grant tenant admin consent. No directory administrator role is required for the app.
2. Create an application client secret. Save its value as `PRIVACY_DELETION_ENTRA_CLIENT_SECRET` in the protected `dev` or `prd` GitHub Environment secrets.
3. Run **Account Deletion - Configure Key Vault Credential** for that environment. It writes the credential through Azure's control plane to the environment's runtime Key Vault and reports the versionless URI in the job summary.
4. Set `PRIVACY_DELETION_ENTRA_CLIENT_ID` to the registration's application (client) ID and `PRIVACY_DELETION_ENTRA_SECRET_URI` to the reported URI in `dev-plan` or `prd-plan`.
5. Run **Terraform - Validate, Plan, Apply** for that environment. Ensure database migration `025_entra_account_deletion.sql` and the matching Core API and worker release are deployed. Verify account deletion with a disposable email-based account before enabling testers.

Authentication is mandatory in both dev and prd. There is no Terraform or GitHub authentication toggle; Core and NLP enforce member sessions in application code. Remove obsolete authentication overrides from deployment configuration. Coordinate database migration 024 and the session-enabled mobile client with the Core/NLP release as described in [member session deployment](CORE_CHAT_INFRASTRUCTURE.md#member-session-deployment).

Terraform enables Service Bus, SignalR, Notification Hubs, and Content Safety by default. It also selects one Core worker replica in dev and two in prd. No GitHub variables are required for those platform settings.

Set `ADMIN_IDENTITY` in `dev-plan` and `prd-plan` from the matching [Admin Directory bootstrap output](../bootstrap/admin-directory/README.md).

Terraform owns the monthly resource-group budget configuration: USD 150 for dev, USD 700 for prd, and the alert recipients declared by `budget_alert_emails`. Both environments notify at 50%, 80%, and 100% of actual spend and at 100% of forecasted spend. The optional `budget_amount_usd` Terraform input can override the source-controlled baseline for an exceptional deployment. No GitHub Environment budget variables are required.

The plan workflow maps these GitHub Environment variables to Terraform `TF_VAR_*` inputs. `TWILIO_VERIFY` maps to `TF_VAR_twilio_verify` and defaults to a disabled object when the variable is absent. Because the saved plan is the applied artifact, configure the dev value in `dev-plan`. Twilio credential values are permitted only in the two specifically named protected secrets in the `dev` or `prd` apply Environment; never place them in plan environments, GitHub variables, workflow inputs, repository variables, tfvars, or artifacts. Add future non-secret Terraform inputs the same way. Never store client secrets, storage keys, passwords, state, saved plans, or sensitive tfvars as GitHub variables.

Before setting `TWILIO_VERIFY.enabled` to `true`, provision `twilio-api-key-secret` and `phone-auth-jwt-signing-key` through the protected credential workflow in the matching private Azure Key Vault. Terraform references those external secrets by versionless URI and does not create, read, output, or carry their values in state or plans. The Account SID, API Key SID, and Verify Service SID are non-secret identifiers carried in `TWILIO_VERIFY`. Dev and prd require separate Twilio accounts/subaccounts, Verify Services, API keys, signing keys, and Key Vault secrets. Follow [TWILIO_VERIFY.md](TWILIO_VERIFY.md); enable dev and verify it before configuring prd.

The protected **Twilio Verify - Configure Key Vault Credentials** workflow provides the standard credential handoff, matching the Google/Apple protected-workflow pattern while targeting the runtime Key Vault. Configure `TWILIO_API_KEY_SECRET` and `PHONE_AUTH_JWT_SIGNING_KEY` as GitHub Environment **secrets** in `dev` or `prd`; they are never variables. The workflow authenticates with the environment's existing Azure OIDC identity, finds the single tagged environment vault, and writes the two values through the Azure control plane without Terraform, artifacts, or value-bearing output. Its concurrency lock is shared with the Terraform apply job for the same environment. The OIDC principal must retain permission for the control-plane `Microsoft.KeyVault/vaults/secrets/write` action. Keep the protected Environment reviewers and branch restrictions enabled.

The isolated `bootstrap/external-directory` Terraform root creates the application registrations and Email OTP user-flow baseline as a separate reviewed operation. The protected `.github/workflows/external-directory-configure.yml` workflow then configures only Google and associates it with that existing flow; despite the legacy filename and confirmation phrase, its displayed name is **External ID - Configure Google Provider**. Add these environment-scoped variables to `dev` and `prd`: `EXTERNAL_DIRECTORY_CLIENT_ID`, `EXTERNAL_TENANT_ID`, `EXTERNAL_TENANT_SUBDOMAIN`, `EXTERNAL_TENANT_DATA_LOCATION`, `MOBILE_REDIRECT_URI`, and `GOOGLE_CLIENT_ID`. Add `GOOGLE_CLIENT_SECRET` as an environment **secret**, never as a variable or workflow input. The workflow emits only the non-secret provider object ID and does not run Terraform. Record that ID in the matching ignored directory-root tfvars before any future directory plan. The secret must never appear in Terraform variables, plans, artifacts, outputs, or state. Dev and prd use separate external tenants, OIDC applications, Google OAuth clients, provider object IDs, backends, variables, and secrets.

Apple is intentionally independent of that Google workflow. For `.github/workflows/apple-identity-provider-configure.yml`, add `APPLE_SERVICE_ID`, `APPLE_TEAM_ID`, and `APPLE_KEY_ID` as environment variables and `APPLE_PRIVATE_KEY_P8` as an environment secret. The **External ID - Configure Apple Provider** workflow creates or rotates only Apple, retains every existing user-flow provider association, and emits only the non-secret provider object ID returned by Graph. It does not run Terraform or reconfigure Google. Full Apple Developer, dev-first, production, and rotation steps are in [APPLE_EXTERNAL_ID.md](APPLE_EXTERNAL_ID.md).

## Azure OIDC federation

For each identity, create a GitHub Actions federated identity credential with issuer `https://token.actions.githubusercontent.com`, audience `api://AzureADTokenExchange`, and one exact subject (replace `ORG/REPOSITORY`):

```text
repo:ORG/REPOSITORY:environment:dev-plan
repo:ORG/REPOSITORY:environment:dev
repo:ORG/REPOSITORY:environment:prd-plan
repo:ORG/REPOSITORY:environment:prd
```

The external-directory OIDC applications use the same environment subjects but exist inside their matching External ID tenants. For this repository the exact subjects are `repo:Ol-gaTechnologies/Olga.Infrastructure:environment:dev` and `repo:Ol-gaTechnologies/Olga.Infrastructure:environment:prd`. These applications have no client secret or certificate; grant only the Microsoft Graph application permissions documented in [ENTRA_EXTERNAL_ID.md](ENTRA_EXTERNAL_ID.md), with admin consent in that external tenant.

Do not add secrets or broad repository/pull-request federated subjects to apply identities. GitHub Environment deployment-branch rules are part of this trust boundary.

Application delivery uses separate identities managed by this Terraform project:

- Core identity: `id-gh-olga-core-<environment>-deploy`
- Core dev subject: `repo:olga-technologies-Sdn-Bhd@324310778/Olga.Core@1358930841:environment:dev`
- NLP identity: `id-gh-olga-nlp-<environment>-deploy`
- NLP dev subject: `repo:olga-technologies-Sdn-Bhd@324310778/olga-nlp-api@1356082344:environment:dev`
- Database identity: `id-gh-olga-database-<environment>-deploy`
- Database dev subject: `repo:olga-technologies-Sdn-Bhd@324310778/olga-database@1356201535:environment:dev`
- Registry permission: each identity has `AcrPush` scoped to the environment ACR
- Core deployment permission: the Core identity has separate `Container Apps Contributor` assignments scoped only to the Core API and dedicated Core worker Container Apps
- NLP deployment permission: the NLP identity has separate `Container Apps Contributor` assignments scoped to the NLP API and NLP worker Container Apps
- Database deployment permission: `Container Apps Jobs Operator` scoped only to the migration job

After Terraform creates the identities, copy `core_deployment_identity_client_id`, `nlp_deployment_identity_client_id`, and `database_deployment_identity_client_id` to the matching repository GitHub Environment as `AZURE_CLIENT_ID`. The Core workflow updates both `core_api_url`'s Container App and `core_worker_container_app_name`; the runtime worker uses `core_worker_identity_client_id`, not the GitHub deployment identity. Keep tenant, subscription, ACR login server, resource group, Container App, and migration-job settings aligned with the infrastructure outputs. Each application workflow owns image digest releases and supplies its revision suffix. The database workflow starts an exact image digest as a one-off job execution. Terraform intentionally ignores application image drift while continuing to manage all other Container App configuration; Azure generates a fresh suffix for any Terraform-driven template revision.

Both Container Apps have liveness probes on `/health` and readiness probes on `/ready`, using port `8080`. The readiness endpoint verifies PostgreSQL connectivity. Keep these probes enabled in every environment after the real application images are deployed; bootstrap-only environments may temporarily disable them until application delivery is complete.

## Minimum Azure RBAC

Plan identities need `Reader` over only the target scope and `Storage Blob Data Contributor` on the single state container. The latter permits Azure Blob lease acquisition for Terraform state locking.

Apply identities need `Storage Blob Data Contributor` on the matching state container and permissions for the resources declared here. The current root module creates the resource group and its budget, so initial deployment requires subscription-scoped create permissions. Prefer a custom role limited to this repository's resource types; otherwise use `Contributor` during bootstrap and reduce scope after the resource group is pre-created or ownership is restructured.

The modules create ACR pull role assignments. Prefer `Role Based Access Control Administrator` with Azure ABAC conditions limiting allowed roles, principals, and scopes. `User Access Administrator` is a broader fallback. Never assign `Owner`, and keep dev and production identities separate.

## State, plans, and concurrency

The Azure Storage backend uses Entra authentication and distinct state keys:

```text
dev: olga/dev.tfstate
prd: olga/prd.tfstate
```

The `azurerm` backend uses Azure Blob leases for locking. Plans wait five minutes for a lock and applies wait ten minutes. Job concurrency allows only one apply per environment. Superseded dev plans are cancelled; production plans and active applies are never cancelled.

Before apply, the workflow polls the provisioning state of existing Container Apps that the saved plan will update or delete, every 15 seconds with a shared 15-minute wait budget. It waits for active operations to finish and permits recovery from terminal `Failed` or `Canceled` states. Azure read errors, unknown states, or timeout stop the job before apply. This check does not lock out application deployments in other repositories; coordinate those deployments with infrastructure changes to avoid a new operation starting after the check.

Saved-plan artifacts include the binary plan, a SHA-256 checksum, provenance metadata, and a value-free Markdown summary. Apply verifies the commit, environment, Terraform version, state key, and checksum. Artifacts expire after two days. Treat binary plan artifacts as sensitive because Terraform plans can contain state values; do not copy them to tickets or chat.

Plan/apply command output is suppressed to avoid leaking sensitive values. The job summary contains only environment, commit, and action counts.

## Destructive changes and production approval

The workflow counts every resource action containing `delete`, including replacements, and highlights the count in the job summary. Dev changes apply automatically after a successful plan, so review destructive changes during pull-request planning before merging to `develop`.

Production always waits at the protected `prd` Environment after planning. Reviewers must inspect the job summary and saved plan before approval, especially when deletion is reported. Reject unexpected destruction and correct the code; never reuse an older plan.

## Branch protection recommendations

Protect `develop` and `main` with pull requests, current branches, and resolved conversations. Require the automatic validation and plan checks on `develop`. Production validation, planning, approval, and apply run only through a manual `prd` workflow dispatch from the reviewed `main` ref. Block force-pushes/deletions and restrict direct pushes and workflow changes. Protect `.github/workflows/**`, `.tflint.hcl`, `.terraform.lock.hcl`, backend configuration, and Terraform modules with CODEOWNERS. Require platform/security review for `main` and disallow bypass.

The workflow intentionally has no path filters. GitHub can leave path-filtered required checks pending, and infrastructure policy should run on every pull request to these branches.

## Rollback and incidents

1. Hold new deployments. Do not cancel a running production apply unless incident command determines continuing is more dangerous.
2. Record the run URL, commit, redacted summary, Azure Activity Log evidence, and current state-blob version. Never post state or plan binaries in incident channels.
3. Establish whether apply completed or partially completed. Use a secure operator host for any refresh-only reconciliation.
4. Revert or correct source through review, then generate and approve a new plan. Never apply an old artifact as rollback.
5. If state is damaged, back it up and use Blob versioning/soft-delete recovery under two-person control. Never force-unlock until no process owns the lease.
6. Restore data-bearing services such as PostgreSQL through their backup runbooks; Terraform rollback does not restore deleted data.

For `409 ContainerAppOperationInProgress`, inspect the affected app's Azure Activity Log using the operation ID in the error and allow the active operation to finish. If it remains stuck, investigate that Azure operation before redeploying. Hold application deployments for the affected environment while recovering. An apply may already have changed other resources before the conflict (for example, completing a Notification Hub replacement), so start a new workflow run that creates a fresh plan against current state; do not rerun only the failed apply job or retry its saved plan. The Container App wait reduces conflicts with operations already in progress; it cannot prevent another repository or operator from starting a new update during apply.

## Private-network runners

GitHub-hosted Ubuntu runners are appropriate while the state data plane and required Azure control-plane endpoints are reachable. If the state account is private-endpoint-only or firewall-restricted, use an ephemeral hardened self-hosted runner with VNet routing and private DNS. A self-hosted runner is also required for operations that connect directly to private PostgreSQL, Key Vault, Storage, or other private service endpoints.

## Maintenance

Terraform, TFLint, the Azure TFLint plugin, and Trivy are pinned; downloaded scanner binaries are checksum-verified. GitHub Actions are pinned to immutable commit SHAs, and Dependabot checks them weekly. Promote upgrades through dev before production.

The budget start date is selected as the first day of the creation month and then ignored for drift because Azure treats it as immutable. A routine plan must not replace a budget merely because Terraform was run again. Budget replacement is expected only when an operator intentionally changes a replacement-only budget property.
