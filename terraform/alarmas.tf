# Tópico SNS para centralizar las alertas operativas de la infraestructura
resource "aws_sns_topic" "alarmas" {
  name              = "${local.nombre}-alarmas"
  kms_master_key_id = aws_kms_key.principal.arn
}

# Quién puede publicar en el tópico: la cuenta, CloudWatch (alarmas) y EventBridge (fallos de AWS Backup)
data "aws_iam_policy_document" "alarmas" {
  statement {
    sid       = "PublicarDesdeLaCuenta"
    actions   = ["sns:Publish", "sns:Subscribe", "sns:GetTopicAttributes", "sns:SetTopicAttributes", "sns:ListSubscriptionsByTopic"]
    resources = [aws_sns_topic.alarmas.arn]

    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${data.aws_caller_identity.actual.account_id}:root"]
    }
  }

  statement {
    sid       = "PublicarDesdeCloudWatchYEventBridge"
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.alarmas.arn]

    principals {
      type        = "Service"
      identifiers = ["cloudwatch.amazonaws.com", "events.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.actual.account_id]
    }
  }
}

resource "aws_sns_topic_policy" "alarmas" {
  arn    = aws_sns_topic.alarmas.arn
  policy = data.aws_iam_policy_document.alarmas.json
}

resource "aws_sns_topic_subscription" "correo_alertas" {
  count     = var.correo_alertas != "" ? 1 : 0
  topic_arn = aws_sns_topic.alarmas.arn
  protocol  = "email"
  endpoint  = var.correo_alertas
}

# Alarma 1: Mensajes acumulados en la cola de errores (DLQ)
resource "aws_cloudwatch_metric_alarm" "dlq_mensajes" {
  alarm_name          = "${local.nombre}-dlq-mensajes-visibles"
  alarm_description   = "Alerta cuando una solicitud supera el maximo de intentos en el worker y cae en la DLQ"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "ApproximateNumberOfMessagesVisible"
  namespace           = "AWS/SQS"
  period              = 60
  statistic           = "Sum"
  threshold           = 1
  treat_missing_data  = "notBreaching"

  dimensions = {
    QueueName = aws_sqs_queue.solicitudes_dlq.name
  }

  alarm_actions = [aws_sns_topic.alarmas.arn]
  ok_actions    = [aws_sns_topic.alarmas.arn]
}

# Alarma 2: Retraso en el procesamiento de la cola SQS por parte del Worker en Elastic Beanstalk
resource "aws_cloudwatch_metric_alarm" "worker_cola_retraso" {
  alarm_name          = "${local.nombre}-worker-cola-retraso"
  alarm_description   = "Alerta cuando un pedido espera mas de 15 segundos en la cola del Worker Beanstalk"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "ApproximateAgeOfOldestMessage"
  namespace           = "AWS/SQS"
  period              = 60
  statistic           = "Maximum"
  threshold           = 15
  treat_missing_data  = "notBreaching"

  dimensions = {
    QueueName = aws_sqs_queue.solicitudes.name
  }

  alarm_actions = [aws_sns_topic.alarmas.arn]
  ok_actions    = [aws_sns_topic.alarmas.arn]
}

# Alarma 3: Errores 5xx en el API Gateway principal
resource "aws_cloudwatch_metric_alarm" "api_5xx" {
  alarm_name          = "${local.nombre}-api-errores-5xx"
  alarm_description   = "Alerta cuando la API HTTP devuelve errores de servidor 5xx"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "5xx"
  namespace           = "AWS/ApiGateway"
  period              = 60
  statistic           = "Sum"
  threshold           = 5
  treat_missing_data  = "notBreaching"

  dimensions = {
    ApiId = aws_apigatewayv2_api.http.id
  }

  alarm_actions = [aws_sns_topic.alarmas.arn]
  ok_actions    = [aws_sns_topic.alarmas.arn]
}

