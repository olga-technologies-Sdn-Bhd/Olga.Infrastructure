output "admin_identity" {
  description = "Non-secret object for the ADMIN_IDENTITY GitHub Environment variable."
  value = {
    tenant_id      = lower(var.workforce_tenant_id)
    authority      = local.authority
    issuer         = "${local.authority}/v2.0"
    audience       = azuread_application_registration.api.client_id
    required_scope = local.scope
    spa_client_id  = azuread_application_registration.portal.client_id
    redirect_uri   = var.admin_portal_origin
    allowed_roles  = sort(keys(local.roles))
  }
}
