# ── Azure Container Registry: guarda la imagen Docker de la API ──
# admin_enabled = false: la Web App tira la imagen con su identidad administrada (AcrPull), sin usuario/clave.
resource "azurerm_container_registry" "main" {
  name                = replace("${local.name}acr", "-", "") # sin guiones: el nombre del ACR es alfanumérico
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  sku                 = var.acr_sku
  admin_enabled       = false
  tags                = local.tags
}

# La identidad del Container App (asignada por el usuario) puede leer y descargar imágenes del ACR.
resource "azurerm_role_assignment" "api_acr_pull" {
  scope                = azurerm_container_registry.main.id
  role_definition_name = "AcrPull"
  principal_id         = azurerm_user_assigned_identity.api.principal_id
}
