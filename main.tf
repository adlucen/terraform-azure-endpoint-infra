# ============================================================
# main.tf — Azure Endpoint Management Infrastructure (Terraform)
# Equivalent of the Bicep modules, demonstrating multi-tool IaC
#
# Provisions:
#   - Resource Group
#   - Log Analytics Workspace
#   - Data Collection Rule (AVD perf counters + event logs)
#   - App Service Plan + Web App (Blazor Server, .NET 8)
#   - Azure Automation Account (system-assigned identity)
#
# Deploy with:
#   terraform init
#   terraform plan -var="environment_name=dev" -var="location=westeurope"
#   terraform apply
#
# NOTE: Illustrative sample. Production configuration includes:
#       - Remote state in Azure Storage backend
#       - Key Vault data source for AAD client secret
#       - RBAC role assignments for managed identity
#       - Separate modules per service with variable validation
# ============================================================

terraform {
  required_version = ">= 1.6"
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 3.90"
    }
  }
}

provider "azurerm" {
  features {}
}

# ── Variables ─────────────────────────────────────────────────────────────────
variable "environment_name" {
  type        = string
  description = "Environment name used in resource naming (e.g. dev, prod)"
}

variable "location" {
  type        = string
  description = "Azure region for all resources"
  default     = "westeurope"
}

variable "aad_client_id" {
  type        = string
  description = "Azure AD application (client) ID for web app authentication"
  sensitive   = true
}

variable "aad_tenant_id" {
  type        = string
  description = "Azure AD tenant ID"
  sensitive   = true
}

variable "retention_days" {
  type        = number
  description = "Log Analytics data retention in days"
  default     = 30
}

# ── Locals ────────────────────────────────────────────────────────────────────
locals {
  prefix = "${var.environment_name}-endpoint"
  tags = {
    environment = var.environment_name
    managed_by  = "terraform"
  }
}

# ── Resource Group ────────────────────────────────────────────────────────────
resource "azurerm_resource_group" "main" {
  name     = "rg-${local.prefix}"
  location = var.location
  tags     = local.tags
}

# ── Log Analytics Workspace ───────────────────────────────────────────────────
resource "azurerm_log_analytics_workspace" "main" {
  name                = "law-${local.prefix}"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  sku                 = "PerGB2018"
  retention_in_days   = var.retention_days
  daily_quota_gb      = 1  # Cost guardrail
  tags                = local.tags
}

# ── Data Collection Rule — AVD Session Host Telemetry ─────────────────────────
resource "azurerm_monitor_data_collection_rule" "avd" {
  name                = "dcr-avd-session-hosts"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  tags                = local.tags

  destinations {
    log_analytics {
      workspace_resource_id = azurerm_log_analytics_workspace.main.id
      name                  = "la-destination"
    }
  }

  data_flow {
    streams      = ["Microsoft-Perf", "Microsoft-Event"]
    destinations = ["la-destination"]
  }

  data_sources {
    performance_counter {
      name                          = "perfCounters-AVD"
      streams                       = ["Microsoft-Perf"]
      sampling_frequency_in_seconds = 60
      counter_specifiers = [
        "\\Processor Information(_Total)\\% Processor Time",
        "\\Memory\\% Committed Bytes In Use",
        "\\Memory\\Available Bytes",
        "\\LogicalDisk(C:)\\% Free Space",
        "\\Network Interface(*)\\Bytes Total/sec",
        "\\Terminal Services\\Active Sessions",
        "\\Terminal Services\\Inactive Sessions",
        "\\Terminal Services\\Total Sessions",
        "\\User Input Delay per Process(*)\\Max Input Delay",
        "\\User Input Delay per Session(*)\\Max Input Delay",
      ]
    }

    windows_event_log {
      name    = "eventLogs-AVD"
      streams = ["Microsoft-Event"]
      x_path_queries = [
        "Application!*[System[(Level=1 or Level=2 or Level=3)]]",
        "System!*[System[(Level=1 or Level=2 or Level=3)]]",
        "Microsoft-Windows-TerminalServices-LocalSessionManager/Operational!*[System[(Level=1 or Level=2 or Level=3 or Level=4)]]",
        "Microsoft-FSLogix-Apps/Operational!*[System[(Level=1 or Level=2 or Level=3)]]",
      ]
    }
  }
}

# ── App Service Plan ──────────────────────────────────────────────────────────
resource "azurerm_service_plan" "main" {
  name                = "asp-${local.prefix}"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  os_type             = "Windows"
  sku_name            = "B1"
  tags                = local.tags
}

# ── Web App (Blazor Server, .NET 8) ──────────────────────────────────────────
resource "azurerm_windows_web_app" "main" {
  name                = "app-${local.prefix}"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  service_plan_id     = azurerm_service_plan.main.id
  tags                = local.tags

  identity {
    type = "SystemAssigned"
  }

  site_config {
    application_stack {
      current_stack  = "dotnet"
      dotnet_version = "v8.0"
    }
  }

  app_settings = {
    "AzureAd__ClientId"           = var.aad_client_id
    "AzureAd__TenantId"           = var.aad_tenant_id
    "AzureAd__Instance"           = "https://login.microsoftonline.com/"
    "AzureAd__CallbackPath"       = "/signin-oidc"
    "ASPNETCORE_ENVIRONMENT"      = "Production"
    "LogAnalytics__WorkspaceId"   = azurerm_log_analytics_workspace.main.workspace_id
    "DataCollectionRuleId"        = azurerm_monitor_data_collection_rule.avd.id
  }
}

# ── Automation Account ────────────────────────────────────────────────────────
resource "azurerm_automation_account" "main" {
  name                = "aa-${local.prefix}"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  sku_name            = "Basic"
  tags                = local.tags

  identity {
    type = "SystemAssigned"
  }
}

# ── Outputs ───────────────────────────────────────────────────────────────────
output "webapp_name" {
  value = azurerm_windows_web_app.main.name
}

output "webapp_url" {
  value = "https://${azurerm_windows_web_app.main.default_hostname}"
}

output "log_analytics_workspace_id" {
  value = azurerm_log_analytics_workspace.main.workspace_id
}

output "automation_account_principal_id" {
  value     = azurerm_automation_account.main.identity[0].principal_id
  sensitive = false
}
