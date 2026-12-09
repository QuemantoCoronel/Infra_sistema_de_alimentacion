locals {
  correo_presupuesto = var.correo_alertas != "" ? var.correo_alertas : var.correo_remitente
}

resource "aws_budgets_budget" "mensual" {
  name         = "${local.nombre}-presupuesto-mensual"
  budget_type  = "COST"
  limit_amount = tostring(var.presupuesto_mensual_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  # Requiere activar la etiqueta Entorno en Billing.
  dynamic "cost_filter" {
    for_each = var.presupuesto_por_etiqueta ? [1] : []
    content {
      name   = "TagKeyValue"
      values = ["user:Entorno$${var.entorno}"]
    }
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 60
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [local.correo_presupuesto]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [local.correo_presupuesto]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = [local.correo_presupuesto]
  }
}
