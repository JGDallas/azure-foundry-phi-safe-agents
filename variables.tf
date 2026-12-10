variable "subscription_id" {
  type = string
}

variable "location" {
  type        = string
  description = "Must be a region that supports Foundry Agent Service private networking. Foundry and the VNet must share it."
  default     = "eastus2"
}

variable "prefix" {
  type        = string
  description = "Short lowercase prefix for resource names."
  default     = "phiagents"
}

variable "model" {
  description = "Model deployment. Regional (Standard) SKU keeps processing in-region, which is usually what a PHI workload needs. Confirm current model names/versions."
  type = object({
    name     = string
    version  = string
    sku      = string
    capacity = number
  })
  default = {
    name     = "gpt-4o"
    version  = "2024-11-20"
    sku      = "Standard"
    capacity = 10
  }
}

variable "apim_sku" {
  type        = string
  description = "MCP server support depends on tier. Check the tier list in the APIM MCP docs."
  default     = "StandardV2_1"
}

variable "apim_publisher" {
  type = object({
    name  = string
    email = string
  })
  default = {
    name  = "Platform Team"
    email = "platform@example.com"
  }
}

variable "clinical_backend_url" {
  type        = string
  description = "Base URL of the internal REST API that returns clinical data."
  default     = "https://clinical-api.internal.example.com"
}

variable "phi_agent_client_ids" {
  type        = list(string)
  description = "Entra client IDs of the agent identities allowed to call the PHI MCP server. Available after the first agent is created in the PHI project."
  default     = ["00000000-0000-0000-0000-000000000000"]

  validation {
    condition     = length(var.phi_agent_client_ids) > 0
    error_message = "At least one agent client ID is required, or the MCP server would accept no callers."
  }
}

variable "mcp_audience" {
  type        = string
  description = "Audience (app ID URI) the agent requests a token for when calling the MCP server."
  default     = "api://phi-clinical-mcp"
}
