output "resource_group_name" {
  value = azurerm_resource_group.main.name
}

output "acr_login_server" {
  description = "Registro al que se sube la imagen: az acr build --registry <acr_login_server> ..."
  value       = azurerm_container_registry.main.login_server
}

output "acr_name" {
  description = "Nombre corto del ACR (para az acr build --registry <acr_name>)."
  value       = azurerm_container_registry.main.name
}

output "api_url" {
  description = "URL pública HTTPS de la API (host por defecto del Container App, o el dominio propio si se activó)."
  value       = local.api_url
}

output "api_fqdn" {
  description = "Host del Container App sin esquema (para DNS/diagnóstico)."
  value       = local.api_fqdn
}

output "container_app_name" {
  description = "Nombre del Container App (para az containerapp secret set / logs / update)."
  value       = azurerm_container_app.api.name
}

output "mysql_fqdn" {
  description = "FQDN del servidor MySQL (DB_HOST)."
  value       = azurerm_mysql_flexible_server.main.fqdn
}

output "mysql_administrator_login" {
  value = azurerm_mysql_flexible_server.main.administrator_login
}

output "mysql_administrator_password" {
  description = "Contraseña generada del MySQL (también va en el secreto db-password del Container App)."
  value       = random_password.db.result
  sensitive   = true
}

output "static_web_app_default_hostname" {
  description = "Host por defecto del Static Web App; es la URL de la web en fase 1."
  value       = azurerm_static_web_app.web.default_host_name
}

output "static_web_app_api_key" {
  description = "Token de despliegue del Static Web App (para 'swa deploy')."
  value       = azurerm_static_web_app.web.api_key
  sensitive   = true
}

output "google_redirect_uri" {
  description = "URI de redirección que hay que registrar en Google Cloud Console (OAuth client)."
  value       = "${local.api_url}/api/v1/auth/google/callback"
}
