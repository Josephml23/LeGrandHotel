# ── API Laravel en Azure Container Apps (plan Consumo, serverless) ──
# Por qué Container Apps y no App Service: la suscripción nueva trae CUOTA 0 para instancias Basic (B1) de
# App Service en TODAS las regiones (restricción antifraude de cuentas nuevas; no se levanta cambiando de
# región). Container Apps sí tiene cuota (1 entorno, varios cores de "sandbox"), corre el mismo contenedor
# del ACR y, además, escala solo por concurrencia (KEDA): justo lo que el entregable pide para los cuellos
# de botella. Ver infra/azure/README.md, sección "Por qué Container Apps".

# ── Log Analytics: destino de los logs del contenedor y del entorno ──
# Los logs estructurados de Laravel (LOG_CHANNEL=stderr) llegan aquí; se consultan en el portal con KQL
# (ContainerAppConsoleLogs_CL) o con: az containerapp logs show.
resource "azurerm_log_analytics_workspace" "main" {
  name                = "${local.name}-logs"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  sku                 = "PerGB2018"
  retention_in_days   = 30
  tags                = local.tags
}

# ── Identidad administrada (asignada por el usuario) para tirar la imagen del ACR ──
# Se usa una identidad asignada por el usuario (no del sistema) para romper el huevo-y-gallina: la identidad
# y su permiso AcrPull existen ANTES del Container App, así la primera revisión ya puede descargar la imagen.
resource "azurerm_user_assigned_identity" "api" {
  name                = "${local.name}-api-id"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  tags                = local.tags
}

# ── Entorno de Container Apps ──
resource "azurerm_container_app_environment" "main" {
  name                       = "${local.name}-env"
  resource_group_name        = azurerm_resource_group.main.name
  location                   = azurerm_resource_group.main.location
  log_analytics_workspace_id = azurerm_log_analytics_workspace.main.id
  tags                       = local.tags

  # Azure crea este perfil por defecto; se declara para que el plan no intente quitarlo (sin drift).
  workload_profile {
    name                  = "Consumption"
    workload_profile_type = "Consumption"
  }
}

# ── APP_KEY: si el usuario no la pasa, se genera una válida (base64 de 32 bytes) para que la API arranque ──
resource "random_id" "app_key" {
  byte_length = 32
}

locals {
  app_key = var.app_key != "" ? var.app_key : "base64:${random_id.app_key.b64_std}"

  # FQDN de la API = "<nombre-app>.<dominio-por-defecto-del-entorno>". Se calcula desde el ENTORNO (no desde
  # el propio Container App) para evitar una autorreferencia circular en APP_URL.
  api_fqdn = "${local.name}-api.${azurerm_container_app_environment.main.default_domain}"
  api_url  = var.enable_custom_domains ? "https://${var.api_domain}" : "https://${local.api_fqdn}"
}

