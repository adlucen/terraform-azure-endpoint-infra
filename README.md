# Terraform — Azure Endpoint Infrastructure

A single Terraform configuration that provisions the same infrastructure as the companion Bicep modules, demonstrating multi-tool IaC versatility.

## What it provisions
- Resource Group
- Log Analytics Workspace (PerGB2018, configurable retention, 1 GB/day cost guardrail)
- Data Collection Rule with AVD-specific performance counters and FSLogix/TerminalServices event log queries
- App Service Plan + Windows Web App (.NET 8, system-assigned managed identity, AAD auth app settings)
- Azure Automation Account (system-assigned identity)

## What it shows
- `variable {}` blocks for all configurable values — no hardcoded IDs
- `locals {}` for consistent naming prefix and tags
- `azurerm_monitor_data_collection_rule` with `performance_counter` and `windows_event_log` data sources
- System-assigned managed identity on both the web app and Automation Account
- `output {}` blocks for downstream use (pipeline, RBAC scripts)

## Deploy
```bash
terraform init
terraform plan -var="environment_name=dev" -var="aad_client_id=<id>" -var="aad_tenant_id=<id>"
terraform apply
```

## Part of a larger solution
Production configuration adds a remote state backend (Azure Storage), Key Vault data source for secrets, RBAC role assignment resources for managed identities, and separate modules per service with input validation.

## Stack
`Terraform` · `azurerm provider` · `Azure Resource Manager` · `Log Analytics` · `Data Collection Rules` · `App Service` · `Azure Automation` · `Managed Identity`
