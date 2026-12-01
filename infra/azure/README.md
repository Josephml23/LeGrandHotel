# Infraestructura de LeGrandHotel en Azure

Terraform (`infra/azure`, proveedor `azurerm`) para desplegar LeGrandHotel en Azure. Diseño **simple**, pensado
para una demo de pocos días. Reemplaza al de AWS (`infra/terraform`, que se conserva como referencia; ver el
porqué en `MAPA-legrandhotel.md`, sección «Cambio de rumbo (2026-11-30): de AWS a Azure»).

**Aplicado y verificado el 2026-11-30** en la suscripción de prueba (crédito gratuito). La API responde en Azure
(`/api/v1/health` → 200, base y caché «ok»); la web carga en el Static Web App y habla con la API (CORS correcto).

```
Usuario ─▶ Static Web App (Free, HTTPS gratis) ──────────────▶ web/dist (React, SPA)
Usuario ─▶ Container App (Consumo, serverless, escala 1→N) ───▶ imagen Docker de la API (Laravel)
                 │   (host HTTPS gratis *.azurecontainerapps.io)
                 ├─▶ Azure Container Registry (ACR) — de ahí tira la imagen (identidad de usuario, AcrPull)
                 ├─▶ Azure Database for MySQL Flexible Server (Burstable B1ms, base "legrandhotel")
                 │       (firewall "Allow Azure services")
                 └─▶ Log Analytics — logs estructurados del contenedor (stderr)
Presupuesto del grupo de recursos ─▶ alerta por correo al 80 % previsto y 100 % real
```

## Por qué Container Apps (y no App Service)

La suscripción nueva trae **cuota 0 para instancias Basic (B1) de App Service en TODAS las regiones** (restricción
antifraude de cuentas nuevas; se verificó intentando crear un plan B1 en westus2, eastus2 y centralus: las tres
dan «Current Limit: 0»). No se levanta cambiando de región. **Azure Container Apps sí tiene cuota** (1 entorno
gestionado, 10 «sandbox cores») y corre el mismo contenedor del ACR. Ventaja extra para el entregable: Container
Apps **escala solo** por concurrencia HTTP (KEDA), justo lo que se pide para el control de cuellos de botella.

Otras dos trabas de cuenta nueva y su solución:
- **MySQL no se podía crear en `eastus`** (`ProvisionNotSupportedForRegion`): se usa **`westus2`**, donde sí hay.
- **ACR Tasks bloqueado** (`TasksOperationsNotAllowed`): `az acr build` (construir en la nube) no está permitido.
  La imagen se construye **localmente con Docker** y se sube con `docker push` (ver despliegue, paso 3).

## Recursos

| Archivo | Recurso | Para qué |
| --- | --- | --- |
| `main.tf` | `azurerm_resource_group` | Grupo de recursos en `location` (`westus2`) |
| `acr.tf` | `azurerm_container_registry` (Basic) | Guarda la imagen Docker de la API |
| `acr.tf` | `azurerm_role_assignment` (AcrPull) | La identidad del Container App tira la imagen del ACR |
| `app.tf` | `azurerm_log_analytics_workspace` | Destino de los logs del contenedor y del entorno |
| `app.tf` | `azurerm_user_assigned_identity` | Identidad del Container App para AcrPull (sin usuario/clave) |
| `app.tf` | `azurerm_container_app_environment` | Entorno de Container Apps (plan Consumo) |
| `app.tf` | `azurerm_container_app` | La API Laravel en un contenedor, con escalado automático 1→N y sondas de salud |
| `database.tf` | `azurerm_mysql_flexible_server` + `..._database` + firewall + config | MySQL 8.0, base `legrandhotel`, acceso desde servicios de Azure, sin TLS |
| `web.tf` | `azurerm_static_web_app` (Free) + `..._custom_domain` | Sirve la web React; dominio `app.` con HTTPS gratis (fase 2) |
| `budget.tf` | `azurerm_consumption_budget_resource_group` | Alerta de costo por correo (umbral bajo) |
| `outputs.tf` | — | URL de la API, login del ACR, FQDN de MySQL, token de la web, redirect de Google, etc. |

