resource "azurerm_monitor_scheduled_query_rules_alert_v2" "sci_publication" {
  count = var.environment == "prod" && var.enable_service_bus ? 1 : 0

  name                 = "alert-olga-prod-sci-publication"
  resource_group_name  = module.foundation.resource_group_name
  location             = var.location
  scopes               = [module.foundation.log_analytics_workspace_id]
  description          = "SCI publication failed, scoring exhausted retries, a projection is overdue, or membership is inconsistent."
  severity             = 1
  evaluation_frequency = "PT5M"
  window_duration      = "PT10M"
  tags                 = local.tags

  criteria {
    query                   = <<-KQL
      ContainerAppConsoleLogs_CL
      | where ContainerAppName_s in ("ca-olga-core-worker-prod", "ca-olga-nlp-worker-prod")
      | where Log_s contains "SCI_PUBLICATION_" or Log_s contains "SCI scoring queue is blocked"
          or Log_s contains "SCI relationship maintenance failed" or Log_s contains "SCI snapshot failed"
          or Log_s contains "SCI estimated membership mismatch" or Log_s contains "SCI membership mismatch"
          or Log_s contains "SCI scoring retries exhausted" or Log_s contains "SCI publication overdue"
          or Log_s contains "SCI v2 scoring cycle failed" or Log_s contains "SCI member general-profile embedding cycle failed"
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
