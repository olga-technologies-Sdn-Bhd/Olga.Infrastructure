locals {
  # Malaysia West does not offer Notification Hubs or Azure AI Content Safety.
  # Keep the primary workload there and place only these unsupported services in
  # the nearest shared supported Azure region.
  chat_auxiliary_location = var.location == "malaysiawest" ? "southeastasia" : var.location

  review_secrets = var.app_review_member_id == "" ? {} : {
    app-review-code = {
      key_vault_name = "app-review-code"
      env_name       = "AppReview__Code"
    }
  }
  auth_secrets = merge(local.twilio_core_secrets, local.review_secrets, var.social_auth == null ? {} : {
    apple-signin-key = {
      key_vault_name = "apple-signin-key"
      env_name       = "SocialAuth__ApplePrivateKey"
    }
  })
  social_settings = var.social_auth == null ? {} : {
    SocialAuth__GoogleAudience = var.social_auth.google_audience
    SocialAuth__AppleKeyId     = var.social_auth.apple_key_id
    SocialAuth__AppleTeamId    = "Y3X4KPFWM9"
    SocialAuth__AppleBundleId  = var.environment == "prod" ? "com.olga.connect" : "com.olga.dev.connect"
    SocialAuth__AppleServiceId = var.environment == "prod" ? "com.olga.connect.auth.prd" : "com.olga.connect.auth.dev"
  }
  twilio_core_secrets = var.twilio_verify.enabled ? {
    twilio-api-key-secret = {
      key_vault_name = "twilio-api-key-secret"
      env_name       = "Twilio__ApiKeySecret"
    }
    phone-auth-jwt-signing-key = {
      key_vault_name = "phone-auth-jwt-signing-key"
      env_name       = "PhoneAuthentication__SigningKey"
    }
  } : {}
}

resource "azurerm_container_app_environment" "this" {
  name                       = "cae-olga-${var.environment}-${var.suffix}"
  location                   = var.location
  resource_group_name        = var.resource_group_name
  infrastructure_subnet_id   = var.container_apps_subnet_id
  log_analytics_workspace_id = var.log_analytics_workspace_id
  zone_redundancy_enabled    = var.environment == "prod" ? true : null
  tags                       = var.tags

  workload_profile {
    name                  = "Consumption"
    workload_profile_type = "Consumption"
    minimum_count         = 0
    maximum_count         = 0
  }
}

resource "azurerm_role_assignment" "core_acr_pull" {
  scope                = var.acr_id
  role_definition_name = "AcrPull"
  principal_id         = var.core_identity_principal_id
}

resource "azurerm_role_assignment" "core_error_monitor" {
  scope                = var.log_analytics_workspace_id
  role_definition_name = "Log Analytics Data Reader"
  principal_id         = var.core_identity_principal_id
}

resource "azurerm_role_assignment" "core_worker_acr_pull" {
  scope                = var.acr_id
  role_definition_name = "AcrPull"
  principal_id         = var.core_worker_identity_principal_id
}

resource "azurerm_role_assignment" "nlp_acr_pull" {
  scope                = var.acr_id
  role_definition_name = "AcrPull"
  principal_id         = var.nlp_identity_principal_id
}

resource "azurerm_role_assignment" "nlp_worker_acr_pull" {
  scope                = var.acr_id
  role_definition_name = "AcrPull"
  principal_id         = var.worker_identity_principal_id
}

resource "azurerm_role_assignment" "core_deploy_acr_push" {
  scope                            = var.acr_id
  role_definition_name             = "AcrPush"
  principal_id                     = var.core_deploy_identity_principal_id
  skip_service_principal_aad_check = true
}

resource "azurerm_role_assignment" "nlp_deploy_acr_push" {
  scope                            = var.acr_id
  role_definition_name             = "AcrPush"
  principal_id                     = var.nlp_deploy_identity_principal_id
  skip_service_principal_aad_check = true
}

resource "azurerm_role_assignment" "database_migration_acr_pull" {
  scope                = var.acr_id
  role_definition_name = "AcrPull"
  principal_id         = var.database_migration_identity_principal_id
}

resource "azurerm_role_assignment" "database_deploy_acr_push" {
  scope                            = var.acr_id
  role_definition_name             = "AcrPush"
  principal_id                     = var.database_deploy_identity_principal_id
  skip_service_principal_aad_check = true
}