## Costo estimado (aprox., mensual, encendido 24/7)

| Recurso | SKU | USD/mes aprox. |
| --- | --- | --- |
| Container App | Consumo, 0.5 vCPU / 1 GiB, 1 réplica mínima | ~15-20 (escala a menos si bajas a 0 réplicas) |
| MySQL Flexible Server | Burstable B_Standard_B1ms, 20 GB | ~12-15 |
| Container Registry | Basic | ~5 |
| Static Web App | Free | 0 |
| Log Analytics | ingesta de demo | <1-3 |
| Static Web App / certificados | gestionados | 0 |

**Total típico: ~30-40 USD/mes encendido 24/7.** Container Apps cobra por uso: con `min_replicas = 0` escala a cero
(arranque en frío) y casi no cuesta sin tráfico; con `min_replicas = 1` (lo puesto) no hay arranque en frío pero
paga la réplica siempre encendida. El crédito gratuito de Azure (200 USD, 30 días) alcanza de sobra para la demo.
La alerta de presupuesto de 10 USD avisa dentro del primer mes. (Cifras aproximadas; confirmar en Cost Management.)

## Qué pone el usuario a mano (tras el despliegue)

**Secretos del Container App** (no van en el repositorio). `db-password` y `app-key` los pone Terraform; el usuario
carga los suyos con `az containerapp secret set` (quedan en «unset» hasta entonces):

```powershell
az containerapp secret set -n legrandhotel-prod-api -g legrandhotel-prod-rg --secrets `
  google-client-id=<TU_GOOGLE_CLIENT_ID> `
  google-client-secret=<TU_GOOGLE_CLIENT_SECRET> `
  demo-password=<TU_DEMO_PASSWORD>
```

- `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET` — Google Cloud Console (solo para el login de clientes con Google).
- `DEMO_PASSWORD` — necesaria para sembrar las cuentas de demostración (siguiente punto).
- La contraseña del MySQL la **genera Terraform** y la pone en el secreto `db-password`; no hay que tocarla.

**Sembrar las cuentas de demostración** (una vez; sin esto no hay ninguna cuenta para entrar). Con `demo-password`
ya cargada, activa el seed, espera a la nueva revisión y vuelve a apagarlo:

```powershell
az containerapp update -n legrandhotel-prod-api -g legrandhotel-prod-rg --set-env-vars RUN_SEED=true
# espera ~1-2 min; verifica el login; luego:
az containerapp update -n legrandhotel-prod-api -g legrandhotel-prod-rg --set-env-vars RUN_SEED=false
```

**Google OAuth**: registra en Google Cloud Console → Credenciales → tu cliente OAuth, como URI de redirección
autorizado, el valor de `terraform output google_redirect_uri`
(`https://<host-del-container-app>/api/v1/auth/google/callback`).

## Despliegue (resumen de lo que se hizo, reproducible)

Requisitos: `az login`, Terraform, Docker Desktop encendido. `subscription_id` en `terraform.tfvars`.

1. **Fase A — crear el ACR primero** (para poder subirle la imagen):
   ```powershell
   terraform init
   terraform apply -target=azurerm_container_registry.main -auto-approve
   ```
2. **Construir y subir la imagen** (local, porque ACR Tasks está bloqueado en cuentas nuevas):
   ```powershell
   az acr login --name $(terraform output -raw acr_name)
   docker build -f api/Dockerfile.render -t "$(terraform output -raw acr_login_server)/legrandhotel-api:latest" api
   docker push "$(terraform output -raw acr_login_server)/legrandhotel-api:latest"
   ```
3. **Resto de la infra + el Container App**:
   ```powershell
   terraform apply -auto-approve
   ```
   Crea MySQL, entorno, identidad, Static Web App, presupuesto y el Container App (que ya tira la imagen subida).
   El contenedor corre las migraciones al arrancar (`RUN_MIGRATIONS=true`); la API responde en ~1-2 min.
