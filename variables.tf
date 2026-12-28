variable "subscription_id" {
  description = "Azure subscription receiving the OLGA environment."
  type        = string
}

variable "tenant_id" {
  description = "Microsoft Entra tenant containing the Azure subscription."
  type        = string
}

variable "environment" {
  description = "Deployment environment name."
  type        = string
  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "environment must be dev or prod."
  }
}

variable "location" {
  description = "Approved Azure region after service-availability and residency review."
  type        = string
  default     = "malaysiawest"
}

variable "storage_location" {
  description = "Optional Azure region for Blob Storage. Malware-scanned storage falls back from Malaysia West to Southeast Asia when omitted."
  type        = string
  default     = null

  validation {
    condition     = var.storage_location == null ? true : trimspace(var.storage_location) != ""
    error_message = "storage_location must be null or a non-empty Azure region name."
  }
}

variable "external_identity" {
  description = "Non-secret Microsoft Entra External ID configuration for the active environment. Directory objects are bootstrapped separately; their identifiers are supplied here for mobile and future API configuration outputs."
  type = object({
    tenant_id             = string
    tenant_subdomain      = string
    tenant_primary_domain = string
    location              = string
    mobile_redirect_uri   = string
    mobile_client_id      = string
    api_client_id         = string
  })

  validation {
    condition = alltrue([
      for id in [var.external_identity.tenant_id, var.external_identity.mobile_client_id, var.external_identity.api_client_id] :
      can(regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$", id))
    ])
    error_message = "External ID tenant, mobile client, and API client IDs must be UUIDs."
  }

  validation {
    condition = (
      can(regex("^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$", var.external_identity.tenant_subdomain)) &&
      can(regex("^[a-z0-9][a-z0-9.-]*\\.[a-z0-9-]{2,63}$", var.external_identity.tenant_primary_domain)) &&
      length(trimspace(var.external_identity.location)) > 0 &&
      can(regex("^[a-z][a-z0-9+.-]*://.+$", var.external_identity.mobile_redirect_uri))
    )
    error_message = "External ID tenant_subdomain, tenant_primary_domain, location, and mobile_redirect_uri must be valid non-empty values."
  }
}

variable "app_review_member_id" {
  description = "Verified demo member for App Review. Empty disables review sign-in."
  type        = string
  default     = ""
  nullable    = false
  validation {
    condition     = var.app_review_member_id == "" || can(regex("^mem_[A-Za-z0-9_-]{1,60}$", var.app_review_member_id))
    error_message = "Use the existing demo member ID (mem_...) or leave empty to disable App Review."
  }
}

variable "twilio_verify" {
  description = "Non-secret Twilio Verify configuration. Credentials are provisioned out-of-band in Key Vault before this feature is enabled."
  type = object({
    enabled              = optional(bool, false)
    account_sid          = optional(string)
    api_key_sid          = optional(string)
    verify_service_sid   = optional(string)
    default_country_code = optional(string, "MY")
    token_ttl_seconds    = optional(number, 300)
  })
  default = {}

  validation {
    condition = (
      var.twilio_verify.account_sid == null
      ? !var.twilio_verify.enabled
      : can(regex("^AC[0-9a-fA-F]{32}$", var.twilio_verify.account_sid))
    )
    error_message = "twilio_verify.account_sid is required when enabled and, when set, must be a valid AC-prefixed Twilio Account SID."
  }

  validation {
    condition = (
      var.twilio_verify.api_key_sid == null
      ? !var.twilio_verify.enabled
      : can(regex("^SK[0-9a-fA-F]{32}$", var.twilio_verify.api_key_sid))
    )
    error_message = "twilio_verify.api_key_sid is required when enabled and, when set, must be a valid SK-prefixed Twilio API Key SID."
  }

  validation {
    condition = (
      var.twilio_verify.verify_service_sid == null
      ? !var.twilio_verify.enabled
      : can(regex("^VA[0-9a-fA-F]{32}$", var.twilio_verify.verify_service_sid))
    )
    error_message = "twilio_verify.verify_service_sid is required when enabled and, when set, must be a valid VA-prefixed Twilio Verify Service SID."
  }

  validation {
    condition     = can(regex("^[A-Z]{2}$", var.twilio_verify.default_country_code))
    error_message = "twilio_verify.default_country_code must be a two-letter uppercase ISO country code."
  }

  validation {
    condition     = var.twilio_verify.token_ttl_seconds >= 120 && var.twilio_verify.token_ttl_seconds <= 86400
    error_message = "twilio_verify.token_ttl_seconds must be between 120 and 86400 seconds."
  }
}

variable "owner" {
  type = string
}

variable "cost_center" {
  type    = string
  default = "olga-connect"
}

variable "expiry_date" {
  description = "ISO date used by development-environment governance."
  type        = string
}

variable "budget_amount_usd" {
  description = "Optional monthly resource-group budget override. Defaults to USD 150 for dev and USD 700 for prod."
  type        = number
  default     = null

  validation {
    condition     = var.budget_amount_usd == null ? true : var.budget_amount_usd > 0
    error_message = "budget_amount_usd must be greater than zero when provided."
  }
}

variable "budget_alert_emails" {
  description = "Email recipients for dev and prod resource-group budget alerts and production operational alerts."
  type        = list(string)
  default     = ["sreedharan@ol-ga.com"]
}

variable "postgres_admin_username" {
  type    = string
  default = "olga_migration_admin"
}

variable "postgres_connection_string_override" {
  description = "Optional development-only value for the postgresql-connection Key Vault secret. Production always uses the generated migration-administrator connection string."
  type        = string
  default     = null
  sensitive   = true
}

variable "postgres_sku_name" {
  type    = string
  default = "B_Standard_B1ms"
}

variable "postgres_storage_mb" {
  type    = number
  default = 32768
}

variable "postgres_prod_sku_name" {
  description = "Production PostgreSQL compute SKU. Development continues to use postgres_sku_name."
  type        = string
  default     = "GP_Standard_D2ds_v5"

  validation {
    condition     = startswith(var.postgres_prod_sku_name, "GP_") || startswith(var.postgres_prod_sku_name, "MO_")
    error_message = "postgres_prod_sku_name must be a General Purpose or Memory Optimized SKU."
  }
}

variable "postgres_prod_storage_mb" {
  description = "Production PostgreSQL storage in MiB. Development continues to use postgres_storage_mb."
  type        = number
  default     = 131072

  validation {
    condition     = var.postgres_prod_storage_mb >= 32768
    error_message = "postgres_prod_storage_mb must be at least 32768 MiB."
  }
}

variable "postgres_prod_geo_redundant_backup_enabled" {
  description = "Enable geo-redundant PostgreSQL backups in production only when the selected Azure region supports them. Malaysia West does not currently support this capability."
  type        = bool
  default     = false
}

variable "postgres_prod_high_availability_enabled" {
  description = "Provision a zone-redundant PostgreSQL standby in production. Disabled by default for the MVP cost baseline."
  type        = bool
  default     = false
}

variable "postgres_allowed_extensions" {
  description = "PostgreSQL extensions allowlisted through the azure.extensions server parameter."
  type        = list(string)
  default     = ["vector", "pg_stat_statements", "temporal_tables"]

  validation {
    condition = alltrue([
      for required in ["vector", "pg_stat_statements", "temporal_tables"] :
      contains([for extension in var.postgres_allowed_extensions : lower(trimspace(extension))], required)
    ])
    error_message = "postgres_allowed_extensions must include vector, pg_stat_statements, and temporal_tables."
  }
}

variable "postgres_access_by_environment" {
  description = "Non-secret PostgreSQL administration access settings keyed by Terraform environment. Public access remains disabled when an environment is absent or has no firewall rules."
  type = map(object({
    entra_admin = object({
      object_id      = string
      principal_name = string
      principal_type = optional(string, "User")
    })
    firewall_rules = map(object({
      start_ip_address = string
      end_ip_address   = string
    }))
  }))
  default = {}

  validation {
    condition = alltrue(flatten([
      for access in values(var.postgres_access_by_environment) : [
        for rule in values(access.firewall_rules) :
        can(cidrnetmask("${rule.start_ip_address}/32")) &&
        can(cidrnetmask("${rule.end_ip_address}/32")) &&
        rule.start_ip_address == rule.end_ip_address
      ]
    ]))
    error_message = "PostgreSQL administrator firewall rules must be exact IPv4 /32 rules with identical start and end addresses."
  }

  validation {
    condition = alltrue([
      for access in values(var.postgres_access_by_environment) :
      contains(["User", "Group", "ServicePrincipal"], access.entra_admin.principal_type)
    ])
    error_message = "PostgreSQL Entra administrator principal_type must be User, Group, or ServicePrincipal."
  }
}

variable "platform_administrator_principal_ids_by_environment" {
  description = "Microsoft Entra object IDs that receive OLGA platform control-plane and service data-plane administrator access, keyed by Terraform environment."
  type        = map(set(string))
  default     = {}

  validation {
    condition = alltrue(flatten([
      for principal_ids in values(var.platform_administrator_principal_ids_by_environment) : [
        for principal_id in principal_ids : can(regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$", principal_id))
      ]
    ]))
    error_message = "platform administrator principal IDs must be Microsoft Entra object-ID UUIDs."
  }
}

variable "core_api_image" {
  description = "Core API bootstrap image used when the Container App is created. The Core delivery workflow owns later image revisions."
  type        = string
  default     = "mcr.microsoft.com/azuredocs/containerapps-helloworld:latest"
}

variable "core_worker_image" {
  description = "Core worker bootstrap image used when its Container App is created. The Core delivery workflow owns later image revisions."
  type        = string
  default     = "mcr.microsoft.com/azuredocs/containerapps-helloworld:latest"
}

variable "nlp_api_image" {
  description = "NLP API bootstrap image used when the Container App is created. The NLP delivery workflow owns later image revisions."
  type        = string
  default     = "mcr.microsoft.com/azuredocs/containerapps-helloworld:latest"
}

variable "nlp_worker_image" {
  description = "NLP worker bootstrap image used when the Container App is created."
  type        = string
  default     = "mcr.microsoft.com/azuredocs/containerapps-helloworld:latest"
}

variable "use_acr_images" {
  description = "Compatibility switch that enables ACR delivery for both APIs. Prefer the Core-specific switch for a Core-only release."
  type        = bool
  default     = false
}

variable "core_application_delivery_enabled" {
  description = "Configure Core API for its ACR-hosted .NET image on port 8080."
  type        = bool
  default     = true
}

variable "core_health_probes_enabled" {
  description = "Enable Core liveness (/health) and database-readiness (/ready) probes."
  type        = bool
  default     = true
}

variable "core_api_min_replicas" {
  description = "Minimum Core API replicas. Defaults to 1 in dev and 2 in prod when omitted."
  type        = number
  default     = null

  validation {
    condition = var.core_api_min_replicas == null || (
      (var.environment == "prod" && var.core_api_min_replicas >= 2 && var.core_api_min_replicas <= 5) ||
      (var.environment == "dev" && contains([0, 1], var.core_api_min_replicas))
    )
    error_message = "core_api_min_replicas must be 0 or 1 in development, or between 2 and 5 in production."
  }
}

variable "signalr_messaging_logs_enabled" {
  description = "Enable SignalR per-message diagnostics. Defaults to false in dev and true in prod."
  type        = bool
  default     = null
}

variable "core_worker_min_replicas" {
  description = "Minimum Core worker replicas. Defaults to 1 in dev and 2 in prod when Service Bus is enabled. Dev may set 0 only when accepting paused outbox/content-scan processing."
  type        = number
  default     = null

  validation {
    condition = var.core_worker_min_replicas == null ? true : (
      (var.environment == "prod" && var.core_worker_min_replicas >= 2 && var.core_worker_min_replicas <= 4) ||
      (var.environment == "dev" && contains([0, 1], var.core_worker_min_replicas))
    )
    error_message = "core_worker_min_replicas must be 0 or 1 in development, or between 2 and 4 in production."
  }
}

variable "admin_identity" {
  description = "Microsoft Entra configuration for the Admin Portal and Core admin-only JWT boundary. Keep separate from the mobile External ID registration."
  type = object({
    tenant_id      = string
    authority      = string
    issuer         = string
    audience       = string
    required_scope = string
    spa_client_id  = string
    redirect_uri   = string
    allowed_roles  = set(string)
  })
  default  = null
  nullable = true

  validation {
    condition = var.admin_identity == null || (
      can(regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$", var.admin_identity.tenant_id)) &&
      can(regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$", var.admin_identity.spa_client_id)) &&
      can(regex("^https://", var.admin_identity.authority)) &&
      can(regex("^https://", var.admin_identity.issuer)) &&
      can(regex("^https://[^/]+/?$", var.admin_identity.redirect_uri)) &&
      length(trimspace(var.admin_identity.audience)) > 0 &&
      length(trimspace(var.admin_identity.required_scope)) > 0 &&
      var.admin_identity.allowed_roles == toset(["Olga.PlatformAdmin", "Olga.CommunityAdmin"])
    )
    error_message = "admin_identity must provide valid Entra identifiers/URLs, an HTTPS redirect origin without a path, and exactly the Olga.PlatformAdmin and Olga.CommunityAdmin roles."
  }
}

variable "require_verified_member_email" {
  description = "Require server-validated email proof whenever an email is supplied for registration or sign-in. Enable with the updated mobile release; may be disabled during a coordinated legacy-client transition."
  type        = bool
  default     = true
}

variable "external_identity_required_roles" {
  description = "Non-secret External ID application-role values enforced by the Core API in addition to access_as_user. Leave empty until roles are defined and assigned in the external directory."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for role in var.external_identity_required_roles : length(trimspace(role)) > 0])
    error_message = "external_identity_required_roles cannot contain blank values."
  }
}

variable "nlp_application_delivery_enabled" {
  description = "Configure NLP API for its ACR-hosted .NET image on port 8080."
  type        = bool
  default     = true
}

variable "nlp_worker_application_delivery_enabled" {
  description = "Configure the NLP worker to pull its workload image from ACR."
  type        = bool
  default     = true
}

variable "nlp_health_probes_enabled" {
  description = "Enable NLP liveness (/health) and database-readiness (/ready) probes."
  type        = bool
  default     = true
}

variable "nlp_api_min_replicas" {
  description = "Minimum NLP API replicas. Defaults to 0 in dev and 2 in prod when omitted."
  type        = number
  default     = null

  validation {
    condition = var.nlp_api_min_replicas == null || (
      (var.environment == "prod" && var.nlp_api_min_replicas >= 2 && var.nlp_api_min_replicas <= 5) ||
      (var.environment == "dev" && contains([0, 1], var.nlp_api_min_replicas))
    )
    error_message = "nlp_api_min_replicas must be 0 or 1 in development, or between 2 and 5 in production."
  }
}

variable "github_organization_subject" {
  description = "Immutable GitHub organization subject component in NAME@DATABASE_ID format."
  type        = string
  default     = "olga-technologies-Sdn-Bhd@324310778"

  validation {
    condition     = can(regex("^[^/@]+@[0-9]+$", var.github_organization_subject))
    error_message = "github_organization_subject must use NAME@DATABASE_ID format."
  }
}

variable "core_github_repository_subject" {
  description = "Immutable GitHub Core repository subject component in NAME@DATABASE_ID format."
  type        = string
  default     = "Olga.Core@1358930841"

  validation {
    condition     = can(regex("^[^/@]+@[0-9]+$", var.core_github_repository_subject))
    error_message = "core_github_repository_subject must use NAME@DATABASE_ID format."
  }
}

variable "nlp_github_repository_subject" {
  description = "Immutable GitHub NLP repository subject component in NAME@DATABASE_ID format."
  type        = string
  default     = "olga-nlp-api@1356082344"

  validation {
    condition     = can(regex("^[^/@]+@[0-9]+$", var.nlp_github_repository_subject))
    error_message = "nlp_github_repository_subject must use NAME@DATABASE_ID format."
  }
}

variable "database_github_repository_subject" {
  description = "Immutable GitHub database repository subject component in NAME@DATABASE_ID format."
  type        = string
  default     = "olga-database@1356201535"

  validation {
    condition     = can(regex("^[^/@]+@[0-9]+$", var.database_github_repository_subject))
    error_message = "database_github_repository_subject must use NAME@DATABASE_ID format."
  }
}

variable "enable_api_management" {
  type    = bool
  default = false
}

variable "apim_publisher_name" {
  type    = string
  default = "OLGA Connect"
}

variable "apim_publisher_email" {
  type    = string
  default = "platform@example.invalid"
}

variable "enable_admin_static_web_app" {
  description = "Provision the Azure Static Web App that hosts the admin portal SPA."
  type        = bool
  default     = false
}

variable "admin_static_web_app_location" {
  description = "Azure Static Web Apps deployment region. This is separate from the primary workload region because service availability differs."
  type        = string
  default     = "eastasia"
}

variable "admin_static_web_app_sku_tier" {
  description = "Azure Static Web Apps plan. Use Free for development and Standard when production requires an SLA or network restrictions."
  type        = string
  default     = "Free"

  validation {
    condition     = contains(["Free", "Standard"], var.admin_static_web_app_sku_tier)
    error_message = "admin_static_web_app_sku_tier must be Free or Standard."
  }
}

variable "enable_azure_openai" {
  description = "Provision the private Azure OpenAI account and embedding deployment."
  type        = bool
  default     = true
}

variable "azure_openai_location" {
  description = "Azure region approved for the Azure OpenAI embedding deployment; it may differ from the primary workload region."
  type        = string
  default     = "australiaeast"
}

variable "azure_openai_model_version" {
  description = "Approved Azure model catalog version for text-embedding-3-small."
  type        = string
  default     = "1"

  validation {
    condition     = var.azure_openai_model_version == "1"
    error_message = "text-embedding-3-small currently requires the approved Azure model version 1."
  }
}

variable "nlp_model_version" {
  description = "Stable NLP application model identifier; must match the active nlp.nlp_model_version record."
  type        = string
  default     = "azure-text-embedding-3-small-1536-v1"

  validation {
    condition     = var.nlp_model_version == trimspace(var.nlp_model_version) && length(var.nlp_model_version) > 0 && length(var.nlp_model_version) <= 128
    error_message = "nlp_model_version must be between 1 and 128 characters with no leading or trailing whitespace."
  }
}

variable "azure_openai_embedding_deployment_name" {
  description = "Stable deployment name used by NLP workloads when requesting embeddings."
  type        = string
  default     = "text-embedding-3-small"
}

variable "azure_openai_embedding_capacity" {
  description = "Standard deployment capacity in thousands of tokens per minute."
  type        = number
  default     = 10

  validation {
    condition     = var.azure_openai_embedding_capacity >= 1
    error_message = "azure_openai_embedding_capacity must be at least 1."
  }
}

variable "enable_content_safety" {
  description = "Provision Azure AI Content Safety for Core worker consumption. Enabled by default for the standard chat platform."
  type        = bool
  default     = true
}

variable "enable_malware_scanning" {
  description = "Enable Defender for Storage on-upload malware scanning and blob-index result tags. Required for downloadable user uploads."
  type        = bool
  default     = true
}

variable "malware_scanning_monthly_cap_gb" {
  description = "Maximum monthly GB scanned by Defender for Storage on-upload malware scanning."
  type        = number
  default     = 100

  validation {
    condition     = var.malware_scanning_monthly_cap_gb >= 1
    error_message = "malware_scanning_monthly_cap_gb must be at least 1."
  }
}

variable "enable_signalr" {
  description = "Provision Azure SignalR for managed realtime delivery. Enabled by default for the standard chat platform."
  type        = bool
  default     = true
}

variable "enable_notification_hubs" {
  description = "Provision Notification Hubs resources and a send-only backend authorization rule. Enabled by default; APNS/FCM provider credentials are configured separately and never enter Terraform."
  type        = bool
  default     = true
}

variable "enable_service_bus" {
  description = "Provision the Core integration topology and dedicated Core worker. Enabled by default for the standard chat platform."
  type        = bool
  default     = true
}

variable "social_auth" {
  description = "Public web audience and Apple signing key ID. Enable after staging the existing Apple key in the environment vault."
  type = object({
    google_audience = string
    apple_key_id    = string
  })
  default = null
  validation {
    condition = var.social_auth == null ? true : (
      can(regex("^[0-9]+-[a-zA-Z0-9_-]+[.]apps[.]googleusercontent[.]com$", var.social_auth.google_audience)) &&
      can(regex("^[A-Z0-9]{10}$", var.social_auth.apple_key_id))
    )
    error_message = "Set the Google Web client ID and the Apple key ID for this environment."
  }
}