resource "azurerm_container_app_job" "database_migration" {
  name                         = "job-olga-database-${var.environment}"
  location                     = var.location
  resource_group_name          = var.resource_group_name
  container_app_environment_id = azurerm_container_app_environment.this.id
  workload_profile_name        = "Consumption"
  replica_timeout_in_seconds   = 1800
  replica_retry_limit          = 0
  tags                         = var.tags

  identity {
    type         = "UserAssigned"
    identity_ids = [var.database_migration_identity_id]
  }

  registry {
    server   = var.acr_login_server
    identity = var.database_migration_identity_id
  }

  secret {
    name                = "postgresql"
    key_vault_secret_id = var.postgres_connection_secret_uri
    identity            = var.database_migration_identity_id
  }

  manual_trigger_config {
    parallelism              = 1
    replica_completion_count = 1
  }

  template {
    container {
      name    = "database-migration"
      image   = "mcr.microsoft.com/azurelinux/base/core:3.0"
      cpu     = 0.25
      memory  = "0.5Gi"
      command = ["/bin/sh", "-c"]
      args    = ["echo 'No migration image supplied; refusing to run.' >&2; exit 1"]

      env {
        name        = "OLGA_POSTGRES_CONNECTION_STRING"
        secret_name = "postgresql"
      }

      env {
        name  = "SEED_MVP_POLICIES"
        value = "0"
      }
    }
  }

  depends_on = [azurerm_role_assignment.database_migration_acr_pull]
}

resource "azurerm_role_assignment" "database_deploy_job" {
  scope                            = azurerm_container_app_job.database_migration.id
  role_definition_name             = "Container Apps Jobs Operator"
  principal_id                     = var.database_deploy_identity_principal_id
  skip_service_principal_aad_check = true
}

