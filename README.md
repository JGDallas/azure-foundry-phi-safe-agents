# PHI-safe agent skeleton (Foundry + API Management)

Starter Terraform for agents that must not let PHI flow out. It is a skeleton:
`terraform validate` passes, but it has not been applied to a subscription.

## What it builds

| File | Contents |
|---|---|
| `network.tf` | VNet, delegated agent subnet, private endpoint subnet, Foundry private DNS zones and private endpoint |
| `foundry.tf` | Foundry account (Entra-only auth, public access off, agents injected into the VNet), one regional model deployment, two projects: `phi` and `general` |
| `apim.tf` | API Management, Azure AI Language, a narrow clinical REST API, an MCP server exposing only allowlisted operations |
| `policy-mcp-server.xml.tftpl` | MCP server policy: only named agent identities may call, plus rate limit |
| `policy-phi-mask.xml` | REST API policy: strip fields, then redact remaining PHI, fail closed |

## How the design prevents PHI flow

1. **Minimize at the tool.** The MCP server exposes one purpose-built operation per
   tool. Anything not declared as a tool is unreachable.
2. **Mask at the gateway.** Named fields are removed deterministically; Azure AI
   Language (`domain = phi`) redacts what is left. If masking fails, the call fails.
3. **Zone by project.** Agents in a project share an identity, so PHI agents and
   external-facing agents live in separate projects. Only PHI-zone agent
   identities pass the MCP server's token check.
4. **Closed network.** Foundry has no public access and agents run in your subnet.

## Before you apply

- **Verify `networkInjections`** in `foundry.tf` against the foundry-samples
  `15a-private-network-standard-agent-setup` Terraform. That block was written
  from memory, not from the docs.
- **Add the Standard Setup dependencies** (Cosmos DB, Storage, AI Search,
  connections, capability settings). See the TODO in `foundry.tf`.
- **Test that MCP tool calls run the backing API's policy.** The masking policy is
  on the REST API on purpose (MCP-scope policies must not read the response
  body). Confirm with a test call that a tool response comes back redacted.
- **Set `phi_agent_client_ids`** after the first agent exists in the PHI project.
- **APIM networking** is not locked down yet (TODO in `network.tf`).
- **Sign a BAA / confirm HIPAA scope** for every service in the path.

## Known limits of the masking policy

- Field stripping handles top-level JSON properties only.
- Redacted output is returned as `text/plain`, because redaction can break JSON.
- The Language synchronous API has a per-document size limit; large responses
  need chunking or an operation that returns less.
- Detection is probabilistic. Layers 1, 3 and 4 are the controls; redaction is
  the backstop.

## Portal steps Terraform does not cover

- Create the MCP tool in the PHI project (gateway routing applies only to new
  MCP tools created in the Foundry portal).
- Configure agent guardrails with PII detection on tool calls and tool responses.
- Turn on the Purview integration for audit and prompt-level DLP.

## Run

```
terraform init
terraform plan -var subscription_id=<id>
```