4. **Publicar la web** apuntando a la API:
   ```powershell
   $env:VITE_API_URL = "$(terraform output -raw api_url)/api/v1"
   npm --prefix web ci; npm --prefix web run build
   npx @azure/static-web-apps-cli deploy web/dist --env production `
     --deployment-token $(terraform output -raw static_web_app_api_key)
   ```
5. **Secretos, seed y Google**: ver «Qué pone el usuario a mano».
6. **Verificar**: `curl $(terraform output -raw api_url)/api/v1/health` → 200; abrir el host del Static Web App.

### Dominios propios (fase 2, opcional)

El despliegue usa los hosts HTTPS gratis `*.azurecontainerapps.io` (API) y `*.azurestaticapps.net` (web), que
bastan para k6, la app Flutter y la demo. Para usar `api.legranhotel.store` / `app.legranhotel.store` hay que
añadir el dominio propio del Static Web App (`enable_custom_domains = true` + CNAME) y, para la API, enlazar el
dominio en el Container App (`az containerapp hostname add` + certificado gestionado) — no está automatizado aquí.

## Migraciones y seed

El contenedor es el mismo que en Render; su arranque (`api/docker/render/start.sh`) corre `php artisan migrate
--force` si `RUN_MIGRATIONS=true` (así se deja) y `php artisan db:seed --force` si `RUN_SEED=true`.

- **Migraciones**: automáticas en cada arranque. Idempotentes; con `min_replicas = 1` y revisión única no hay
  carrera. (Si subes réplicas mínimas a 2+, desactiva `RUN_MIGRATIONS` y migra en un paso aparte.)
- **Datos de demostración**: `db:seed --force` (el `DemoSeeder` completo, idempotente). Ver arriba el toggle de
  `RUN_SEED`. Sin seed, la base está vacía y no existe ninguna cuenta para entrar.

## Limitaciones y decisiones

- **MySQL sin TLS** (`require_secure_transport = OFF`): con TLS, Azure exige el certificado raíz de Microsoft en el
  contenedor (`MYSQL_ATTR_SSL_CA`, ya soportado en `config/database.php`). Para una demo con acceso restringido a
  «servicios de Azure» se omite. Endurecer: config a `ON`, montar el root en la imagen y exponer `MYSQL_ATTR_SSL_CA`.
- **Acceso a MySQL por «Allow Azure services»** (regla `0.0.0.0-0.0.0.0`): el Container App sale con IPs dinámicas;
  abrir por IP no sirve y la VNet suma subred delegada + Private DNS. Para pocos días, lo público-restringido basta.
- **MySQL 8.0, no 8.4**: Azure Flexible Server no ofrece 8.4; el esquema se verificó contra `/api/v1/health` tras el
  despliegue (base «ok»).
- **Static Web App en otra región**: SWA solo vive en algunas regiones (`eastus2`), distinta de `location`
  (`westus2`). Es correcto y esperado.
- **Imagen antes del Container App**: por eso el despliegue va en fases (ACR → imagen → resto). Si creas el Container
  App sin la imagen en el ACR, la primera revisión falla al tirarla.
- **Cuenta nueva (cuotas)**: B1 de App Service en 0, MySQL no en eastus, ACR Tasks bloqueado (ver arriba). Todo
  resuelto con Container Apps + westus2 + build local. Registrado en `docs/incidentes.md`.
- **Secreto vacío no permitido**: `google-*` y `demo-password` arrancan con el valor `"unset"` (Container Apps no
  acepta secretos vacíos); el usuario los sobrescribe. `ignore_changes = [secret]` evita que el apply los pise.

## Estado del `terraform plan`

`terraform validate`, `plan` y `apply` ejecutados contra la cuenta real (Terraform v1.17.2, azurerm v4.x). Durante
el apply con `-target` por fases, el Static Web App quedó creado en Azure pero fuera del estado; se reconcilió con
`terraform import azurerm_static_web_app.web <id>`. Un `terraform plan` limpio tras el import no muestra cambios.
