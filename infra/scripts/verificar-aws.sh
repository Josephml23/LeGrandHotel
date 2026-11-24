#!/bin/bash
# Revisa, paso a paso, si tu equipo y tu cuenta de AWS están listos para desplegar LeGrandHotel.
# NO crea ni modifica nada en AWS: solo lee. Y NUNCA imprime una contraseña ni el valor de un secreto:
# de los parámetros de SSM solo dice si existen. Por eso puedes pegar su salida completa en el chat.
#
#   bash infra/scripts/verificar-aws.sh           → antes de `terraform apply` (herramientas, cuenta, tfvars, certificado)
#   bash infra/scripts/verificar-aws.sh despues   → después del apply (secretos en SSM, imagen, balanceador, /health)
#
# Cada línea empieza con OK, FALTA o AVISO. Si no hay ningún FALTA, puedes seguir con el paso siguiente.
set -uo pipefail

FASE=${1:-antes}
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
TFVARS="$ROOT/infra/terraform/terraform.tfvars"
REGION=us-east-1
PREFIJO=/legrandhotel/prod

falta=0
ok()    { echo "OK     $*"; }
mal()   { echo "FALTA  $*"; falta=$((falta + 1)); }
aviso() { echo "AVISO  $*"; }

# En Git Bash las rutas que empiezan con / se convierten en rutas de Windows y rompen los parámetros de SSM.
export MSYS_NO_PATHCONV=1

valor_tfvars() { # valor de una variable de terraform.tfvars, sin comillas ni comentarios
  grep -E "^[[:space:]]*$1[[:space:]]*=" "$TFVARS" 2>/dev/null | head -1 | sed -E 's/^[^=]*=[[:space:]]*//; s/[[:space:]]*#.*$//; s/^"//; s/"[[:space:]]*$//'
}

echo "== Herramientas =="
command -v terraform >/dev/null 2>&1 && ok "terraform: $(terraform version 2>/dev/null | head -1)" || mal "terraform no está instalado (winget install Hashicorp.Terraform) o abre una terminal nueva"
command -v aws >/dev/null 2>&1 && ok "aws cli: $(aws --version 2>&1 | cut -d' ' -f1)" || mal "aws cli no está instalado (winget install Amazon.AWSCLI) o abre una terminal nueva"
command -v docker >/dev/null 2>&1 && ok "docker presente" || aviso "docker no está en el PATH (solo hace falta para migrar datos y para pruebas)"

echo
echo "== Cuenta de AWS =="
if ! command -v aws >/dev/null 2>&1; then
  mal "sin aws cli no se puede revisar la cuenta"
elif ! IDENT=$(aws sts get-caller-identity --output json 2>&1); then
  mal "no hay credenciales de AWS que funcionen. Crea un usuario IAM y ejecuta: aws configure"
else
  ARN=$(echo "$IDENT" | grep -o '"Arn": *"[^"]*"' | sed 's/.*: *"//; s/"$//')
  CUENTA=$(echo "$IDENT" | grep -o '"Account": *"[^"]*"' | sed 's/.*: *"//; s/"$//')
  ok "credenciales válidas (cuenta ...${CUENTA: -4})"
  case "$ARN" in
    *:root) mal "estás usando la cuenta RAÍZ. Crea un usuario IAM y trabaja con él (guía, sección 1)" ;;
    *:user/*) ok "usuario IAM: ${ARN##*/}" ;;
    *) aviso "tipo de identidad no esperado: ${ARN##*:}" ;;
  esac
  REG=$(aws configure get region 2>/dev/null || true)
  [ "${REG:-}" = "$REGION" ] && ok "región por defecto: $REGION" || mal "la región por defecto es '${REG:-ninguna}' y debe ser $REGION (aws configure set region $REGION)"
fi

echo
echo "== Archivo infra/terraform/terraform.tfvars =="
if [ ! -f "$TFVARS" ]; then
  mal "no existe. Cópialo: cp infra/terraform/terraform.tfvars.example infra/terraform/terraform.tfvars y complétalo"
else
  ok "existe (no se sube a git: está en .gitignore)"
  for k in api_domain web_domain acm_certificate_arn budget_email; do
    v=$(valor_tfvars "$k")
    if [ -z "$v" ]; then mal "$k está vacío o falta"
    elif echo "$v" | grep -qiE 'example|000000000000|xxxxxxxx'; then mal "$k todavía tiene el valor de ejemplo ($v)"
    else ok "$k = $v"
    fi
  done
  AMIN=$(valor_tfvars asg_min)
  [ "$FASE" = "antes" ] && [ "${AMIN:-0}" != "0" ] && aviso "asg_min=${AMIN}: el PRIMER apply debe llevar asg_min = 0 (todavía no hay imagen en ECR)"
