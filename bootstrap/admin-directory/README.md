# Admin Portal Entra bootstrap

This Terraform root manages two single-tenant registrations per environment in the workforce directory: `olga_admin_portal_<environment>` and `olga_admin_api_<environment>`. Keep the `dev` and `prd` backend keys separate, even when both environments use the same workforce tenant. The mobile External ID roots remain independent.

## Run in GitHub Actions

Create `dev-admin-directory-plan`, `dev-admin-directory`, `prd-admin-directory-plan`, and `prd-admin-directory` in the infrastructure repository. Restrict the dev environments to `develop` and the prd environments to `main`. Configure required reviewers and prevent self-review on both apply environments before granting them Azure access.

Configure these GitHub Environment variables for each plan/apply pair:

| Variable | Value |
| --- | --- |
| `AZURE_CLIENT_ID` | Application client ID of the OIDC principal for that job. Use separate plan and apply principals. |
| `AZURE_TENANT_ID` | Workforce directory ID. The workflow expects the state storage subscription to use this same tenant. |
| `AZURE_SUBSCRIPTION_ID` | State storage subscription ID |
| `TFSTATE_RESOURCE_GROUP`, `TFSTATE_STORAGE_ACCOUNT`, `TFSTATE_CONTAINER` | Matching state storage settings in both jobs. The workflow selects the state key for the target environment. |
| `ADMIN_PORTAL_ORIGIN` | Plan job only. Exact HTTPS origin of the target Static Web App or approved custom domain. |
| `ADMIN_DIRECTORY_OWNER_OBJECT_ID` | Plan job only. Service principal **object ID** of the corresponding apply identity, found under Enterprise applications. |

Create a GitHub OIDC federated credential for each principal with the exact GitHub Environment as its subject. Both principals need Storage Blob Data Contributor on the state container for state access and locking. Grant the plan principal Microsoft Graph `Application.Read.All` and the apply principal `Application.ReadWrite.OwnedBy`, with admin consent. The apply principal owns the managed applications and service principals. Keep the Graph permissions off the general infrastructure deployment identities.

In **Actions → Admin Directory - Plan and Apply**, select `develop` and `dev` for the first run, with **apply** unchecked. To deploy, run again with **apply** checked. Review that run's saved plan, then approve the apply job. It uses the reviewed plan and rejects plans that delete or replace resources. Copy the JSON from the successful apply job summary into `ADMIN_IDENTITY` in `dev-plan` before running **Terraform - Validate, Plan, Apply**. For production, use `main`, `prd`, and `prd-plan`.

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

In **Entra ID → Enterprise applications**, open the matching `olga_admin_api_<environment>` and assign approved users or groups to `Olga.PlatformAdmin` or `Olga.CommunityAdmin`. Assignments are made separately from this bootstrap. Core also enforces its database-backed admin and community access checks.
