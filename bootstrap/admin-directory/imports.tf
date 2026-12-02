# Adopt the owner assignments already present after the partial dev bootstrap.
locals {
  import_dev_application_owners = (
    var.environment == "dev" &&
    lower(var.workforce_tenant_id) == "9972baa6-9591-43d7-8b13-59da8e6f1a72" &&
    try(lower(var.application_owner_object_id), "") == "4b968947-c17d-4e5d-a2cc-ceaf5049f80f"
  )
}

import {
  for_each = local.import_dev_application_owners ? toset(["f0c3bbb4-b889-41b3-b87f-ba658121c3ea"]) : toset([])
  to       = azuread_application_owner.api
  id       = "/applications/${each.value}/owners/${var.application_owner_object_id}"
}

import {
  for_each = local.import_dev_application_owners ? toset(["4d7e1789-4de1-4fd0-b231-c09e8502736e"]) : toset([])
  to       = azuread_application_owner.portal
  id       = "/applications/${each.value}/owners/${var.application_owner_object_id}"
}
