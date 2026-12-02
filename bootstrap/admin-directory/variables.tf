variable "environment" {
  description = "Admin application environment, dev or prd."
  type        = string

  validation {
    condition     = contains(["dev", "prd"], var.environment)
    error_message = "environment must be dev or prd."
  }
}

variable "workforce_tenant_id" {
  description = "Directory ID of the Microsoft Entra workforce tenant that hosts the administrator accounts."
  type        = string

  validation {
    condition     = can(regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$", var.workforce_tenant_id))
    error_message = "workforce_tenant_id must be a Microsoft Entra directory GUID."
  }
}

variable "admin_portal_origin" {
  description = "Exact HTTPS origin of the Admin Portal for this environment."
  type        = string

  validation {
    condition     = can(regex("^https://[^/?#[:space:]]+/?$", var.admin_portal_origin))
    error_message = "admin_portal_origin must be an HTTPS origin without a path, query, or fragment."
  }
}

variable "application_owner_object_id" {
  description = "Object ID of the principal that owns the admin applications. Defaults to the authenticated principal for local runs."
  type        = string
  default     = null
}
