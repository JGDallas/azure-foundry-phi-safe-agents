resource "azurerm_api_management" "this" {
  name                = "${var.prefix}-apim"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  publisher_name      = var.apim_publisher.name
  publisher_email     = var.apim_publisher.email
  sku_name            = var.apim_sku

  identity {
    type = "SystemAssigned"
  }
}

# ---------- Azure AI Language: PHI detection used by the gateway ----------

resource "azurerm_cognitive_account" "language" {
  name                  = "${var.prefix}-language"
  location              = azurerm_resource_group.this.location
  resource_group_name   = azurerm_resource_group.this.name
  kind                  = "TextAnalytics"
  sku_name              = "S"
  custom_subdomain_name = "${var.prefix}-language"
  local_auth_enabled    = false
  # TODO: private endpoint + public_network_access_enabled = false
}

resource "azurerm_role_assignment" "apim_language" {
  scope                = azurerm_cognitive_account.language.id
  role_definition_name = "Cognitive Services User"
  principal_id         = azurerm_api_management.this.identity[0].principal_id
}

resource "azurerm_api_management_named_value" "language_endpoint" {
  name                = "language-endpoint"
  display_name        = "language-endpoint"
  resource_group_name = azurerm_resource_group.this.name
  api_management_name = azurerm_api_management.this.name
  value               = azurerm_cognitive_account.language.endpoint
}

# ---------- Backing REST API: purpose-specific, minimum-necessary ----------
# Expose narrow operations, never a generic "get patient record".

resource "azurerm_api_management_api" "clinical" {
  name                  = "clinical-api"
  resource_group_name   = azurerm_resource_group.this.name
  api_management_name   = azurerm_api_management.this.name
  revision              = "1"
  display_name          = "Clinical API"
  path                  = "clinical"
  protocols             = ["https"]
  service_url           = var.clinical_backend_url
  subscription_required = false
}

resource "azurerm_api_management_api_operation" "appointment_summary" {
  operation_id        = "get-appointment-summary"
  api_name            = azurerm_api_management_api.clinical.name
  api_management_name = azurerm_api_management.this.name
  resource_group_name = azurerm_resource_group.this.name
  display_name        = "Get appointment summary"
  description         = "Returns upcoming appointment times and departments for a patient token. No identifiers or clinical notes."
  method              = "GET"
  url_template        = "/patients/{patientToken}/appointments/summary"

  template_parameter {
    name     = "patientToken"
    type     = "string"
    required = true
  }
}

# Masking lives on the REST API, not on the MCP server: reading the response
# body in an MCP-server-scope policy forces buffering and breaks streaming.
resource "azapi_resource" "clinical_policy" {
  type      = "Microsoft.ApiManagement/service/apis/policies@2025-09-01-preview"
  name      = "policy"
  parent_id = azurerm_api_management_api.clinical.id

  body = {
    properties = {
      format = "rawxml"
      value  = file("${path.module}/policy-phi-mask.xml")
    }
  }

  depends_on = [
    azurerm_api_management_named_value.language_endpoint,
    azurerm_role_assignment.apim_language,
  ]
}

# ---------- MCP server: the only tool surface the PHI agents get ----------

resource "azapi_resource" "mcp_server" {
  type                      = "Microsoft.ApiManagement/service/apis@2025-09-01-preview"
  name                      = "phi-clinical-mcp"
  parent_id                 = azurerm_api_management.this.id
  schema_validation_enabled = false

  body = {
    properties = {
      type                 = "mcp"
      displayName          = "PHI Clinical MCP"
      description          = "Allowlisted clinical tools for PHI-zone agents"
      path                 = "phi-clinical-mcp"
      protocols            = ["https"]
      subscriptionRequired = false
    }
  }
}

# One tool per allowlisted operation. Anything not listed here is unreachable.
resource "azapi_resource" "mcp_tool_appointment_summary" {
  type                      = "Microsoft.ApiManagement/service/apis/tools@2025-09-01-preview"
  name                      = "getAppointmentSummary"
  parent_id                 = azapi_resource.mcp_server.id
  schema_validation_enabled = false

  body = {
    properties = {
      displayName = "getAppointmentSummary"
      description = "Get upcoming appointment times for a patient token"
      operationId = azurerm_api_management_api_operation.appointment_summary.id
    }
  }
}

resource "azapi_resource" "mcp_policy" {
  type      = "Microsoft.ApiManagement/service/apis/policies@2025-09-01-preview"
  name      = "policy"
  parent_id = azapi_resource.mcp_server.id

  body = {
    properties = {
      format = "rawxml"
      value = templatefile("${path.module}/policy-mcp-server.xml.tftpl", {
        tenant_id  = data.azurerm_client_config.current.tenant_id
        client_ids = var.phi_agent_client_ids
        audience   = var.mcp_audience
      })
    }
  }

  depends_on = [azapi_resource.mcp_tool_appointment_summary]
}

# TODO: diagnostic settings -> Log Analytics. Log metadata only for this API;
# do not enable request/response body logging on a PHI path.

output "mcp_server_url" {
  value = "${azurerm_api_management.this.gateway_url}/phi-clinical-mcp/mcp"
}