resource "aws_cloudwatch_metric_alarm" "api_latencia_p95" {
  alarm_name          = "${local.nombre}-api-latencia-p95"
  alarm_description   = "Alerta cuando el p95 de la latencia de la API supera 500 ms"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 3
  datapoints_to_alarm = 3
  metric_name         = "Latency"
  namespace           = "AWS/ApiGateway"
  period              = 60
  extended_statistic  = "p95"
  threshold           = 500
  treat_missing_data  = "notBreaching"

  dimensions = {
    ApiId = aws_apigatewayv2_api.http.id
  }

  alarm_actions = [aws_sns_topic.alarmas.arn]
  ok_actions    = [aws_sns_topic.alarmas.arn]
}

resource "aws_cloudwatch_metric_alarm" "api_errores_porcentaje" {
  alarm_name          = "${local.nombre}-api-errores-porcentaje"
  alarm_description   = "Alerta cuando mas del 1 % de las peticiones a la API terminan en error 5xx"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 3
  datapoints_to_alarm = 3
  threshold           = 1
  treat_missing_data  = "notBreaching"

  metric_query {
    id          = "porcentaje"
    expression  = "IF(total > 0, 100 * errores / total, 0)"
    label       = "Porcentaje de errores 5xx"
    return_data = true
  }

  metric_query {
    id = "errores"
    metric {
      metric_name = "5xx"
      namespace   = "AWS/ApiGateway"
      period      = 60
      stat        = "Sum"
      dimensions = {
        ApiId = aws_apigatewayv2_api.http.id
      }
    }
  }

  metric_query {
    id = "total"
    metric {
      metric_name = "Count"
      namespace   = "AWS/ApiGateway"
      period      = 60
      stat        = "Sum"
      dimensions = {
        ApiId = aws_apigatewayv2_api.http.id
      }
    }
  }

  alarm_actions = [aws_sns_topic.alarmas.arn]
  ok_actions    = [aws_sns_topic.alarmas.arn]
}

# Alarma 4: Errores en la Lambda de notificaciones por correo (SES)
resource "aws_cloudwatch_metric_alarm" "correo_errores" {
  alarm_name          = "${local.nombre}-correo-ses-errores"
  alarm_description   = "Alerta cuando falla la función Lambda de envío de correos con SES"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "Errors"
  namespace           = "AWS/Lambda"
  period              = 60
  statistic           = "Sum"
  threshold           = 1
  treat_missing_data  = "notBreaching"

  dimensions = {
    FunctionName = aws_lambda_function.funcion["enviar-correo"].function_name
  }

  alarm_actions = [aws_sns_topic.alarmas.arn]
  ok_actions    = [aws_sns_topic.alarmas.arn]
}

resource "aws_cloudwatch_metric_alarm" "correos_dlq" {
  alarm_name          = "${local.nombre}-correos-dlq"
  alarm_description   = "Alerta cuando un correo falla despues de los reintentos y queda en la cola de errores"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "ApproximateNumberOfMessagesVisible"
  namespace           = "AWS/SQS"
  period              = 60
  statistic           = "Sum"
  threshold           = 1
  treat_missing_data  = "notBreaching"

  dimensions = {
    QueueName = aws_sqs_queue.correos_dlq.name
  }

  alarm_actions = [aws_sns_topic.alarmas.arn]
  ok_actions    = [aws_sns_topic.alarmas.arn]
}

# RNF 15: más de 50 respuestas 4xx (401/403 de tokens inválidos o accesos negados) en 5 minutos
resource "aws_cloudwatch_metric_alarm" "api_4xx" {
  alarm_name          = "${local.nombre}-api-rechazos-4xx"
  alarm_description   = "Alerta cuando la API rechaza mas de 50 solicitudes (401/403) en 5 minutos"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "4xx"
  namespace           = "AWS/ApiGateway"
  period              = 300
  statistic           = "Sum"
  threshold           = 50
  treat_missing_data  = "notBreaching"

  dimensions = {
    ApiId = aws_apigatewayv2_api.http.id
  }

  alarm_actions = [aws_sns_topic.alarmas.arn]
  ok_actions    = [aws_sns_topic.alarmas.arn]
}