resource "azurerm_container_app" "core_api" {
  name                         = "ca-olga-core-api-${var.environment}"
  container_app_environment_id = azurerm_container_app_environment.this.id
  resource_group_name          = var.resource_group_name
  workload_profile_name        = "Consumption"
  revision_mode                = "Single"
  tags                         = var.tags

  identity {
    type         = "UserAssigned"
    identity_ids = [var.core_identity_id]
  }

  secret {
    name                = "postgresql"
    key_vault_secret_id = var.postgres_connection_secret_uri
    identity            = var.core_identity_id
  }

  secret {
    name                = "service-token"
    key_vault_secret_id = var.service_token_secret_uri
    identity            = var.core_identity_id
  }

  secret {
    name                = "identity-protection-master-key"
    key_vault_secret_id = var.identity_master_key_secret_uri
    identity            = var.core_identity_id
  }

  dynamic "secret" {
    for_each = local.auth_secrets
    content {
      name                = secret.key
      key_vault_secret_id = "${var.key_vault_uri}secrets/${secret.value.key_vault_name}"
      identity            = var.core_identity_id
    }
  }

  dynamic "registry" {
    for_each = var.core_application_delivery_enabled ? [1] : []
    content {
      server   = var.acr_login_server
      identity = var.core_identity_id
    }
  }

  template {
    min_replicas = var.core_api_min_replicas
    max_replicas = var.environment == "prod" ? 5 : 1

    dynamic "http_scale_rule" {
      for_each = var.environment == "prod" ? [1] : []
      content {
        name                = "http-concurrency"
        concurrent_requests = "50"
      }
    }

    container {
      name   = "core-api"
      image  = var.core_api_image
      cpu    = var.environment == "prod" ? 0.5 : 0.25
      memory = var.environment == "prod" ? "1Gi" : "0.5Gi"

      env {
        name  = "Database__MaxPoolSize"
        value = var.environment == "prod" ? "20" : "8"
      }
      env {
        name  = "Logging__Console__FormatterOptions__SingleLine"
        value = "true"
      }
      env {
        name  = "ASPNETCORE_ENVIRONMENT"
        value = var.environment == "prod" ? "Production" : "Development"
      }
      env {
        name        = "ConnectionStrings__PostgreSql"
        secret_name = "postgresql"
      }
      env {
        name        = "ServiceAuthorization__Token"
        secret_name = "service-token"
      }
      env {
        name        = "IdentityProtection__MasterKeyBase64"
        secret_name = "identity-protection-master-key"
      }
      env {
        name  = "APPLICATIONINSIGHTS_CONNECTION_STRING"
        value = var.application_insights_connection_string
      }
      env {
        name  = "Diagnostics__IncludeExceptionDetails"
        value = var.environment == "prod" ? "false" : "true"
      }
      env {
        name  = "ErrorMonitor__WorkspaceId"
        value = var.log_analytics_workspace_guid
      }
      env {
        name  = "ErrorMonitor__Environment"
        value = var.environment
      }
      env {
        name  = "AZURE_CLIENT_ID"
        value = var.core_identity_client_id
      }
      env {
        name  = "Storage__BlobServiceEndpoint"
        value = var.storage_blob_endpoint
      }
      env {
        name  = "Storage__ManagedIdentityClientId"
        value = var.core_identity_client_id
      }
      env {
        name  = "Storage__PendingProfileImagesContainerName"
        value = "profile-images-pending"
      }
      env {
        name  = "Storage__ProfileImagesContainerName"
        value = "profile-images"
      }
      env {
        name  = "AzureAd__Instance"
        value = var.external_identity_authority
      }
      env {
        name  = "AzureAd__Authority"
        value = var.external_identity_authority
      }
      env {
        name  = "AzureAd__TenantId"
        value = var.external_identity_tenant_id
      }
      env {
        name  = "AzureAd__ClientId"
        value = var.external_identity_client_id
      }
      env {
        name  = "AzureAd__Audience"
        value = var.external_identity_audience
      }
      env {
        name  = "AzureAd__Issuer"
        value = var.external_identity_issuer
      }
      env {
        name  = "AzureAd__RequiredScope"
        value = var.external_identity_required_scope
      }
      env {
        name  = "AzureAd__RequiredRoles"
        value = join(",", var.external_identity_required_roles)
      }
      env {
        name  = "MemberSessions__LifetimeDays"
        value = "7"
      }
      dynamic "env" {
        for_each = var.app_review_member_id == "" ? [] : [var.app_review_member_id]
        content {
          name  = "AppReview__MemberId"
          value = env.value
        }
      }
      dynamic "env" {
        for_each = local.social_settings
        content {
          name  = env.key
          value = env.value
        }
      }
      env {
        name  = "MemberIdentity__MobileClientId"
        value = var.external_identity_mobile_client_id
      }
      env {
        name  = "MemberIdentity__RequireVerifiedEmail"
        value = tostring(var.require_verified_member_email)
      }
      env {
        name  = "AdminAuthentication__Issuer"
        value = var.admin_identity_issuer
      }
      env {
        name  = "AdminAuthentication__Audience"
        value = var.admin_identity_audience
      }
      env {
        name  = "AdminAuthentication__RequiredScope"
        value = var.admin_identity_required_scope
      }
      env {
        name  = "AdminAuthentication__AllowedRoles"
        value = join(",", var.admin_identity_allowed_roles)
      }
      env {
        name  = "Twilio__Enabled"
        value = tostring(var.twilio_verify.enabled)
      }
      env {
        name  = "Twilio__AccountSid"
        value = coalesce(var.twilio_verify.account_sid, "")
      }
      env {
        name  = "Twilio__ApiKeySid"
        value = coalesce(var.twilio_verify.api_key_sid, "")
      }
      env {
        name  = "Twilio__VerifyServiceSid"
        value = coalesce(var.twilio_verify.verify_service_sid, "")
      }
      env {
        name  = "Twilio__DefaultCountryCode"
        value = var.twilio_verify.default_country_code
      }
      env {
        name  = "Twilio__TokenTtlSeconds"
        value = tostring(var.twilio_verify.token_ttl_seconds)
      }
      env {
        name  = "PhoneAuthentication__Issuer"
        value = "olga-phone-auth-${var.environment}"
      }
      env {
        name  = "PhoneAuthentication__Audience"
        value = "olga-mobile-${var.environment}"
      }
      env {
        name  = "PhoneAuthentication__AccessTokenMinutes"
        value = "15"
      }
      env {
        name  = "PhoneAuthentication__RefreshTokenDays"
        value = "30"
      }
      dynamic "env" {
        for_each = local.auth_secrets
        content {
          name        = env.value.env_name
          secret_name = env.key
        }
      }
      env {
        name  = "Mvp__AllowInsecureMemberHeader"
        value = var.environment == "prod" ? "false" : "true"
      }
      env {
        name  = "Mvp__DefaultMemberId"
        value = var.environment == "prod" ? "" : "A123"
      }
      dynamic "env" {
        for_each = var.enable_signalr ? [1] : []
        content {
          name  = "SignalR__Required"
          value = "true"
        }
      }
      dynamic "env" {
        for_each = var.enable_signalr ? [1] : []
        content {
          name  = "SignalR__Endpoint"
          value = "https://${azurerm_signalr_service.this[0].hostname}"
        }
      }
      dynamic "env" {
        for_each = var.enable_signalr ? [1] : []
        content {
          name  = "SignalR__ManagedIdentityClientId"
          value = var.core_identity_client_id
        }
      }
      dynamic "env" {
        for_each = var.enable_admin_static_web_app ? [1] : []
        content {
          name  = "Cors__AdminOrigins__0"
          value = var.admin_portal_origin
        }
      }
      dynamic "env" {
        for_each = var.enable_admin_static_web_app && var.admin_portal_origin != "https://${azurerm_static_web_app.admin[0].default_host_name}" ? [1] : []
        content {
          name  = "Cors__AdminOrigins__1"
          value = "https://${azurerm_static_web_app.admin[0].default_host_name}"
        }
      }

      dynamic "liveness_probe" {
        for_each = var.core_health_probes_enabled ? [1] : []
        content {
          transport               = "HTTP"
          port                    = 8080
          path                    = "/health"
          initial_delay           = 10
          interval_seconds        = 30
          failure_count_threshold = 3
        }
      }

      dynamic "readiness_probe" {
        for_each = var.core_health_probes_enabled ? [1] : []
        content {
          transport               = "HTTP"
          port                    = 8080
          path                    = "/ready"
          initial_delay           = 10
          timeout                 = 5
          interval_seconds        = 10
          failure_count_threshold = 6
        }
      }
    }
  }

  ingress {
    external_enabled = true
    target_port      = var.core_application_delivery_enabled ? 8080 : 80
    transport        = "auto"

    traffic_weight {
      latest_revision = true
      percentage      = 100
    }
  }

  lifecycle {
    ignore_changes = [template[0].container[0].image]
  }

  depends_on = [
    azurerm_role_assignment.core_acr_pull,
    azurerm_role_assignment.core_signalr_app_server,
  ]
}

