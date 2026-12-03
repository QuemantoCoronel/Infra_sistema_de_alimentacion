locals {
  cors_origen_principal = var.dominio != "" ? "https://${var.dominio}" : "https://${aws_cloudfront_distribution.web.domain_name}"
  cors_origenes = compact([
    "https://${aws_cloudfront_distribution.web.domain_name}",
    var.dominio != "" ? "https://${var.dominio}" : "",
  ])
}

# API HTTP que recibe las solicitudes de la aplicación web (CORS restringido a CloudFront y dominio propio)
resource "aws_apigatewayv2_api" "http" {
  name          = "${local.nombre}-api"
  protocol_type = "HTTP"

  cors_configuration {
    allow_origins = local.cors_origenes
    allow_methods = ["GET", "POST", "PUT", "DELETE", "OPTIONS"]
    allow_headers = ["Content-Type", "Authorization"]
    max_age       = 3600
  }
}

# Registro de cada acceso a la API (RNF 13: toda solicitud sin token válido se rechaza con 401 y queda registrada)
resource "aws_cloudwatch_log_group" "api_accesos" {
  name              = "/aws/apigateway/${local.nombre}-api"
  retention_in_days = var.dias_retencion_logs
  kms_key_id        = aws_kms_key.principal.arn
  # checkov:skip=CKV_AWS_338:El RNF 19 fija 30 dias de retencion; guardar 1 año contradice el requerimiento y la minimizacion de datos de la Ley 29733 (los registros incluyen ids de usuario)
}

resource "aws_apigatewayv2_stage" "default" {
  api_id      = aws_apigatewayv2_api.http.id
  name        = "$default"
  auto_deploy = true

  # RNF 11: pasado el límite la API responde 429 y la web reintenta después de unos segundos
  default_route_settings {
    throttling_rate_limit  = var.api_limite_rps
    throttling_burst_limit = var.api_rafaga
  }

  access_log_settings {
    destination_arn = aws_cloudwatch_log_group.api_accesos.arn
    format = jsonencode({
      requestId     = "$context.requestId"
      ip            = "$context.identity.sourceIp"
      hora          = "$context.requestTime"
      ruta          = "$context.routeKey"
      estado        = "$context.status"
      latencia      = "$context.responseLatency"
      usuario       = "$context.authorizer.claims.sub"
      errorAutoriza = "$context.authorizer.error"
    })
  }
}

resource "aws_apigatewayv2_authorizer" "cognito" {
  api_id           = aws_apigatewayv2_api.http.id
  name             = "cognito"
  authorizer_type  = "JWT"
  identity_sources = ["$request.header.Authorization"]

  jwt_configuration {
    audience = [aws_cognito_user_pool_client.web.id]
    issuer   = "https://cognito-idp.${var.aws_region}.amazonaws.com/${aws_cognito_user_pool.usuarios.id}"
  }
}

locals {
  rutas = {
    salud          = { ruta = "GET /salud", protegida = false }
    crear-plan     = { ruta = "POST /planes", protegida = true }
    obtener-plan   = { ruta = "GET /planes/{id}", protegida = true }
    guardar-perfil = { ruta = "PUT /perfil", protegida = true }
    obtener-perfil = { ruta = "GET /perfil", protegida = true }
    historial      = { ruta = "GET /historial", protegida = true }
    borrar-datos   = { ruta = "DELETE /datos", protegida = true }
  }
}

resource "aws_apigatewayv2_integration" "lambda" {
  for_each               = local.rutas
  api_id                 = aws_apigatewayv2_api.http.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.funcion[each.key].invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "ruta" {
  for_each = local.rutas
  # checkov:skip=CKV_AWS_309:Solo GET /salud queda sin JWT: el chequeo de salud de Route 53 no puede enviar un token y la ruta no devuelve datos de usuarios
  api_id             = aws_apigatewayv2_api.http.id
  route_key          = each.value.ruta
  target             = "integrations/${aws_apigatewayv2_integration.lambda[each.key].id}"
  authorization_type = each.value.protegida ? "JWT" : "NONE"
  authorizer_id      = each.value.protegida ? aws_apigatewayv2_authorizer.cognito.id : null
}

resource "aws_lambda_permission" "api" {
  for_each      = local.rutas
  statement_id  = "PermitirApiGateway"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.funcion[each.key].function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.http.execution_arn}/*/*"
}
