variable "privacy_deletion_entra_client_id" {
  description = "Dedicated deletion application's client ID in the External ID tenant."
  type        = string
  default     = null

  validation {
    condition     = var.privacy_deletion_entra_client_id == null || can(regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$", var.privacy_deletion_entra_client_id))
    error_message = "The Entra deletion client ID must be a UUID."
  }
}

variable "privacy_deletion_entra_secret_uri" {
  description = "Key Vault URI of that application's client secret; never pass the secret itself to Terraform."
  type        = string
  default     = null

  validation {
    condition     = var.privacy_deletion_entra_secret_uri == null || can(regex("^https://[^/]+\\.vault\\.azure\\.net/secrets/[^/]+(/[^/]+)?$", var.privacy_deletion_entra_secret_uri))
    error_message = "Provide a Key Vault secret URI, not a client secret value."
  }
}

resource "azurerm_monitor_scheduled_query_rules_alert_v2" "privacy_deletion" {
  count = var.environment == "prod" && var.enable_service_bus ? 1 : 0

  name                 = "alert-olga-prod-privacy-deletion"
  resource_group_name  = module.foundation.resource_group_name
  location             = var.location
  scopes               = [module.foundation.log_analytics_workspace_id]
  description          = "Privacy deletion needs attention, or no successful worker poll was logged for 15 minutes."
  severity             = 1
  evaluation_frequency = "PT5M"
  window_duration      = "PT30M"
  tags                 = local.tags

  criteria {
    query                   = <<-KQL
      let logs = ContainerAppConsoleLogs_CL
        | where ContainerAppName_s == "ca-olga-core-worker-prod";
      let attention = logs
        | where TimeGenerated > ago(10m)
        | where Log_s contains "Privacy deletion" and
            (Log_s contains "requires attention" or Log_s contains "Could not poll")
        | summarize incidents = count();
      let heartbeat = logs
        | where Log_s contains "Privacy deletion poll completed."
        | summarize last_seen = max(TimeGenerated);
      attention | extend join_key = 1
        | join kind=inner (heartbeat | extend join_key = 1) on join_key
        | where incidents > 0 or isnull(last_seen) or last_seen < ago(15m)
        | project incidents
    KQL
    time_aggregation_method = "Count"
    operator                = "GreaterThan"
    threshold               = 0

    failing_periods {
      minimum_failing_periods_to_trigger_alert = 1
      number_of_evaluation_periods             = 1
    }
  }

  action {
    action_groups = [azurerm_monitor_action_group.production[0].id]
  }
}
