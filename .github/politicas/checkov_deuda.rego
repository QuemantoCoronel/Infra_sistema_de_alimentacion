# Política de deuda técnica de Checkov (se evalúa con OPA en cada PR y antes de cada despliegue).
#
# Entrada (la arma .github/scripts/revisar-checkov.sh):
#   entorno         "prod" o "dev"
#   fallas          hallazgos que Checkov encontró ahora: ["CHECK_ID|recurso", ...]
#   deuda           terraform/checkov-deuda.json de esta rama
#   deuda_base      terraform/checkov-deuda.json de la rama destino del PR (null si no existe o no es PR)
#   toco_terraform  true si el PR cambia archivos .tf o .tfvars
#
# Reglas:
#   1. No se aceptan hallazgos nuevos: todo lo que falla debe estar en la lista de deuda.
#   2. La lista de deuda no puede crecer respecto a la rama destino.
#   3. Un PR que cambia Terraform debe resolver al menos "reduccion_minima_por_pr" hallazgos.
#   4. Lo que ya se resolvió debe salir de la lista (así la deuda registrada es la real).
package checkov.deuda

import rego.v1

permitidos := {x | some x in input.deuda.permitidos[input.entorno]}

actuales := {x | some x in input.fallas}

base := {x | some x in input.deuda_base.permitidos[input.entorno]}

hay_base if input.deuda_base != null

minimo := min({input.deuda.reduccion_minima_por_pr, count(base)})

deny contains msg if {
	some hallazgo in actuales
	not hallazgo in permitidos
	msg := sprintf("Hallazgo nuevo en %s: %s. Corrígelo o, si hay una razón técnica, agrega un checkov:skip con la razón.", [input.entorno, hallazgo])
}

deny contains msg if {
	hay_base
	nuevos := permitidos - base
	count(nuevos) > 0
	msg := sprintf("La deuda de %s no puede crecer: se agregaron %v a checkov-deuda.json.", [input.entorno, nuevos])
}

deny contains msg if {
	hay_base
	input.toco_terraform
	resueltos := count(base - permitidos)
	resueltos < minimo
	msg := sprintf("Este PR cambia Terraform y debe resolver al menos %d hallazgo(s) de la deuda de %s; resolvió %d.", [minimo, input.entorno, resueltos])
}

deny contains msg if {
	some hallazgo in permitidos
	not hallazgo in actuales
	msg := sprintf("%s ya no falla en %s: quítalo de checkov-deuda.json para que la deuda registrada sea la real.", [hallazgo, input.entorno])
}