resource "azurerm_role_assignment" "core_deploy_container_app" {
  scope                            = azurerm_container_app.core_api.id
  role_definition_name             = "Container Apps Contributor"
  principal_id                     = var.core_deploy_identity_principal_id
  skip_service_principal_aad_check = true
}

resource "azurerm_container_app" "core_worker" {
  count = var.core_worker_enabled ? 1 : 0

  name                         = "ca-olga-core-worker-${var.environment}"
  container_app_environment_id = azurerm_container_app_environment.this.id
  resource_group_name          = var.resource_group_name
  workload_profile_name        = "Consumption"
  revision_mode                = "Single"
  tags                         = var.tags

  identity {
    type         = "UserAssigned"
    identity_ids = [var.core_worker_identity_id]
  }

  secret {
    name                = "postgresql"
    key_vault_secret_id = var.postgres_connection_secret_uri
    identity            = var.core_worker_identity_id
  }

  secret {
    name                = "identity-protection-master-key"
    key_vault_secret_id = var.identity_master_key_secret_uri
    identity            = var.core_worker_identity_id
  }

  dynamic "secret" {
    for_each = var.privacy_deletion_entra_secret_uri == null ? [] : [var.privacy_deletion_entra_secret_uri]
    content {
      name                = "privacy-deletion-entra"
      key_vault_secret_id = secret.value
      identity            = var.core_worker_identity_id
    }
  }

  dynamic "secret" {
    for_each = var.enable_notification_hubs ? [1] : []
    content {
      name                = "notification-hub-send"
      key_vault_secret_id = "${var.key_vault_uri}secrets/${azapi_resource.notification_hub_send_connection[0].name}"
      identity            = var.core_worker_identity_id
    }
  }

  registry {
    server   = var.acr_login_server
    identity = var.core_worker_identity_id
  }

  template {
    min_replicas                     = var.core_worker_min_replicas
    max_replicas                     = var.environment == "prod" ? 4 : 1
    termination_grace_period_seconds = 60

    dynamic "custom_scale_rule" {
      for_each = var.environment == "prod" && var.servicebus_fully_qualified_namespace != null ? toset(["content-scan", "core-nlp-completions"]) : toset([])
      content {
        name             = custom_scale_rule.value
        custom_rule_type = "azure-servicebus"
        identity_id      = var.core_worker_identity_id
        metadata = merge({
          namespace    = split(".", var.servicebus_fully_qualified_namespace)[0]
          messageCount = "20"
          }, custom_scale_rule.value == "content-scan" ? tomap({
            queueName = "content-scan"
            }) : tomap({
            topicName        = "integration-events"
            subscriptionName = "core-nlp-completions"
        }))
      }
    }

    container {
      name   = "core-worker"
      image  = var.core_worker_image
      cpu    = var.environment == "prod" ? 0.5 : 0.25
      memory = var.environment == "prod" ? "1Gi" : "0.5Gi"

      env {
        name  = "Database__MaxPoolSize"
        value = var.environment == "prod" ? "20" : "6"
      }
      env {
        name  = "Logging__Console__FormatterOptions__SingleLine"
        value = "true"
      }
      env {
        name  = "DOTNET_ENVIRONMENT"
        value = var.environment == "prod" ? "Production" : "Development"
      }
      env {
        name  = "PrivacyDeletion__Entra__TenantId"
        value = var.external_identity_tenant_id
      }
      dynamic "env" {
        for_each = var.privacy_deletion_entra_client_id == null ? [] : [var.privacy_deletion_entra_client_id]
        content {
          name  = "PrivacyDeletion__Entra__ClientId"
          value = env.value
        }
      }
      dynamic "env" {
        for_each = var.privacy_deletion_entra_secret_uri == null ? [] : [1]
        content {
          name        = "PrivacyDeletion__Entra__ClientSecret"
          secret_name = "privacy-deletion-entra"
        }
      }
      env {
        name  = "PrivacyDeletion__CleanupTargetMinutes"
        value = "5"
      }
      env {
        name  = "PrivacyDeletion__StuckAfterMinutes"
        value = "15"
      }
      env {
        name        = "ConnectionStrings__PostgreSql"
        secret_name = "postgresql"
      }
      env {
        name  = "AZURE_CLIENT_ID"
        value = var.core_worker_identity_client_id
      }
      env {
        name  = "ServiceBus__FullyQualifiedNamespace"
        value = var.servicebus_fully_qualified_namespace
      }
      env {
        name  = "ServiceBus__ManagedIdentityClientId"
        value = var.core_worker_identity_client_id
      }
      env {
        name  = "ServiceBus__IntegrationTopicName"
        value = "integration-events"
      }
      env {
        name  = "ServiceBus__NlpCompletionSubscriptionName"
        value = "core-nlp-completions"
      }
      env {
        name  = "ServiceBus__ContentScanQueueName"
        value = "content-scan"
      }
      env {
        name  = "Storage__BlobServiceEndpoint"
        value = var.storage_blob_endpoint
      }
      env {
        name  = "Storage__ManagedIdentityClientId"
        value = var.core_worker_identity_client_id
      }
      env {
        name  = "Storage__PendingProfileImagesContainerName"
        value = "profile-images-pending"
      }
      env {
        name  = "Storage__ProfileImagesContainerName"
        value = "profile-images"
      }
      env {
        name  = "Storage__ChatFilesContainerName"
        value = "chat-files"
      }
      env {
        name        = "IdentityProtection__MasterKeyBase64"
        secret_name = "identity-protection-master-key"
      }
      env {
        name  = "Outbox__Enabled"
        value = "true"
      }
      env {
        name  = "Outbox__MaxAttempts"
        value = "10"
      }
      dynamic "env" {
        for_each = var.enable_signalr ? [1] : []
        content {
          name  = "SignalR__Required"
          value = "true"
        }
      }
      dynamic "env" {
        for_each = var.enable_signalr ? [1] : []
        content {
          name  = "SignalR__Endpoint"
          value = "https://${azurerm_signalr_service.this[0].hostname}"
        }
      }
      dynamic "env" {
        for_each = var.enable_signalr ? [1] : []
        content {
          name  = "SignalR__ManagedIdentityClientId"
          value = var.core_worker_identity_client_id
        }
      }
      dynamic "env" {
        for_each = var.enable_notification_hubs ? [1] : []
        content {
          name        = "Push__NotificationHubConnectionString"
          secret_name = "notification-hub-send"
        }
      }
      dynamic "env" {
        for_each = var.enable_notification_hubs ? [1] : []
        content {
          name  = "Push__NotificationHubName"
          value = azurerm_notification_hub.this[0].name
        }
      }
      dynamic "env" {
        for_each = var.enable_content_safety ? [1] : []
        content {
          name  = "ContentSafety__Endpoint"
          value = azurerm_cognitive_account.content_safety[0].endpoint
        }
      }
      env {
        name  = "ContentSafety__Required"
        value = tostring(var.enable_content_safety)
      }
      env {
        name  = "MalwareScanning__Required"
        value = tostring(var.enable_malware_scanning)
      }
    }
  }

  lifecycle {
    ignore_changes = [template[0].container[0].image]

    precondition {
      condition     = var.privacy_deletion_entra_client_id != null && var.privacy_deletion_entra_secret_uri != null
      error_message = "Account deletion requires an Entra deletion application and its Key Vault secret URI in every environment."
    }

    precondition {
      condition     = try(startswith(var.privacy_deletion_entra_secret_uri, "${var.key_vault_uri}secrets/"), false)
      error_message = "The deletion credential must reference this environment's runtime Key Vault."
    }
  }

  depends_on = [
    azurerm_role_assignment.core_worker_acr_pull,
    azurerm_role_assignment.core_worker_signalr_rest_api_owner,
  ]
}

