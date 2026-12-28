variable "resource_group_name" { type = string }
variable "location" { type = string }
variable "environment" { type = string }
variable "suffix" { type = string }
variable "tags" { type = map(string) }
variable "container_apps_subnet_id" { type = string }
variable "private_endpoint_subnet_id" { type = string }
variable "virtual_network_id" { type = string }
variable "log_analytics_workspace_id" { type = string }
variable "log_analytics_workspace_guid" { type = string }
variable "application_insights_connection_string" {
  type      = string
  sensitive = true
}
variable "acr_id" { type = string }
variable "acr_login_server" { type = string }
variable "postgres_connection_secret_uri" { type = string }
variable "service_token_secret_uri" { type = string }
variable "identity_master_key_secret_uri" { type = string }
variable "key_vault_id" { type = string }
variable "key_vault_uri" { type = string }
variable "app_review_member_id" { type = string }
variable "twilio_verify" {
  type = object({
    enabled              = bool
    account_sid          = optional(string)
    api_key_sid          = optional(string)
    verify_service_sid   = optional(string)
    default_country_code = string
    token_ttl_seconds    = number
  })
}
variable "storage_blob_endpoint" { type = string }
variable "servicebus_fully_qualified_namespace" {
  type     = string
  nullable = true
}
variable "core_identity_id" { type = string }
variable "core_identity_principal_id" { type = string }
variable "core_identity_client_id" { type = string }
variable "core_worker_identity_id" { type = string }
variable "core_worker_identity_client_id" { type = string }
variable "core_worker_identity_principal_id" { type = string }
variable "nlp_identity_id" { type = string }
variable "nlp_identity_client_id" { type = string }
variable "nlp_identity_principal_id" { type = string }
variable "worker_identity_id" { type = string }
variable "worker_identity_client_id" { type = string }
variable "worker_identity_principal_id" { type = string }
variable "core_deploy_identity_principal_id" { type = string }
variable "nlp_deploy_identity_principal_id" { type = string }
variable "database_migration_identity_id" { type = string }
variable "database_migration_identity_principal_id" { type = string }
variable "database_deploy_identity_principal_id" { type = string }
variable "core_api_image" { type = string }
variable "core_worker_image" { type = string }
variable "nlp_api_image" { type = string }
variable "nlp_worker_image" { type = string }
variable "core_application_delivery_enabled" { type = bool }
variable "core_health_probes_enabled" { type = bool }
variable "core_api_min_replicas" { type = number }
variable "core_worker_enabled" { type = bool }
variable "core_worker_min_replicas" { type = number }
variable "external_identity_authority" { type = string }
variable "external_identity_tenant_id" { type = string }
variable "privacy_deletion_entra_client_id" {
  type     = string
  default  = null
  nullable = true
}
variable "privacy_deletion_entra_secret_uri" {
  type     = string
  default  = null
  nullable = true
}
variable "external_identity_client_id" { type = string }
variable "external_identity_mobile_client_id" { type = string }
variable "require_verified_member_email" { type = bool }
variable "external_identity_audience" { type = string }
variable "external_identity_issuer" { type = string }
variable "external_identity_required_scope" { type = string }
variable "external_identity_required_roles" { type = list(string) }
variable "admin_identity_issuer" { type = string }
variable "admin_identity_audience" { type = string }
variable "admin_identity_required_scope" { type = string }
variable "admin_identity_allowed_roles" { type = set(string) }
variable "admin_portal_origin" { type = string }
variable "nlp_application_delivery_enabled" { type = bool }
variable "nlp_worker_application_delivery_enabled" { type = bool }
variable "nlp_health_probes_enabled" { type = bool }
variable "nlp_api_min_replicas" { type = number }
variable "signalr_messaging_logs_enabled" { type = bool }
variable "enable_api_management" { type = bool }
variable "apim_publisher_name" { type = string }
variable "apim_publisher_email" { type = string }
variable "enable_admin_static_web_app" { type = bool }
variable "admin_static_web_app_location" { type = string }
variable "admin_static_web_app_sku_tier" { type = string }
variable "enable_azure_openai" { type = bool }
variable "azure_openai_location" { type = string }
variable "azure_openai_model_version" { type = string }
variable "nlp_model_version" { type = string }
variable "azure_openai_embedding_deployment_name" { type = string }
variable "azure_openai_embedding_capacity" { type = number }
variable "enable_content_safety" { type = bool }
variable "enable_malware_scanning" { type = bool }
variable "enable_signalr" { type = bool }
variable "enable_notification_hubs" { type = bool }

variable "social_auth" {
  type = object({
    google_audience = string
    apple_key_id    = string
  })
  default = null
}
