# Prueba de carga de LeGrandHotel contra Azure, en UN solo comando (PowerShell).
#
#   .\tests\k6\probar-carga-azure.ps1 -Reservas 10000     # 200 usuarios crean 10 000 reservas
#   .\tests\k6\probar-carga-azure.ps1 -Reservas 50000     # ... o 50 000
#   .\tests\k6\probar-carga-azure.ps1 -Limpiar            # borra los datos de prueba y restaura todo
#
# Hace solo: abre el firewall a tu IP, siembra habitaciones/clientes/usuarios, sube los límites,
# corre k6 y deja el reporte en docs\pruebas\. Requiere az, terraform, php y k6 (abre una terminal nueva).
param(
  [int]$Reservas = 10000,
  [int]$Usuarios = 200,
  [string]$Duracion = '2m',   # reparte las reservas en este tiempo (p. ej. 2m). '' = lo más rápido posible
  [switch]$Limpiar
)
$ErrorActionPreference = 'Stop'

$ROOT  = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSCommandPath))   # ...\LeGrandHotel (el script está en tests\k6\)
$API   = Join-Path $ROOT 'api'
$TFDIR = Join-Path $ROOT 'infra\azure'
$RG    = 'legrandhotel-prod-rg'
$MYSQL = 'legrandhotel-prod-mysql'
$BASE  = 'https://legrandhotel-prod-api.blackbay-7f3e6659.westus2.azurecontainerapps.io/api/v1'

# Localiza una herramienta en el PATH y, si no está, en su ruta de instalación conocida.
function Buscar($nombre, $respaldos) {
  $c = (Get-Command $nombre -ErrorAction SilentlyContinue).Source
  if ($c) { return $c }
  foreach ($r in $respaldos) { if (Test-Path $r) { return $r } }
  throw "No encuentro '$nombre'. Cierra esta ventana y abre una terminal NUEVA (Inicio > PowerShell)."
}
$tf = Buscar 'terraform' @("$env:LOCALAPPDATA\Microsoft\WinGet\Packages\Hashicorp.Terraform_Microsoft.Winget.Source_8wekyb3d8bbwe\terraform.exe")
$az = Buscar 'az' @('C:\Program Files\Microsoft SDKs\Azure\CLI2\wbin\az.cmd')

# terraform se corre DENTRO de infra\azure (evita el lío de -chdir en PowerShell).
function TF { param([Parameter(ValueFromRemainingArguments)]$a)
  Push-Location $TFDIR; try { & $tf @a } finally { Pop-Location }
}

Write-Host '> Leyendo la contraseña de la base...' -ForegroundColor Cyan
$pw = (TF output -raw mysql_administrator_password)
if (-not $pw) { throw 'No pude leer la contraseña de la base (revisa az login y terraform).' }
$env:DB_CONNECTION='mysql'; $env:DB_HOST="$MYSQL.mysql.database.azure.com"; $env:DB_PORT='3306'
$env:DB_DATABASE='legrandhotel'; $env:DB_USERNAME='lgadmin'; $env:DB_PASSWORD=$pw

Push-Location $API
php artisan config:clear | Out-Null

if ($Limpiar) {
  Write-Host '> Borrando los datos de prueba...' -ForegroundColor Cyan
  php artisan k6:limpiar --masivos
  Pop-Location
  Write-Host '> Restaurando los límites de peticiones...' -ForegroundColor Cyan
  TF apply -auto-approve | Out-Null
  & $az mysql flexible-server firewall-rule delete -g $RG -n $MYSQL --rule-name mi-pc --yes 2>$null | Out-Null
  Write-Host 'Listo: datos de prueba borrados, límites restaurados, firewall cerrado.' -ForegroundColor Green
  return
}

Write-Host '> Abriendo el firewall de MySQL a tu IP...' -ForegroundColor Cyan
$ip = (Invoke-RestMethod https://api.ipify.org)
& $az mysql flexible-server firewall-rule create -g $RG -n $MYSQL --rule-name mi-pc --start-ip-address $ip --end-ip-address $ip 2>$null | Out-Null

Write-Host "> Sembrando habitaciones, clientes y $Usuarios usuarios..." -ForegroundColor Cyan
$env:MASSIVE_ROOMS='800'; $env:MASSIVE_RESERVATIONS='1'   # solo crea habitaciones y clientes; las reservas las crea k6
php artisan db:seed --class=MassiveDataSeeder --force | Select-Object -Last 1
$env:K6_USERS="$Usuarios"; $env:K6_PASSWORD='CargaK6-2026'
php artisan db:seed --class=LoadTestUsersSeeder --force | Select-Object -Last 1
Pop-Location

Write-Host '> Subiendo límites y escalado del servidor (temporal)...' -ForegroundColor Cyan
TF apply -var="rate_limit_login=100000" -var="rate_limit_api=100000" -var="scale_concurrent_requests=10" -var="max_replicas=10" -auto-approve | Out-Null
Start-Sleep -Seconds 30

$msgTiempo = if ($Duracion) { "en $Duracion" } else { 'lo más rápido posible' }
Write-Host "> Corriendo k6: $Usuarios usuarios crean $Reservas reservas ($msgTiempo)..." -ForegroundColor Cyan
$env:BASE_URL=$BASE; $env:USERS="$Usuarios"; $env:RES_TOTAL="$Reservas"; $env:DURACION="$Duracion"
$env:K6_PASSWORD='CargaK6-2026'; $env:SETUP_TIMEOUT='300s'
$env:K6_WEB_DASHBOARD='true'; $env:K6_WEB_DASHBOARD_EXPORT="docs/pruebas/azure-$Reservas.html"
Push-Location $ROOT
k6 run tests/k6/reservas-50x1000.js
Pop-Location

Write-Host ""
Write-Host "Reporte con gráficos: docs\pruebas\azure-$Reservas.html" -ForegroundColor Green
Write-Host "Cuando termines, limpia y restaura con:  .\tests\k6\probar-carga-azure.ps1 -Limpiar" -ForegroundColor Yellow
