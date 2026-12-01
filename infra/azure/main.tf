# LeGrandHotel en Azure. Diseño simple para una demo de pocos días (ver infra/azure/README.md).
# NO se ha aplicado: antes de `terraform apply` revisa el costo y el crédito de Azure for Students.
# Validación sin cuenta: `terraform init -backend=false && terraform validate`.
terraform {
  required_version = ">= 1.7"
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
  # Recomendado: estado remoto en un Storage Account (descomentar tras crearlo a mano).
  # backend "azurerm" {
  #   resource_group_name  = "legrandhotel-tfstate"
  #   storage_account_name = "lghtfstate<sufijo>"
  #   container_name       = "tfstate"
  #   key                  = "prod.terraform.tfstate"
  # }
}

provider "azurerm" {
  features {}
  # subscription_id es obligatorio para `plan`/`apply` en azurerm 4.x. Para `validate` no hace falta.
  # Déjalo en la variable o expórtalo con ARM_SUBSCRIPTION_ID.
  subscription_id = var.subscription_id != "" ? var.subscription_id : null
}

resource "azurerm_resource_group" "main" {
  name     = "${local.name}-rg"
  location = var.location
  tags     = local.tags
}

locals {
  name = "legrandhotel-${var.environment}"
  tags = {
    Project     = "LeGrandHotel"
    Environment = var.environment
    Course      = "Desarrollo de Soluciones en la Nube - TECSUP"
    ManagedBy   = "terraform"
  }

  # FRONTEND_URL: el primero es la web oficial (a ella vuelve el login con Google, App\Support\Frontend);
  # los demás solo se suman a CORS (p. ej. la web de Render mientras dure la migración).
  # Sin dominio propio (fase 1) se usa el host por defecto del Static Web App; con enable_custom_domains, web_domain.
  # La app Flutter NO necesita CORS: no es un navegador y no envía Origin.
  frontend_origins = join(",", concat(
    [var.enable_custom_domains ? "https://${var.web_domain}" : "https://${azurerm_static_web_app.web.default_host_name}"],
    var.extra_frontend_origins
  ))
}
