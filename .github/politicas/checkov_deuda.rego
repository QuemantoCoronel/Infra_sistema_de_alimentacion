# La entrada la prepara .github/scripts/revisar-checkov.sh.
# La deuda permitida está en terraform/checkov-deuda.json.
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