resource "azurerm_role_assignment" "core_deploy_worker_container_app" {
  count = var.core_worker_enabled ? 1 : 0

  scope                            = azurerm_container_app.core_worker[0].id
  role_definition_name             = "Container Apps Contributor"
  principal_id                     = var.core_deploy_identity_principal_id
  skip_service_principal_aad_check = true
}

resource "azurerm_container_app" "nlp_api" {
  name                         = "ca-olga-nlp-api-${var.environment}"
  container_app_environment_id = azurerm_container_app_environment.this.id
  resource_group_name          = var.resource_group_name
  workload_profile_name        = "Consumption"
  revision_mode                = "Single"
  tags                         = var.tags

  identity {
    type         = "UserAssigned"
    identity_ids = [var.nlp_identity_id]
  }

  secret {
    name                = "postgresql"
    key_vault_secret_id = var.postgres_connection_secret_uri
    identity            = var.nlp_identity_id
  }

  secret {
    name                = "service-token"
    key_vault_secret_id = var.service_token_secret_uri
    identity            = var.nlp_identity_id
  }

  dynamic "registry" {
    for_each = var.nlp_application_delivery_enabled ? [1] : []
    content {
      server   = var.acr_login_server
      identity = var.nlp_identity_id
    }
  }

  template {
    min_replicas = var.nlp_api_min_replicas
    max_replicas = var.environment == "prod" ? 5 : 1

    dynamic "http_scale_rule" {
      for_each = var.environment == "prod" ? [1] : []
      content {
        name                = "http-concurrency"
        concurrent_requests = "25"
      }
    }

    container {
      name   = "nlp-api"
      image  = var.nlp_api_image
      cpu    = var.environment == "prod" ? 1.0 : 0.25
      memory = var.environment == "prod" ? "2Gi" : "0.5Gi"

      env {
        name  = "Database__MaxPoolSize"
        value = var.environment == "prod" ? "20" : "7"
      }
      env {
        name  = "Logging__Console__FormatterOptions__SingleLine"
        value = "true"
      }
      env {
        name  = "ASPNETCORE_ENVIRONMENT"
        value = var.environment == "prod" ? "Production" : "Development"
      }
      env {
        name  = "Hosting__AzureContainerAppsIngress"
        value = "true"
      }
      env {
        name        = "ConnectionStrings__PostgreSql"
        secret_name = "postgresql"
      }
      env {
        name        = "ServiceAuthorization__Token"
        secret_name = "service-token"
      }
      env {
        name  = "EmbeddingProvider"
        value = "Azure"
      }
      # Separate workforce credentials protect internal NLP administration.
      env {
        name  = "AdminAuthentication__Issuer"
        value = var.admin_identity_issuer
      }
      env {
        name  = "AdminAuthentication__Audience"
        value = var.admin_identity_audience
      }
      env {
        name  = "AdminAuthentication__RequiredScope"
        value = var.admin_identity_required_scope
      }
      env {
        name  = "EmbeddingProcessing__Mode"
        value = "Queued"
      }
      env {
        name  = "AzureOpenAI__Endpoint"
        value = try(azurerm_cognitive_account.openai[0].endpoint, "")
      }
      env {
        name  = "AzureOpenAI__DeploymentName"
        value = var.azure_openai_embedding_deployment_name
      }
      env {
        name  = "AzureOpenAI__ModelVersion"
        value = var.nlp_model_version
      }
      env {
        name  = "AzureOpenAI__Dimensions"
        value = "1536"
      }
      env {
        name  = "AzureOpenAI__ManagedIdentityClientId"
        value = var.nlp_identity_client_id
      }
      env {
        name  = "APPLICATIONINSIGHTS_CONNECTION_STRING"
        value = var.application_insights_connection_string
      }
      env {
        name  = "Diagnostics__IncludeExceptionDetails"
        value = var.environment == "prod" ? "false" : "true"
      }

      dynamic "liveness_probe" {
        for_each = var.nlp_health_probes_enabled ? [1] : []
        content {
          transport               = "HTTP"
          port                    = 8080
          path                    = "/health"
          initial_delay           = 10
          interval_seconds        = 30
          failure_count_threshold = 3
        }
      }

      dynamic "readiness_probe" {
        for_each = var.nlp_health_probes_enabled ? [1] : []
        content {
          transport               = "HTTP"
          port                    = 8080
          path                    = "/ready"
          initial_delay           = 10
          interval_seconds        = 10
          failure_count_threshold = 6
        }
      }
    }
  }

  ingress {
    external_enabled = true
    target_port      = var.nlp_application_delivery_enabled ? 8080 : 80
    transport        = "auto"

    traffic_weight {
      latest_revision = true
      percentage      = 100
    }
  }

  lifecycle {
    ignore_changes = [template[0].container[0].image]
  }

  depends_on = [
    azurerm_role_assignment.nlp_acr_pull,
    azurerm_role_assignment.nlp_openai_user,
    azurerm_cognitive_deployment.embedding,
    azurerm_private_endpoint.openai,
  ]
}

