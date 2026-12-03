#!/usr/bin/env bash
# Corre Checkov con las variables de un entorno y aplica la política de deuda técnica con OPA.
# Uso: .github/scripts/revisar-checkov.sh <dev|prod> [rama_base_del_pr]
# Falla (exit 1) si aparece un hallazgo nuevo, si la deuda crece o si un PR que cambia
# Terraform no resuelve el mínimo de hallazgos fijado en terraform/checkov-deuda.json.
set -euo pipefail

ENTORNO="$1"
RAMA_BASE="${2:-}"
SALIDA="reportes-checkov/${ENTORNO}"
mkdir -p "$SALIDA"

# 1. Checkov sobre el código con las variables del entorno (los skips con razón están en el propio código)
checkov -d terraform --framework terraform \
  --var-file "terraform/${ENTORNO}.tfvars" \
  --soft-fail --quiet --compact \
  -o cli -o json -o junitxml --output-file-path "$SALIDA" > /dev/null

jq '[(if type == "array" then .[] else . end) | .results.failed_checks[] | "\(.check_id)|\(.resource)"] | unique' \
  "$SALIDA/results_json.json" > "$SALIDA/fallas.json"

# 2. Deuda registrada en la rama destino del PR (si existe) y si el PR toca Terraform
DEUDA_BASE="null"
TOCO_TERRAFORM="false"
if [ -n "$RAMA_BASE" ]; then
  git fetch --no-tags --depth=1 origin "$RAMA_BASE" >/dev/null 2>&1 || true
  if git show "origin/${RAMA_BASE}:terraform/checkov-deuda.json" > "$SALIDA/deuda-base.json" 2>/dev/null; then
    DEUDA_BASE="$(cat "$SALIDA/deuda-base.json")"
  fi
  if git diff --name-only "origin/${RAMA_BASE}" HEAD | grep -Eq '^terraform/.*\.(tf|tfvars)$'; then
    TOCO_TERRAFORM="true"
  fi
fi

jq -n \
  --arg entorno "$ENTORNO" \
  --slurpfile fallas "$SALIDA/fallas.json" \
  --slurpfile deuda terraform/checkov-deuda.json \
  --argjson deuda_base "$DEUDA_BASE" \
  --argjson toco_terraform "$TOCO_TERRAFORM" \
  '{entorno: $entorno, fallas: $fallas[0], deuda: $deuda[0], deuda_base: $deuda_base, toco_terraform: $toco_terraform}' \
  > "$SALIDA/entrada-opa.json"

# 3. Política con OPA
opa eval --format raw -d .github/politicas/checkov_deuda.rego -i "$SALIDA/entrada-opa.json" \
  'concat("\n", sort([m | some m in data.checkov.deuda.deny]))' > "$SALIDA/rechazos.txt"

PASAN=$(jq '[(if type == "array" then .[] else . end) | .summary.passed] | add' "$SALIDA/results_json.json")
FALLAN=$(jq 'length' "$SALIDA/fallas.json")
SALTADOS=$(jq '[(if type == "array" then .[] else . end) | .summary.skipped] | add' "$SALIDA/results_json.json")
PERMITIDOS=$(jq --arg e "$ENTORNO" '.permitidos[$e] | length' terraform/checkov-deuda.json)

{
  echo "### Checkov (${ENTORNO})"
  echo ""
  echo "| Pasan | Fallan (deuda registrada) | Saltados con razón técnica |"
  echo "|---|---|---|"
  echo "| ${PASAN} | ${FALLAN} (${PERMITIDOS} permitidos) | ${SALTADOS} |"
  echo ""
  if grep -q '[^[:space:]]' "$SALIDA/rechazos.txt"; then
    echo "**La política de deuda técnica rechazó el cambio:**"
    echo ""
    sed 's/^/- /' "$SALIDA/rechazos.txt"
  else
    echo "Política de deuda técnica: OK"
  fi
} | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"

if grep -q '[^[:space:]]' "$SALIDA/rechazos.txt"; then
  exit 1
fi
