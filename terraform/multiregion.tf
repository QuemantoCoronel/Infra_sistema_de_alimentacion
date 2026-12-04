# Despliegue multirregión en la región secundaria (us-east-1) consumiendo las réplicas de DynamoDB Global Tables
# (Se activa únicamente cuando var.habilitar_multiregion = true)
locals {
  funciones_secundarias = var.habilitar_multiregion ? {
    salud          = { handler = "salud.handler", timeout = 5, ruta = "GET /salud", protegida = false }
    obtener-plan   = { handler = "obtener_plan.handler", timeout = 10, ruta = "GET /planes/{id}", protegida = true }
    guardar-perfil = { handler = "guardar_perfil.handler", timeout = 10, ruta = "PUT /perfil", protegida = true }
    obtener-perfil = { handler = "obtener_perfil.handler", timeout = 10, ruta = "GET /perfil", protegida = true }
    historial      = { handler = "historial.handler", timeout = 10, ruta = "GET /historial", protegida = true }
    borrar-datos   = { handler = "borrar_datos.handler", timeout = 15, ruta = "DELETE /datos", protegida = true }
  } : {}
}

resource "aws_cloudwatch_log_group" "lambda_secundaria" {
  provider          = aws.secundaria
  for_each          = local.funciones_secundarias
  name              = "/aws/lambda/${local.nombre}-${each.key}"
  retention_in_days = var.dias_retencion_logs
  kms_key_id        = aws_kms_key.secundaria.arn
  # checkov:skip=CKV_AWS_338:El RNF 19 fija 30 dias de retencion; guardar 1 año contradice el requerimiento y la minimizacion de datos de la Ley 29733 (los registros incluyen ids de usuario)
}

resource "aws_lambda_function" "funcion_secundaria" {
  provider = aws.secundaria
  for_each = local.funciones_secundarias

  # checkov:skip=CKV_AWS_117:Las Lambdas solo llaman a APIs regionales de AWS (DynamoDB, SQS, SES, Secrets Manager) por HTTPS firmado; no hay recursos privados que alcanzar y meterlas en la VPC obligaria a agregar NAT o endpoints sin reducir la superficie de ataque. El diagrama las deja fuera de la VPC
  # checkov:skip=CKV_AWS_116:Las rutas de la API invocan la Lambda de forma sincrona y el error vuelve al usuario, donde una DLQ nunca recibe nada; la unica invocacion asincrona (enviar-correo) ya manda sus fallos a correos-dlq con destination on_failure
  # checkov:skip=CKV_AWS_173:Las variables de entorno solo guardan nombres de tablas, colas y el ARN del secreto (ningun secreto, RNF 16); Lambda ya las cifra en reposo con su llave de servicio
  function_name = "${local.nombre}-${each.key}"
  role          = aws_iam_role.lambda[each.key].arn

  # Tope de ejecuciones a la vez: protege la cuota de la cuenta y el costo si alguien abusa de una ruta
  reserved_concurrent_executions = var.lambda_concurrencia_reservada
  runtime                        = "python3.11"
  handler                        = each.value.handler
  timeout                        = each.value.timeout
  memory_size                    = 256
  filename                       = data.archive_file.lambdas.output_path
  source_code_hash               = data.archive_file.lambdas.output_base64sha256

  tracing_config {
    mode = "Active"
  }
  environment {
    variables = {
      TABLA_PLANES   = aws_dynamodb_table.planes.name
      TABLA_PERFILES = aws_dynamodb_table.perfiles.name
      CORS_ORIGIN    = local.cors_origen_principal
    }
  }

  depends_on = [
    aws_cloudwatch_log_group.lambda_secundaria,
    aws_iam_role_policy.lambda,
    aws_dynamodb_table.planes,
    aws_dynamodb_table.perfiles,
  ]
}

resource "aws_apigatewayv2_api" "http_secundaria" {
  provider      = aws.secundaria
  count         = var.habilitar_multiregion ? 1 : 0
  name          = "${local.nombre}-api-dr"
  protocol_type = "HTTP"

  cors_configuration {
    allow_origins = local.cors_origenes
    allow_methods = ["GET", "POST", "PUT", "DELETE", "OPTIONS"]
    allow_headers = ["Content-Type", "Authorization"]
    max_age       = 3600
  }
}

resource "aws_apigatewayv2_stage" "default_secundaria" {
  provider    = aws.secundaria
  count       = var.habilitar_multiregion ? 1 : 0
  api_id      = aws_apigatewayv2_api.http_secundaria[0].id
  name        = "$default"
  auto_deploy = true

  default_route_settings {
    throttling_rate_limit  = var.api_limite_rps
    throttling_burst_limit = var.api_rafaga
  }
}

resource "aws_apigatewayv2_authorizer" "cognito_secundaria" {
  provider         = aws.secundaria
  count            = var.habilitar_multiregion ? 1 : 0
  api_id           = aws_apigatewayv2_api.http_secundaria[0].id
  name             = "cognito"
  authorizer_type  = "JWT"
  identity_sources = ["$request.header.Authorization"]

  jwt_configuration {
    audience = [aws_cognito_user_pool_client.web.id]
    issuer   = "https://cognito-idp.${var.aws_region}.amazonaws.com/${aws_cognito_user_pool.usuarios.id}"
  }
}

resource "aws_apigatewayv2_integration" "lambda_secundaria" {
  provider               = aws.secundaria
  for_each               = local.funciones_secundarias
  api_id                 = aws_apigatewayv2_api.http_secundaria[0].id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.funcion_secundaria[each.key].invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "ruta_secundaria" {
  provider = aws.secundaria
  for_each = local.funciones_secundarias
  # checkov:skip=CKV_AWS_309:Solo GET /salud queda sin JWT: el chequeo de salud de Route 53 no puede enviar un token y la ruta no devuelve datos de usuarios
  api_id             = aws_apigatewayv2_api.http_secundaria[0].id
  route_key          = each.value.ruta
  target             = "integrations/${aws_apigatewayv2_integration.lambda_secundaria[each.key].id}"
  authorization_type = each.value.protegida ? "JWT" : "NONE"
  authorizer_id      = each.value.protegida ? aws_apigatewayv2_authorizer.cognito_secundaria[0].id : null
}

resource "aws_lambda_permission" "api_secundaria" {
  provider      = aws.secundaria
  for_each      = local.funciones_secundarias
  statement_id  = "PermitirApiGatewaySecundaria"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.funcion_secundaria[each.key].function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.http_secundaria[0].execution_arn}/*/*"
}