resource "azurerm_role_assignment" "nlp_deploy_container_app" {
  scope                            = azurerm_container_app.nlp_api.id
  role_definition_name             = "Container Apps Contributor"
  principal_id                     = var.nlp_deploy_identity_principal_id
  skip_service_principal_aad_check = true
}

resource "azurerm_container_app" "nlp_worker" {
  name                         = "ca-olga-nlp-worker-${var.environment}"
  container_app_environment_id = azurerm_container_app_environment.this.id
  resource_group_name          = var.resource_group_name
  workload_profile_name        = "Consumption"
  revision_mode                = "Single"
  tags                         = var.tags

  identity {
    type         = "UserAssigned"
    identity_ids = [var.worker_identity_id]
  }

  secret {
    name                = "postgresql"
    key_vault_secret_id = var.postgres_connection_secret_uri
    identity            = var.worker_identity_id
  }

  dynamic "registry" {
    for_each = var.nlp_worker_application_delivery_enabled ? [1] : []
    content {
      server   = var.acr_login_server
      identity = var.worker_identity_id
    }
  }

  template {
    min_replicas = var.environment == "prod" ? 2 : 1
    max_replicas = var.environment == "prod" ? 2 : 1

    container {
      name   = "nlp-worker"
      image  = var.nlp_worker_image
      cpu    = var.environment == "prod" ? 1.0 : 0.25
      memory = var.environment == "prod" ? "2Gi" : "0.5Gi"

      env {
        name  = "Database__MaxPoolSize"
        value = var.environment == "prod" ? "15" : "4"
      }
      env {
        name  = "Logging__Console__FormatterOptions__SingleLine"
        value = "true"
      }
      env {
        name  = "DOTNET_ENVIRONMENT"
        value = var.environment == "prod" ? "Production" : "Development"
      }
      env {
        name        = "ConnectionStrings__PostgreSql"
        secret_name = "postgresql"
      }
      env {
        name  = "APPLICATIONINSIGHTS_CONNECTION_STRING"
        value = var.application_insights_connection_string
      }
      env {
        name  = "EmbeddingProvider"
        value = "Azure"
      }
      env {
        name  = "AzureOpenAI__Endpoint"
        value = try(azurerm_cognitive_account.openai[0].endpoint, "")
      }
      env {
        name  = "AzureOpenAI__DeploymentName"
        value = var.azure_openai_embedding_deployment_name
      }
      env {
        name  = "AzureOpenAI__ModelVersion"
        value = var.nlp_model_version
      }
      env {
        name  = "AzureOpenAI__Dimensions"
        value = "1536"
      }
      env {
        name  = "AZURE_CLIENT_ID"
        value = var.worker_identity_client_id
      }
    }
  }

  lifecycle {
    ignore_changes = [template[0].container[0].image]
  }

  depends_on = [
    azurerm_role_assignment.nlp_worker_acr_pull,
    azurerm_role_assignment.nlp_worker_openai_user,
    azurerm_cognitive_deployment.embedding,
    azurerm_private_endpoint.openai,
  ]
}

