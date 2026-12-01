# ── Azure Database for MySQL Flexible Server (Burstable B1ms) ──
# Acceso público con firewall "Allow Azure services": lo más simple para una demo. La Web App de App Service
# sale con IPs dinámicas, así que abrir por IP no sirve; la integración con VNet añade subred delegada y
# Private DNS (más piezas). Para pocos días, el acceso público restringido a servicios de Azure basta.
resource "random_password" "db" {
  length  = 24
  special = false # evita comillas y símbolos que compliquen la cadena de conexión
}

resource "azurerm_mysql_flexible_server" "main" {
  name                   = "${local.name}-mysql"
  resource_group_name    = azurerm_resource_group.main.name
  location               = azurerm_resource_group.main.location
  administrator_login    = "lgadmin"
  administrator_password = random_password.db.result
  sku_name               = var.mysql_sku
  version                = var.mysql_version
  backup_retention_days  = 7
  # Sin zona de alta disponibilidad (demo de una sola instancia, para ahorrar).
  tags = local.tags

  storage {
    size_gb = var.mysql_storage_gb
  }

  lifecycle {
    # Azure elige la zona de disponibilidad al crear; no forzar recreación si cambia.
    ignore_changes = [zone]
  }
}

resource "azurerm_mysql_flexible_database" "main" {
  name                = "legrandhotel"
  resource_group_name = azurerm_resource_group.main.name
  server_name         = azurerm_mysql_flexible_server.main.name
  charset             = "utf8mb4"
  collation           = "utf8mb4_unicode_ci"
}

# Permite que los servicios de Azure (entre ellos la Web App) se conecten. La regla 0.0.0.0-0.0.0.0 es el
# caso especial "Allow access to Azure services" de MySQL Flexible Server.
resource "azurerm_mysql_flexible_server_firewall_rule" "azure_services" {
  name                = "AllowAzureServices"
  resource_group_name = azurerm_resource_group.main.name
  server_name         = azurerm_mysql_flexible_server.main.name
  start_ip_address    = "0.0.0.0"
  end_ip_address      = "0.0.0.0"
}

# require_secure_transport = OFF: la API se conecta sin TLS. Con TLS Azure exige el certificado raíz
# (MYSQL_ATTR_SSL_CA) dentro del contenedor; para una demo con acceso restringido a Azure se omite.
# Para endurecer: pon ON, descarga el root de Microsoft y expón MYSQL_ATTR_SSL_CA a la API.
resource "azurerm_mysql_flexible_server_configuration" "secure_transport" {
  name                = "require_secure_transport"
  resource_group_name = azurerm_resource_group.main.name
  server_name         = azurerm_mysql_flexible_server.main.name
  value               = "OFF"
}