fi

echo
echo "== Certificado ACM =="
ARNCERT=$(valor_tfvars acm_certificate_arn)
if [ -z "${ARNCERT:-}" ] || echo "${ARNCERT:-}" | grep -qiE '000000000000|xxxxxxxx'; then
  aviso "sin ARN real de certificado todavía; se revisa cuando lo pongas en terraform.tfvars"
elif command -v aws >/dev/null 2>&1; then
  if DETALLE=$(aws acm describe-certificate --region "$REGION" --certificate-arn "$ARNCERT" --query 'Certificate.[Status,DomainName,join(`,`,SubjectAlternativeNames)]' --output text 2>&1); then
    ESTADO=$(echo "$DETALLE" | cut -f1)
    [ "$ESTADO" = "ISSUED" ] && ok "certificado emitido y validado" || mal "el certificado está en estado $ESTADO (debe ser ISSUED: falta crear el registro CNAME de validación en tu DNS)"
    for d in "$(valor_tfvars api_domain)" "$(valor_tfvars web_domain)"; do
      [ -z "$d" ] && continue
      echo "$DETALLE" | grep -q "$d" && ok "el certificado cubre $d" || mal "el certificado NO cubre $d"
    done
  else
    mal "no pude leer el certificado: $(echo "$DETALLE" | head -1)"
  fi
fi

if [ "$FASE" = "despues" ]; then
  echo
  echo "== Secretos en SSM (solo se comprueba que existan; nunca se muestra su valor) =="
  for p in APP_KEY GOOGLE_CLIENT_ID GOOGLE_CLIENT_SECRET; do
    aws ssm get-parameter --region "$REGION" --name "$PREFIJO/$p" --query 'Parameter.Name' --output text >/dev/null 2>&1 \
      && ok "$p cargado" || mal "$p NO está cargado en SSM (sin APP_KEY la API no arranca)"
  done
  aws ssm get-parameter --region "$REGION" --name "$PREFIJO/DEMO_PASSWORD" --query 'Parameter.Name' --output text >/dev/null 2>&1 \
    && ok "DEMO_PASSWORD cargado" || aviso "DEMO_PASSWORD no está: solo hace falta si vas a sembrar las cuentas de demostración"

  echo
  echo "== Imagen y despliegue =="
  IMG=$(aws ssm get-parameter --region "$REGION" --name "$PREFIJO/API_IMAGE" --query 'Parameter.Value' --output text 2>/dev/null || true)
  case "${IMG:-}" in
    "") mal "no existe $PREFIJO/API_IMAGE: ¿hiciste el apply?" ;;
    *:bootstrap) aviso "API_IMAGE sigue en :bootstrap: falta lanzar el workflow Deploy con FIRST_DEPLOY=true" ;;
    *) ok "API_IMAGE apunta a una imagen real (${IMG##*:})" ;;
  esac
  CAP=$(aws autoscaling describe-auto-scaling-groups --region "$REGION" --auto-scaling-group-names legrandhotel-prod-api --query 'AutoScalingGroups[0].[MinSize,DesiredCapacity,length(Instances)]' --output text 2>/dev/null || true)
  [ -n "${CAP:-}" ] && ok "grupo de instancias (mínimo / deseado / encendidas): $CAP" || aviso "no encontré el grupo legrandhotel-prod-api"

  echo
  echo "== La API responde =="
  API=$(valor_tfvars api_domain)
  if [ -n "${API:-}" ]; then
    CODIGO=$(curl -s -m 30 -o /dev/null -w '%{http_code}' "https://$API/api/v1/health" 2>/dev/null || echo 000)
    [ "$CODIGO" = "200" ] && ok "https://$API/api/v1/health → 200" || mal "https://$API/api/v1/health → $CODIGO (si el DNS aún no apunta al balanceador, prueba con su dirección y curl -k)"
  fi
fi

echo
if [ "$falta" -eq 0 ]; then
  echo ">> Sin FALTAs. Puedes seguir con el paso siguiente de docs/migracion-aws.md."
else
  echo ">> Hay $falta FALTA(s). Resuélvelos en el orden en que aparecen y vuelve a correr este script."
fi
exit 0