# RNF 4: si falla una copia de AWS Backup (o su copia a la otra región) se avisa al equipo en minutos
resource "aws_cloudwatch_event_rule" "backup_fallido" {
  name        = "${local.nombre}-backup-fallido"
  description = "Avisa por SNS cuando un respaldo o su copia a la region secundaria falla"

  event_pattern = jsonencode({
    source      = ["aws.backup"]
    detail-type = ["Backup Job State Change", "Copy Job State Change"]
    detail = {
      state = ["FAILED", "ABORTED", "EXPIRED"]
    }
  })
}

resource "aws_cloudwatch_event_target" "backup_fallido" {
  rule      = aws_cloudwatch_event_rule.backup_fallido.name
  target_id = "AvisarEquipoSNS"
  arn       = aws_sns_topic.alarmas.arn
}

locals {
  asg_worker = var.habilitar_beanstalk ? try(aws_elastic_beanstalk_environment.env[0].autoscaling_groups[0], "") : ""
}

resource "aws_cloudwatch_dashboard" "principal" {
  dashboard_name = "${local.nombre}-panel"

  dashboard_body = jsonencode({
    widgets = concat([
      {
        type = "metric", x = 0, y = 0, width = 12, height = 6
        properties = {
          title  = "API: solicitudes y errores"
          region = var.aws_region
          stat   = "Sum"
          period = 60
          view   = "timeSeries"
          metrics = [
            ["AWS/ApiGateway", "Count", "ApiId", aws_apigatewayv2_api.http.id, { label = "Solicitudes" }],
            [".", "4xx", ".", ".", { label = "4xx" }],
            [".", "5xx", ".", ".", { label = "5xx" }]
          ]
        }
      },
      {
        type = "metric", x = 12, y = 0, width = 12, height = 6
        properties = {
          title  = "API: latencia p95 (meta < 500 ms)"
          region = var.aws_region
          stat   = "p95"
          period = 60
          view   = "timeSeries"
          metrics = [
            ["AWS/ApiGateway", "Latency", "ApiId", aws_apigatewayv2_api.http.id, { label = "p95" }]
          ]
          annotations = { horizontal = [{ value = 500, label = "Alarma" }] }
        }
      },
      {
        type = "metric", x = 0, y = 6, width = 12, height = 6
        properties = {
          title  = "Cola de planes (SQS)"
          region = var.aws_region
          stat   = "Maximum"
          period = 60
          view   = "timeSeries"
          metrics = [
            ["AWS/SQS", "ApproximateNumberOfMessagesVisible", "QueueName", aws_sqs_queue.solicitudes.name, { label = "Mensajes en cola" }],
            [".", "ApproximateAgeOfOldestMessage", ".", ".", { label = "Espera del más antiguo (s)", yAxis = "right" }],
            [".", "ApproximateNumberOfMessagesVisible", ".", aws_sqs_queue.solicitudes_dlq.name, { label = "DLQ" }]
          ]
        }
      },
      {
        type = "metric", x = 12, y = 6, width = 12, height = 6
        properties = {
          title  = "Lambdas: errores y duración"
          region = var.aws_region
          period = 60
          view   = "timeSeries"
          metrics = [
            ["AWS/Lambda", "Errors", "FunctionName", aws_lambda_function.funcion["crear-plan"].function_name, { stat = "Sum", label = "Errores POST /planes" }],
            [".", ".", ".", aws_lambda_function.funcion["enviar-correo"].function_name, { stat = "Sum", label = "Errores correo" }],
            [".", "Duration", ".", aws_lambda_function.funcion["crear-plan"].function_name, { stat = "p95", label = "Duración p95 POST /planes (ms)", yAxis = "right" }]
          ]
        }
      }
      ], local.asg_worker == "" ? [] : [
      {
        type = "metric", x = 0, y = 12, width = 24, height = 6
        properties = {
          title  = "Worker Beanstalk: CPU (escala sobre 60 %)"
          region = var.aws_region
          stat   = "Average"
          period = 60
          view   = "timeSeries"
          metrics = [
            ["AWS/EC2", "CPUUtilization", "AutoScalingGroupName", local.asg_worker, { label = "CPU promedio" }]
          ]
          annotations = { horizontal = [{ value = 60, label = "Escala" }] }
        }
      }
    ])
  })
}
