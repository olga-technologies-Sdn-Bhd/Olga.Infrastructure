# Admin Portal Entra bootstrap

This Terraform root manages two single-tenant registrations per environment in the workforce directory: `olga_admin_portal_<environment>` and `olga_admin_api_<environment>`. Keep the `dev` and `prd` backend keys separate, even when both environments use the same workforce tenant. The mobile External ID roots remain independent.

## Configure and review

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
