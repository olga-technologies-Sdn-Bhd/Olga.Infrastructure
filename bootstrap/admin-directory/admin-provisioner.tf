locals {
  # Preserve existing app role IDs so assignments stay attached during import.
  existing_admin_provisioner_roles = {
    dev = {
      application_id = "/applications/f0c3bbb4-b889-41b3-b87f-ba658121c3ea"
      role_id        = "7363351f-6eb6-49f8-8dae-ff77cd1f1540"
    }
    prd = {
      application_id = "/applications/ada4b78d-199a-4951-ba2e-844b0dcae17f"
      role_id        = "2f33377e-fb71-4d64-b202-e4b140998d0e"
    }
  }
  existing_admin_provisioner_role = (
    lower(var.workforce_tenant_id) == "9972baa6-9591-43d7-8b13-59da8e6f1a72"
    ? lookup(local.existing_admin_provisioner_roles, var.environment, null)
    : null
  )
}

resource "random_uuid" "admin_provisioner" {
  count = local.existing_admin_provisioner_role == null ? 1 : 0
}

# Keep this role out of admin_identity.allowed_roles. Core checks it separately
# alongside the user's regular Platform Admin or Community Admin access.
resource "azuread_application_app_role" "admin_provisioner" {
  application_id       = azuread_application_registration.api.id
  role_id              = local.existing_admin_provisioner_role == null ? random_uuid.admin_provisioner[0].result : local.existing_admin_provisioner_role.role_id
  allowed_member_types = ["User"]
  display_name         = "OLGA Admin Provisioner"
  value                = "Olga.AdminProvisioner"
  description          = "Grant community administrator access through the OLGA Admin Portal."
}

import {
  for_each = local.existing_admin_provisioner_role == null ? {} : { existing = local.existing_admin_provisioner_role }
  to       = azuread_application_app_role.admin_provisioner
  id       = "${each.value.application_id}/appRoles/${each.value.role_id}"
}
