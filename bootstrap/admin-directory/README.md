# Admin Portal Entra bootstrap

This Terraform root manages two single-tenant registrations per environment in the workforce directory: `olga_admin_portal_<environment>` and `olga_admin_api_<environment>`. Keep the `dev` and `prd` backend keys separate, even when both environments use the same workforce tenant. The mobile External ID roots remain independent.

## Run in GitHub Actions

Reuse the existing GitHub Environments. The plan job uses `dev-plan` or `prd-plan`, and the apply job uses `dev` or `prd` with their existing protection rules. The workflow reads the Azure OIDC and state storage variables already configured there. It uses its own state key for the Admin Directory.

Add these two Admin Directory values to each plan environment:

| Variable | Value |
| --- | --- |
| `ADMIN_PORTAL_ORIGIN` | Exact HTTPS origin of the target Static Web App or approved custom domain. |
| `ADMIN_DIRECTORY_OWNER_OBJECT_ID` | Service principal **object ID** for the corresponding apply environment's `AZURE_CLIENT_ID`, found under Enterprise applications. |

The existing OIDC credentials are reused. The configured `AZURE_TENANT_ID` must be the workforce directory. For the directory operations, the plan identity needs Microsoft Graph `Application.Read.All` and the apply identity needs `Application.ReadWrite.OwnedBy`, with admin consent. The apply identity owns the managed registrations and service principals.

If the plan passes but apply returns `403 Authorization_RequestDenied` while creating an application, ask an Entra administrator to verify or grant the Microsoft Graph **application permission** `Application.ReadWrite.OwnedBy` on the service principal for `AZURE_CLIENT_ID` in the existing `dev` or `prd` apply environment. The target service principal's object ID is the value already set in `ADMIN_DIRECTORY_OWNER_OBJECT_ID`. For a managed identity, [assign the Graph app role directly to the service principal](https://learn.microsoft.com/en-us/powershell/entra-powershell/grant-api-permissions-managed-identity). Azure subscription RBAC and a successful plan do not establish permission to create Entra apps.

In **Actions → Admin Directory - Plan and Apply**, select `develop` and `dev` for the first run, with **apply** unchecked. To deploy, run again with **apply** checked. The apply job uses the saved plan and follows the target environment's approval rules. The workflow rejects plans that delete or replace resources. Copy the JSON from the successful apply job summary into `ADMIN_IDENTITY` in `dev-plan` before running **Terraform - Validate, Plan, Apply**. For production, use `main`, `prd`, and `prd-plan`.

## Local alternative

1. Find the existing Static Web App's HTTPS origin in Azure, or use the approved custom-domain origin for the target environment. The SPA registers this exact origin as its redirect URI.
2. Copy the matching `*.tfvars.example` and `backend-*.hcl.example` to files without `.example`. Fill in the workforce directory ID, portal origin, and backend storage details. The backend tenant is the one that owns state storage.
3. Authenticate with an account authorized to manage registrations in the workforce directory and read/write the target state container. Run the commands below from the repository root. For production, replace both `dev` filenames with their `prd` counterparts and use the production review process. If an admin registration already exists, reconcile or import it before planning.

```sh
terraform -chdir=bootstrap/admin-directory init -reconfigure -backend-config=backend-dev.hcl
terraform -chdir=bootstrap/admin-directory validate
terraform -chdir=bootstrap/admin-directory plan -var-file=dev.tfvars -out=admin-directory-dev.tfplan
```

After reviewing and approving the saved plan, apply it and export the configuration:

```sh
terraform -chdir=bootstrap/admin-directory apply admin-directory-dev.tfplan
terraform -chdir=bootstrap/admin-directory output -json admin_identity
```

Paste the JSON into `ADMIN_IDENTITY` in the matching `dev-plan` or `prd-plan` GitHub Environment. The main Terraform root outputs `admin_portal_identity_config` with the authority, SPA client ID, and API scope used by the portal deployment. The API client ID GUID is the v2 token audience. The browser requests the delegated scope as `api://<api-client-id>/access_as_user`.

In **Entra ID → Enterprise applications**, open the matching `olga_admin_api_<environment>` and assign approved users or groups to `Olga.PlatformAdmin` or `Olga.CommunityAdmin`. Assign `Olga.AdminProvisioner` only to designated users who already have one of those admin roles. Assignments are made separately from this bootstrap. Core also enforces its database-backed admin and community access checks.

For the existing workforce dev and production apps, the first plan with this change imports the current `Olga.AdminProvisioner` role by its existing ID. Review the plan for an import without a replacement. For new workforce tenants, let Terraform create the role before assigning it in Entra.
