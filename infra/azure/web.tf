# ── Azure Static Web Apps (plan Free): sirve la web React de web/ ──
# Elección frente a Storage + CDN: el plan Free de Static Web Apps da HTTPS con certificado gestionado GRATIS
# para el dominio personalizado y rutas SPA (fallback a index.html). Con Storage static website el HTTPS en un
# dominio propio exige Azure CDN/Front Door (más piezas y costo). Para una demo, Static Web Apps es más simple.
#
# Terraform crea el recurso pero NO sube el contenido. El usuario construye y publica el build con el token:
#   npm --prefix web ci
#   VITE_API_URL="https://<api_domain>/api/v1" npm --prefix web run build
#   npx @azure/static-web-apps-cli deploy web/dist \
#     --deployment-token "$(terraform output -raw static_web_app_api_key)" --env production
resource "azurerm_static_web_app" "web" {
  name                = "${local.name}-web"
  resource_group_name = azurerm_resource_group.main.name
  location            = var.static_web_app_location # NO var.location: SWA vive en pocas regiones
  sku_tier            = "Free"
  sku_size            = "Free"
  tags                = local.tags
}

# Dominio personalizado del Static Web App (app_domain). Requiere CNAME web_domain → <swa>.azurestaticapps.net
# creado antes. Por eso va tras enable_custom_domains (despliegue en dos fases, ver README).
resource "azurerm_static_web_app_custom_domain" "web" {
  count             = var.enable_custom_domains ? 1 : 0
  static_web_app_id = azurerm_static_web_app.web.id
  domain_name       = var.web_domain
  validation_type   = "cname-delegation"
}
