# Azure OpenAI and NLP application delivery inputs for development.
# Combine with environments/dev.external-identity.tfvars.example and the
# required subscription, ownership, budget, and image values for a full plan.
environment = "dev"
location    = "malaysiawest"
# Keep compute and databases in Malaysia West while placing Blob Storage in a
# region that supports Defender for Storage on-upload malware scanning.
storage_location = "southeastasia"

enable_admin_static_web_app   = true
admin_static_web_app_location = "eastasia"
admin_static_web_app_sku_tier = "Free"
admin_identity = {
  tenant_id      = "00000000-0000-0000-0000-000000000000"
  authority      = "https://login.microsoftonline.com/00000000-0000-0000-0000-000000000000"
  issuer         = "https://login.microsoftonline.com/00000000-0000-0000-0000-000000000000/v2.0"
  audience       = "api://00000000-0000-0000-0000-000000000000"
  required_scope = "access_as_user"
  spa_client_id  = "00000000-0000-0000-0000-000000000000"
  redirect_uri   = "https://admin-dev.example.com"
  allowed_roles  = ["Olga.PlatformAdmin", "Olga.CommunityAdmin"]
}

enable_azure_openai                    = true
azure_openai_location                  = "australiaeast"
azure_openai_model_version             = "1"
nlp_model_version                      = "azure-text-embedding-3-small-1536-v1"
azure_openai_embedding_deployment_name = "text-embedding-3-small"
azure_openai_embedding_capacity        = 10

nlp_application_delivery_enabled        = true
nlp_worker_application_delivery_enabled = true
core_api_min_replicas                   = 1
core_worker_min_replicas                = 1
nlp_api_min_replicas                    = 0

# Optional paid services remain off in development. Enabling Service Bus also
# creates the dedicated Core worker; min_replicas=1 continuously drains its DB outbox.
enable_service_bus       = true
enable_signalr           = true
enable_notification_hubs = true
enable_content_safety    = true
# Mobile attachment downloads remain blocked until Defender reports a clean verdict.
enable_malware_scanning = true

# Keep false: this flag is reserved for the later mobile token migration.
# AdminAuthentication protects only /v1/admin/* and /v1/platform-admin/*.
core_authentication_enforced = false
