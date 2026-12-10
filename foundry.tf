# One Foundry account, two projects. Agents in a project share that project's
# default agent identity, so the PHI boundary is drawn at the project level.
locals {
  projects = {
    phi = {
      display_name = "PHI zone"
      description  = "Agents that may read PHI. Closed tool allowlist, no external egress tools."
    }
    general = {
      display_name = "General zone"
      description  = "Agents that never receive PHI. External-facing tools live here."
    }
  }
}

resource "azapi_resource" "foundry" {
  type                      = "Microsoft.CognitiveServices/accounts@2025-06-01"
  name                      = "${var.prefix}-foundry"
  parent_id                 = azurerm_resource_group.this.id
  location                  = var.location
  schema_validation_enabled = false

  identity {
    type = "SystemAssigned"
  }

  body = {
    kind = "AIServices"
    sku = {
      name = "S0"
    }
    properties = {
      allowProjectManagement = true
      customSubDomainName    = "${var.prefix}-foundry"

      # Entra ID only: no API keys to leak.
      disableLocalAuth = true

      # Inbound: private endpoint only.
      publicNetworkAccess = "Disabled"
      networkAcls = {
        defaultAction = "Deny"
      }

      # Outbound: run agents inside the delegated subnet.
      # UNVERIFIED SHAPE: written from memory of the foundry-samples
      # "15a-private-network-standard-agent-setup" template. Diff against
      # that sample before applying.
      networkInjections = [
        {
          scenario                   = "agent"
          subnetArmId                = azurerm_subnet.agents.id
          useMicrosoftManagedNetwork = false
        }
      ]
    }
  }
}

resource "azapi_resource" "model" {
  type      = "Microsoft.CognitiveServices/accounts/deployments@2023-05-01"
  name      = var.model.name
  parent_id = azapi_resource.foundry.id

  body = {
    sku = {
      name     = var.model.sku
      capacity = var.model.capacity
    }
    properties = {
      model = {
        format  = "OpenAI"
        name    = var.model.name
        version = var.model.version
      }
    }
  }
}

resource "azapi_resource" "project" {
  for_each                  = local.projects
  type                      = "Microsoft.CognitiveServices/accounts/projects@2025-06-01"
  name                      = "${var.prefix}-${each.key}"
  parent_id                 = azapi_resource.foundry.id
  location                  = var.location
  schema_validation_enabled = false

  identity {
    type = "SystemAssigned"
  }

  body = {
    properties = {
      displayName = each.value.display_name
      description = each.value.description
    }
  }
}

# TODO (required for Standard Setup with private networking), per project:
#   - BYO Cosmos DB (threads), Storage (files), AI Search (vector store),
#     each with a private endpoint and its privatelink DNS zone
#   - project connections to those three resources
#   - capability settings with threadStorageConnections, storageConnections,
#     vectorStoreConnections (cannot be updated later; recreate the project)
#   - data-plane roles for each project identity on those resources
# Copy these from the 15a Terraform sample rather than hand-writing them.
#
# TODO (portal, not Terraform): create the MCP tool in the PHI project so it
# routes through the AI gateway. Gateway routing is only applied to new MCP
# tools created in the Foundry portal. Do not add the tool to the general
# project. Then configure guardrails with PII detection on the PHI agents.

output "project_principal_ids" {
  description = "Managed identity principal IDs per project, for RBAC."
  value       = { for k, p in azapi_resource.project : k => p.identity[0].principal_id }
}