# ── Container App: la API, con escalado automático por concurrencia HTTP ──
resource "azurerm_container_app" "api" {
  name                         = "${local.name}-api"
  resource_group_name          = azurerm_resource_group.main.name
  container_app_environment_id = azurerm_container_app_environment.main.id
  revision_mode                = "Single"
  workload_profile_name        = "Consumption"
  tags                         = local.tags

  # Espera a que el permiso AcrPull esté concedido antes de crear la revisión (si no, la primera falla al tirar).
  depends_on = [azurerm_role_assignment.api_acr_pull]

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.api.id]
  }

  registry {
    server   = azurerm_container_registry.main.login_server
    identity = azurerm_user_assigned_identity.api.id
  }

  # Secretos del contenedor. db-password y app-key los pone Terraform; google-* y demo-password quedan en
  # "unset" hasta que el usuario los cargue (az containerapp secret set). ignore_changes evita que el próximo
  # apply pise lo que el usuario cargó a mano.
  secret {
    name  = "db-password"
    value = random_password.db.result
  }
  secret {
    name  = "app-key"
    value = local.app_key
  }
  secret {
    name  = "google-client-id"
    value = var.google_client_id != "" ? var.google_client_id : "unset"
  }
  secret {
    name  = "google-client-secret"
    value = var.google_client_secret != "" ? var.google_client_secret : "unset"
  }
  secret {
    name  = "demo-password"
    value = var.demo_password != "" ? var.demo_password : "unset"
  }

  ingress {
    external_enabled = true
    target_port      = 10000 # EXPOSE del api/Dockerfile.render; start.sh hace que Nginx escuche en $PORT
    transport        = "auto"

    traffic_weight {
      latest_revision = true
      percentage      = 100
    }
  }

  template {
    min_replicas = var.min_replicas # 1 = sin arranque en frío (always-on)
    max_replicas = var.max_replicas # escala hasta aquí bajo carga (demostración de cuellos de botella)

    # Regla de escalado: una réplica nueva por cada N peticiones concurrentes.
    http_scale_rule {
      name                = "http-concurrency"
      concurrent_requests = var.scale_concurrent_requests
    }

    container {
      name   = "api"
      image  = "${azurerm_container_registry.main.login_server}/${var.api_image_name}"
      cpu    = var.container_cpu
      memory = var.container_memory

      # El contenedor tarda en arrancar (corre migraciones antes de servir): sondas tolerantes al arranque.
      startup_probe {
        transport               = "HTTP"
        port                    = 10000
        path                    = "/api/v1/health"
        interval_seconds        = 10
        failure_count_threshold = 30 # hasta ~5 min de arranque (migraciones) sin matar la réplica
      }
      readiness_probe {
        transport               = "HTTP"
        port                    = 10000
        path                    = "/api/v1/health"
        interval_seconds        = 10
        failure_count_threshold = 3
      }
      liveness_probe {
        transport               = "HTTP"
        port                    = 10000
        path                    = "/api/v1/health"
        initial_delay           = 60
        interval_seconds        = 30
        failure_count_threshold = 3
      }

      # ── Variables de entorno (equivalen a los App Settings; mismas que render.yaml, adaptadas) ──
      env {
        name  = "PORT" # start.sh (api/docker/render/start.sh): Nginx escucha en $PORT
        value = "10000"
      }
      env {
        name  = "APP_NAME"
        value = "LeGrandHotel"
      }
      env {
        name  = "APP_ENV"
        value = "production"
      }
      env {
        name  = "APP_DEBUG"
        value = "false"
      }
      env {
        name  = "APP_URL"
        value = local.api_url
      }
      env {
        name  = "APP_LOCALE"
        value = "es"
      }
      env {
        name  = "APP_FALLBACK_LOCALE"
        value = "en"
      }
      env {
        name  = "APP_TIMEZONE"
        value = "America/Lima"
      }
      env {
        name  = "FRONTEND_URL"
        value = local.frontend_origins
      }
      env {
        name  = "LOG_CHANNEL"
        value = "stderr"
      }
      env {
        name  = "LOG_REQUEST_CHANNEL"
        value = "stderr"
      }
      env {
        name  = "LOG_LEVEL"
        value = "info"
      }
      env {
        name  = "DB_CONNECTION"
        value = "mysql"
      }
      env {
        name  = "DB_HOST"
        value = azurerm_mysql_flexible_server.main.fqdn
      }
      env {
        name  = "DB_PORT"
        value = "3306"
      }
      env {
        name  = "DB_DATABASE"
        value = azurerm_mysql_flexible_database.main.name
      }
      env {
        name  = "DB_USERNAME"
        value = azurerm_mysql_flexible_server.main.administrator_login
      }
      env {
        name        = "DB_PASSWORD"
        secret_name = "db-password"
      }
      env {
        name  = "DB_TIMEOUT"
        value = "3"
      }
      env {
        name  = "CACHE_STORE"
        value = "file"
      }
      env {
        name  = "SESSION_DRIVER"
        value = "array"
      }
      env {
        name  = "QUEUE_CONNECTION"
        value = "sync"
      }
      env {
        name  = "MAIL_MAILER"
        value = "log"
      }
      env {
        name  = "SANCTUM_EXPIRATION"
        value = "60"
      }
      env {
        name  = "BCRYPT_ROUNDS"
        value = "12"
      }
      env {
        name  = "RATE_LIMIT_LOGIN"
        value = tostring(var.rate_limit_login)
      }
      env {
        name  = "RATE_LIMIT_REGISTER"
        value = tostring(var.rate_limit_register)
      }
      env {
        name  = "RATE_LIMIT_API"
        value = tostring(var.rate_limit_api)
      }
      env {
        name  = "RUN_MIGRATIONS"
        value = "true"
      }
      env {
        name  = "RUN_SEED"
        value = "false" # ponlo en true una vez (con DEMO_PASSWORD cargado) para sembrar; luego vuelve a false
      }
      env {
        name  = "PHP_FPM_WORKERS"
        value = "5"
      }
      env {
        name        = "APP_KEY"
        secret_name = "app-key"
      }
      env {
        name        = "GOOGLE_CLIENT_ID"
        secret_name = "google-client-id"
      }
      env {
        name        = "GOOGLE_CLIENT_SECRET"
        secret_name = "google-client-secret"
      }
      env {
        name        = "DEMO_PASSWORD"
        secret_name = "demo-password"
      }
    }
  }

  lifecycle {
    # El usuario carga google-client-id/secret y demo-password con `az containerapp secret set`; que el
    # próximo apply no los devuelva a "unset". Las env solo referencian el nombre del secreto, no su valor,
    # así que no hace falta ignorarlas.
    ignore_changes = [secret]
  }
}
