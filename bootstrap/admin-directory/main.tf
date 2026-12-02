provider "azuread" {
  tenant_id = var.workforce_tenant_id
}

data "azuread_client_config" "current" {}

locals {
  authority       = "https://login.microsoftonline.com/${lower(var.workforce_tenant_id)}"
  owner_object_id = coalesce(var.application_owner_object_id, data.azuread_client_config.current.object_id)
  scope           = "access_as_user"
  roles = {
    "Olga.PlatformAdmin"  = "Manage OLGA across the platform."
    "Olga.CommunityAdmin" = "Manage authorized OLGA communities."
  }
}

resource "random_uuid" "scope" {}

resource "random_uuid" "role" {
  for_each = local.roles
}

resource "azuread_application_registration" "api" {
  display_name                   = "olga_admin_api_${var.environment}"
  sign_in_audience               = "AzureADMyOrg"
  requested_access_token_version = 2

  lifecycle {
    prevent_destroy = true
  }
}

resource "azuread_application_registration" "portal" {
  display_name     = "olga_admin_portal_${var.environment}"
  sign_in_audience = "AzureADMyOrg"

  lifecycle {
    prevent_destroy = true
  }
}

resource "azuread_application_owner" "api" {
  application_id  = azuread_application_registration.api.id
  owner_object_id = local.owner_object_id
}

resource "azuread_application_owner" "portal" {
  application_id  = azuread_application_registration.portal.id
  owner_object_id = local.owner_object_id
}

resource "azuread_application_identifier_uri" "api" {
  application_id = azuread_application_registration.api.id
  identifier_uri = "api://${azuread_application_registration.api.client_id}"
}

resource "azuread_application_permission_scope" "admin" {
  application_id             = azuread_application_registration.api.id
  scope_id                   = random_uuid.scope.result
  value                      = local.scope
  type                       = "Admin"
  admin_consent_display_name = "Access the OLGA Admin API"
  admin_consent_description  = "Allow the OLGA Admin Portal to call the Admin API as the signed-in administrator."
  user_consent_display_name  = "Access the OLGA Admin API"
  user_consent_description   = "Allow the OLGA Admin Portal to call the Admin API on your behalf."
}

resource "azuread_application_app_role" "admin" {
  for_each = local.roles

  application_id       = azuread_application_registration.api.id
  role_id              = random_uuid.role[each.key].result
  allowed_member_types = ["User"]
  display_name         = each.key
  value                = each.key
  description          = each.value
}

resource "azuread_application_redirect_uris" "portal" {
  application_id = azuread_application_registration.portal.id
  type           = "SPA"
  redirect_uris  = [var.admin_portal_origin]
}

resource "azuread_application_api_access" "portal" {
  application_id = azuread_application_registration.portal.id
  api_client_id  = azuread_application_registration.api.client_id
  scope_ids      = [azuread_application_permission_scope.admin.scope_id]
}

resource "azuread_application_pre_authorized" "portal" {
  application_id       = azuread_application_registration.api.id
  authorized_client_id = azuread_application_registration.portal.client_id
  permission_ids       = [azuread_application_permission_scope.admin.scope_id]
}

resource "azuread_service_principal" "api" {
  client_id                    = azuread_application_registration.api.client_id
  app_role_assignment_required = true
  owners                       = [local.owner_object_id]
}

resource "azuread_service_principal" "portal" {
  client_id = azuread_application_registration.portal.client_id
  owners    = [local.owner_object_id]
}
