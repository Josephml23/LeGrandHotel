variable "subscription_id" {
  description = "ID de la suscripción de Azure. Obligatorio para plan/apply; para validate se puede dejar vacío."
  type        = string
  default     = ""
}

variable "environment" {
  type    = string
  default = "prod"
}

variable "location" {
  description = "Región del grupo de recursos, el plan, la Web App, el ACR y MySQL."
  type        = string
  default     = "eastus"
}

variable "static_web_app_location" {
  description = "Static Web Apps solo existe en algunas regiones (eastus2, centralus, westus2, westeurope, eastasia). NO es eastus."
  type        = string
  default     = "eastus2"
}

# ── Dominios ──────────────────────────────────────────────────────────────────
variable "api_domain" {
  description = "Dominio de la API (p. ej. api.legranhotel.store). Se enlaza a la Web App con certificado gratis de App Service."
  type        = string
  default     = "api.legranhotel.store"
}

variable "web_domain" {
  description = "Dominio de la web (p. ej. app.legranhotel.store). Se usa en CORS (FRONTEND_URL) y en el Static Web App."
  type        = string
  default     = "app.legranhotel.store"
}

variable "enable_custom_domains" {
  description = <<-EOT
    Enlazar los dominios personalizados y emitir los certificados gratis. Déjalo en false en el primer apply:
    los enlaces exigen que los registros DNS (CNAME + TXT asuid) ya existan. Crea el DNS, luego ponlo en true
    y vuelve a aplicar. Ver README (despliegue en dos fases).
  EOT
  type        = bool
  default     = false
}

variable "extra_frontend_origins" {
  description = "Otros orígenes web permitidos por CORS (p. ej. https://legrandhotel-web.onrender.com durante la migración)."
  type        = list(string)
  default     = []
}

# ── Tamaños del Container App ─────────────────────────────────────────────────────
variable "container_cpu" {
  description = "vCPU por réplica del Container App (0.25, 0.5, 0.75, 1.0...). Debe casar con la memoria."
  type        = number
  default     = 0.5
}

variable "container_memory" {
  description = "Memoria por réplica (p. ej. 1Gi). La combinación cpu/memoria debe ser una permitida por Container Apps."
  type        = string
  default     = "1Gi"
}

variable "min_replicas" {
  description = "Réplicas mínimas. 1 = always-on (sin arranque en frío)."
  type        = number
  default     = 1
}

variable "max_replicas" {
  description = "Réplicas máximas bajo carga. Súbelo para las pruebas k6 (tope real: max_replicas*cpu <= cores de sandbox)."
  type        = number
  default     = 5
}

variable "scale_concurrent_requests" {
  description = "Peticiones concurrentes por réplica que disparan una réplica nueva (regla de escalado HTTP)."
  type        = number
  default     = 50
}

# ── Tamaños (SKU) ───────────────────────────────────────────────────────────────
variable "mysql_sku" {
  description = "SKU de MySQL Flexible Server. B_Standard_B1ms = Burstable 1 vCPU, 2 GB."
  type        = string
  default     = "B_Standard_B1ms"
}

variable "mysql_version" {
  description = "Versión de MySQL del Flexible Server. Azure ofrece 8.0.21 (no 8.4)."
  type        = string
  default     = "8.0.21"
}

variable "mysql_storage_gb" {
  description = "Almacenamiento de MySQL en GB (mínimo 20)."
  type        = number
  default     = 20
}

variable "acr_sku" {
  description = "SKU del Azure Container Registry. Basic alcanza para una imagen."
  type        = string
  default     = "Basic"
}

# ── Imagen de la API ────────────────────────────────────────────────────────────
variable "api_image_name" {
  description = <<-EOT
    Nombre:tag de la imagen de la API dentro del ACR (p. ej. legrandhotel-api:latest). El usuario la construye
    con api/Dockerfile.render y la sube al ACR ANTES de que la Web App pueda arrancar el contenedor.
  EOT
  type        = string
  default     = "legrandhotel-api:latest"
}

# ── Límites por minuto (iguales a Render) ───────────────────────────────────────
variable "rate_limit_login" {
  type    = number
  default = 5
}

variable "rate_limit_register" {
  type    = number
  default = 3
}

variable "rate_limit_api" {
  description = "Peticiones autenticadas por minuto por usuario. Súbelo solo durante las pruebas de carga k6."
  type        = number
  default     = 60
}

# ── Secretos que pone el usuario (no deben quedar en el repositorio) ─────────────
# Déjalos vacíos en tfvars y cárgalos a mano en los App Settings de la Web App (portal o az webapp config),
# o pásalos por variable de entorno TF_VAR_app_key, etc. Sin APP_KEY la API no arranca.
variable "app_key" {
  description = "APP_KEY de Laravel (base64:...). Generar con: php artisan key:generate --show"
  type        = string
  default     = ""
  sensitive   = true
}

variable "google_client_id" {
  description = "GOOGLE_CLIENT_ID (Google Cloud Console)."
  type        = string
  default     = ""
  sensitive   = true
}

variable "google_client_secret" {
  description = "GOOGLE_CLIENT_SECRET (Google Cloud Console)."
  type        = string
  default     = ""
  sensitive   = true
}

variable "demo_password" {
  description = "DEMO_PASSWORD de las cuentas de demostración. Solo hace falta si se siembran (RUN_SEED=true)."
  type        = string
  default     = ""
  sensitive   = true
}

# ── Presupuesto ─────────────────────────────────────────────────────────────────
variable "budget_email" {
  description = "Correo que recibe la alerta de presupuesto."
  type        = string
  default     = ""
}

variable "budget_limit_usd" {
  description = "Umbral del presupuesto en USD. Bajo a propósito para avisar temprano."
  type        = number
  default     = 10
}

variable "budget_start_date" {
  description = "Primer día del mes en que arranca el presupuesto (RFC3339, día 1). Actualízalo al mes en curso."
  type        = string
  default     = "2026-12-01T00:00:00Z"
}

variable "budget_end_date" {
  description = "Fin del período del presupuesto (RFC3339)."
  type        = string
  default     = "2027-12-01T00:00:00Z"
}
