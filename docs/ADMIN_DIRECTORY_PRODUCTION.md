# Production Admin Directory rollout

Use the workforce Entra tenant that hosts production administrators. The Admin Directory workflow runs from `main`, plans in `prd-plan`, and applies in the protected `prd` GitHub environment. Its state key is `olga/admin-directory/prd.tfstate`.

## 1. Prepare the production environments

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

## 2. Plan and apply

1. In **Actions → Admin Directory - Plan and Apply**, choose **Run workflow**. Select branch `main`, environment `prd`, and leave **apply** unchecked for the first run.
2. Review the plan against the intended `olga_admin_api_prd` and `olga_admin_portal_prd` registrations. Check the portal redirect origin and the apply principal’s Object ID. If either registration already exists outside Terraform state, reconcile it before approving any creates for it.
3. Dispatch again from `main` for `prd` with **apply** checked. Have a production reviewer inspect the fresh plan and approve the `prd` job when it matches the intended changes. Keep the workflow’s delete and replacement checks enabled.
4. Verify **Apply the reviewed plan** and **Publish Admin Portal configuration** both succeed. If the apply reports existing owner assignments, use the recovery below before continuing.

## 3. Recover existing owner assignments if needed

In dev, Entra already had the owner assignments when Terraform tried to create them. If production reports the same `already exists` error for `azuread_application_owner.api` or `azuread_application_owner.portal`, use the full production import ID from each error. Confirm the application Object IDs belong to the two `*_prd` registrations and that the owner Object ID matches `prd-plan`’s `ADMIN_DIRECTORY_OWNER_OBJECT_ID`.

Use a reviewed PR to `main` to add the necessary production import blocks. The existing [dev imports](../bootstrap/admin-directory/imports.tf) are scoped to dev. For production, include only the blocks for owner assignments that the apply reported as already existing, and replace each placeholder with the full ID copied from the production error:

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

## 4. Hand off to production infrastructure

1. Copy the `admin_identity` JSON from the successful production run summary into the `ADMIN_IDENTITY` environment variable in **`prd-plan`**. Verify the audience is the production API client ID, `spa_client_id` is the production portal client ID, and `redirect_uri` matches `ADMIN_PORTAL_ORIGIN`.
2. In **Entra → Enterprise applications → `olga_admin_api_prd` → Users and groups**, assign approved users or groups to `Olga.PlatformAdmin` or `Olga.CommunityAdmin` as appropriate. Core also enforces its database-backed admin and community access checks.
3. Dispatch **Terraform - Validate, Plan, Apply** from `main` with environment `prd`. Review and approve the separate production infrastructure plan. After deployment, verify an approved admin can sign in at the production portal origin and access an authorized admin operation.

See the [Admin Directory runbook](../bootstrap/admin-directory/README.md) and the [Terraform CI/CD guide](TERRAFORM_CI_CD.md) for the existing workflow and approval configuration.
