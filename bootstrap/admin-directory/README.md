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

## Production rollout

Use the workforce Entra tenant that hosts production administrators. The Admin Directory workflow runs from `main`, plans in `prd-plan`, and applies in the protected `prd` GitHub environment. Its state key is `olga/admin-directory/prd.tfstate`.

### 1. Prepare the production environments

1. Confirm the reviewed Admin Directory workflow and Terraform configuration are on `main`.
2. In **GitHub → Settings → Environments**, verify `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`, `TFSTATE_RESOURCE_GROUP`, `TFSTATE_STORAGE_ACCOUNT`, and `TFSTATE_CONTAINER` in both `prd-plan` and `prd`. Both jobs must target the same production backend. Verify that each OIDC identity trusts the subject for its own GitHub environment and that `prd` requires reviewer approval.
3. Set these additional **environment variables** in `prd-plan`:

   | Variable | Production value |
   | --- | --- |
   | `ADMIN_PORTAL_ORIGIN` | Exact HTTPS origin of the production Static Web App or approved custom domain, with no callback path. |
   | `ADMIN_DIRECTORY_OWNER_OBJECT_ID` | Entra service principal **Object ID** for the `AZURE_CLIENT_ID` configured in **`prd`**. Look it up in the workforce tenant under **Enterprise applications**. |

4. In the workforce tenant, verify these Microsoft Graph **application permissions** have admin consent:

   | GitHub environment | Permission |
   | --- | --- |
   | `prd-plan` | `Application.Read.All` |
   | `prd` | `Application.ReadWrite.OwnedBy` |

   An active Privileged Role Administrator or Global Administrator can grant consent. For an app registration, use **API permissions → Microsoft Graph → Application permissions → Grant admin consent**. For a managed identity, [assign the Graph app role directly to its service principal](https://learn.microsoft.com/en-us/powershell/entra-powershell/grant-api-permissions-managed-identity). If the production portal origin has yet to be selected, resolve it before dispatching.

### 2. Plan and apply

1. In **Actions → Admin Directory - Plan and Apply**, choose **Run workflow**. Select branch `main`, environment `prd`, and leave **apply** unchecked for the first run.
2. Review the plan against the intended `olga_admin_api_prd` and `olga_admin_portal_prd` registrations. Check the portal redirect origin and the apply principal’s Object ID. If either registration already exists outside Terraform state, reconcile it before approving any creates for it.
3. Dispatch again from `main` for `prd` with **apply** checked. Have a production reviewer inspect the fresh plan and approve the `prd` job when it matches the intended changes. Keep the workflow’s delete and replacement checks enabled.
4. Verify **Apply the reviewed plan** and **Publish Admin Portal configuration** both succeed. If the apply reports existing owner assignments, use the recovery below before continuing.

### 3. Recover existing owner assignments if needed

In dev, Entra already had the owner assignments when Terraform tried to create them. If production reports the same `already exists` error for `azuread_application_owner.api` or `azuread_application_owner.portal`, use the full production import ID from each error. Confirm the application Object IDs belong to the two `*_prd` registrations and that the owner Object ID matches `prd-plan`’s `ADMIN_DIRECTORY_OWNER_OBJECT_ID`.

Use a reviewed PR to `main` to add the necessary production import blocks. The existing [dev imports](imports.tf) are scoped to dev. For production, include only the blocks for owner assignments that the apply reported as already existing, and replace each placeholder with the full ID copied from the production error:

```hcl
import {
  for_each = var.environment == "prd" ? toset(["<full-production-api-owner-import-id>"]) : toset([])
  to       = azuread_application_owner.api
  id       = each.value
}

import {
  for_each = var.environment == "prd" ? toset(["<full-production-portal-owner-import-id>"]) : toset([])
  to       = azuread_application_owner.portal
  id       = each.value
}
```

The IDs use `/applications/<application-object-id>/owners/<owner-object-id>`. After merging, start a **fresh** `main` / `prd` run with **apply** checked. If both owner assignments were the only failures, expect **2 imports, 0 adds, 0 changes, 0 destroys**. Review any remaining work before approval. If the plan wants to create either registration again, check the production backend and Terraform state before proceeding. [Owner import reference](https://registry.terraform.io/providers/hashicorp/azuread/latest/docs/resources/application_owner)

If registration creation itself returns `403`, check the effective Graph role on the service principal identified by `prd`’s `AZURE_CLIENT_ID` in the configured workforce tenant. Owner imports only apply once the registrations and owner assignments exist.

### 4. Hand off to production infrastructure

1. Copy the `admin_identity` JSON from the successful production run summary into the `ADMIN_IDENTITY` environment variable in **`prd-plan`**. Verify the audience is the production API client ID, `spa_client_id` is the production portal client ID, and `redirect_uri` matches `ADMIN_PORTAL_ORIGIN`.
2. In **Entra → Enterprise applications → `olga_admin_api_prd` → Users and groups**, assign approved users or groups to `Olga.PlatformAdmin` or `Olga.CommunityAdmin` as appropriate. Core also enforces its database-backed admin and community access checks.
3. Dispatch **Terraform - Validate, Plan, Apply** from `main` with environment `prd`. Review and approve the separate production infrastructure plan. After deployment, verify an approved admin can sign in at the production portal origin and access an authorized admin operation.

See the [Terraform CI/CD guide](../../docs/TERRAFORM_CI_CD.md) for the existing workflow and approval configuration.