resource "azurerm_role_assignment" "nlp_deploy_worker_container_app" {
  scope                            = azurerm_container_app.nlp_worker.id
  role_definition_name             = "Container Apps Contributor"
  principal_id                     = var.nlp_deploy_identity_principal_id
  skip_service_principal_aad_check = true
}

resource "azurerm_signalr_service" "this" {
  count = var.enable_signalr ? 1 : 0

  name                          = "sigr-olga-${var.suffix}"
  location                      = var.location
  resource_group_name           = var.resource_group_name
  public_network_access_enabled = true
  local_auth_enabled            = false
  connectivity_logs_enabled     = true
  messaging_logs_enabled        = var.signalr_messaging_logs_enabled
  service_mode                  = "Default"
  tags                          = var.tags

  sku {
    name     = var.environment == "prod" ? "Standard_S1" : "Free_F1"
    capacity = 1
  }
}

resource "azurerm_role_assignment" "core_signalr_app_server" {
  count = var.enable_signalr ? 1 : 0

  scope                            = azurerm_signalr_service.this[0].id
  role_definition_name             = "SignalR App Server"
  principal_id                     = var.core_identity_principal_id
  skip_service_principal_aad_check = true
}

resource "azurerm_role_assignment" "core_worker_signalr_rest_api_owner" {
  count = var.enable_signalr && var.core_worker_enabled ? 1 : 0

  scope                            = azurerm_signalr_service.this[0].id
  role_definition_name             = "SignalR REST API Owner"
  principal_id                     = var.core_worker_identity_principal_id
  skip_service_principal_aad_check = true
}

resource "azurerm_monitor_diagnostic_setting" "signalr" {
  count = var.enable_signalr ? 1 : 0

  name                       = "diag-olga-signalr-${var.environment}"
  target_resource_id         = azurerm_signalr_service.this[0].id
  log_analytics_workspace_id = var.log_analytics_workspace_id

  enabled_log {
    category_group = "allLogs"
  }
}

resource "azurerm_notification_hub_namespace" "this" {
  count = var.enable_notification_hubs ? 1 : 0

  name                = "nhns-olga-${var.suffix}"
  resource_group_name = var.resource_group_name
  location            = local.chat_auxiliary_location
  namespace_type      = "NotificationHub"
  sku_name            = var.environment == "prod" ? "Basic" : "Free"
  tags                = var.tags
}

resource "azurerm_notification_hub" "this" {
  count = var.enable_notification_hubs ? 1 : 0

  name                = "nh-olga-${var.environment}"
  namespace_name      = azurerm_notification_hub_namespace.this[0].name
  resource_group_name = var.resource_group_name
  location            = local.chat_auxiliary_location
  tags                = var.tags

  # APNS/FCM credentials are configured and rotated outside Terraform.
  # AzureRM forces replacement when an existing credential block is removed.
  lifecycle {
    prevent_destroy = true
    ignore_changes  = [apns_credential, gcm_credential]
  }
}

resource "azurerm_notification_hub_authorization_rule" "core_worker_send" {
  count = var.enable_notification_hubs ? 1 : 0

  name                  = "core-worker-send"
  notification_hub_name = azurerm_notification_hub.this[0].name
  namespace_name        = azurerm_notification_hub_namespace.this[0].name
  resource_group_name   = var.resource_group_name
  manage                = false
  listen                = false
  send                  = true
}

# Notification Hubs supports SAS rather than managed-identity data-plane access.
# Store the least-privilege send connection in the existing private Key Vault;
# the later Core integration can resolve it through its managed identity.
resource "azapi_resource" "notification_hub_send_connection" {
  count = var.enable_notification_hubs ? 1 : 0

  type      = "Microsoft.KeyVault/vaults/secrets@2023-07-01"
  parent_id = var.key_vault_id
  name      = "notification-hubs-core-worker-send"
  body = {
    properties = {
      value = azurerm_notification_hub_authorization_rule.core_worker_send[0].primary_connection_string
    }
  }
}

resource "azurerm_cognitive_account" "content_safety" {
  count = var.enable_content_safety ? 1 : 0

  name                          = "cs-olga-${var.suffix}"
  location                      = local.chat_auxiliary_location
  resource_group_name           = var.resource_group_name
  kind                          = "ContentSafety"
  sku_name                      = var.environment == "prod" ? "S0" : "F0"
  custom_subdomain_name         = "cs-olga-${var.suffix}"
  local_auth_enabled            = false
  public_network_access_enabled = true
  tags                          = var.tags
}

resource "azurerm_role_assignment" "core_worker_content_safety_user" {
  count = var.enable_content_safety ? 1 : 0

  scope                            = azurerm_cognitive_account.content_safety[0].id
  role_definition_name             = "Cognitive Services User"
  principal_id                     = var.core_worker_identity_principal_id
  skip_service_principal_aad_check = true
}

resource "azurerm_cognitive_account" "openai" {
  count = var.enable_azure_openai ? 1 : 0

  name                          = "aoai-olga-${var.suffix}"
  location                      = var.azure_openai_location
  resource_group_name           = var.resource_group_name
  kind                          = "OpenAI"
  sku_name                      = "S0"
  custom_subdomain_name         = "aoai-olga-${var.suffix}"
  local_auth_enabled            = false
  public_network_access_enabled = false
  tags                          = var.tags
}

resource "azurerm_cognitive_deployment" "embedding" {
  count = var.enable_azure_openai ? 1 : 0

  name                 = var.azure_openai_embedding_deployment_name
  cognitive_account_id = azurerm_cognitive_account.openai[0].id

  model {
    format  = "OpenAI"
    name    = "text-embedding-3-small"
    version = var.azure_openai_model_version
  }

  sku {
    name     = "Standard"
    capacity = var.azure_openai_embedding_capacity
  }
}

resource "azurerm_private_dns_zone" "openai" {
  count = var.enable_azure_openai ? 1 : 0

  name                = "privatelink.openai.azure.com"
  resource_group_name = var.resource_group_name
  tags                = var.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "openai" {
  count = var.enable_azure_openai ? 1 : 0

  name                  = "link-openai-${var.environment}"
  resource_group_name   = var.resource_group_name
  private_dns_zone_name = azurerm_private_dns_zone.openai[0].name
  virtual_network_id    = var.virtual_network_id
  tags                  = var.tags
}

resource "azurerm_private_endpoint" "openai" {
  count = var.enable_azure_openai ? 1 : 0

  name                = "pe-aoai-${var.environment}"
  location            = var.location
  resource_group_name = var.resource_group_name
  subnet_id           = var.private_endpoint_subnet_id
  tags                = var.tags

  private_service_connection {
    name                           = "psc-aoai"
    private_connection_resource_id = azurerm_cognitive_account.openai[0].id
    subresource_names              = ["account"]
    is_manual_connection           = false
  }

  private_dns_zone_group {
    name                 = "openai"
    private_dns_zone_ids = [azurerm_private_dns_zone.openai[0].id]
  }

  # Cognitive account creation can return while Azure still reports the
  # provisioning state as Accepted. The successful model deployment proves
  # the account data plane is ready; the DNS link also completes before the
  # endpoint is attached, avoiding the initial control-plane race.
  depends_on = [
    azurerm_cognitive_deployment.embedding,
    azurerm_private_dns_zone_virtual_network_link.openai,
  ]
}

resource "azurerm_role_assignment" "nlp_openai_user" {
  count = var.enable_azure_openai ? 1 : 0

  scope                = azurerm_cognitive_account.openai[0].id
  role_definition_name = "Cognitive Services OpenAI User"
  principal_id         = var.nlp_identity_principal_id
}

resource "azurerm_role_assignment" "nlp_worker_openai_user" {
  count = var.enable_azure_openai ? 1 : 0

  scope                = azurerm_cognitive_account.openai[0].id
  role_definition_name = "Cognitive Services OpenAI User"
  principal_id         = var.worker_identity_principal_id
}

resource "azurerm_api_management" "this" {
  count = var.enable_api_management ? 1 : 0

  name                = "apim-olga-${var.suffix}"
  location            = var.location
  resource_group_name = var.resource_group_name
  publisher_name      = var.apim_publisher_name
  publisher_email     = var.apim_publisher_email
  sku_name            = "Consumption_0"
  tags                = var.tags
}

resource "azurerm_static_web_app" "admin" {
  count = var.enable_admin_static_web_app ? 1 : 0

  name                = "stapp-olga-admin-${var.suffix}"
  resource_group_name = var.resource_group_name
  location            = var.admin_static_web_app_location
  sku_tier            = var.admin_static_web_app_sku_tier
  sku_size            = var.admin_static_web_app_sku_tier
  tags                = var.tags
}
