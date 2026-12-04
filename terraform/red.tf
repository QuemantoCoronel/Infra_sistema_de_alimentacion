# Las zonas se fijan por nombre para que coincidan con el diagrama (sa-east-1a y sa-east-1b)
# y para que el plan no cambie solo si AWS agrega una zona nueva en la región
data "aws_availability_zones" "disponibles" {
  state = "available"

  filter {
    name   = "zone-name"
    values = formatlist("${var.aws_region}%s", var.zonas_worker)
  }
}

locals {
  zonas_worker = data.aws_availability_zones.disponibles.names
}

resource "aws_vpc" "worker" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = "${local.nombre}-vpc-worker"
  }
}

resource "aws_default_security_group" "worker" {
  vpc_id = aws_vpc.worker.id
}

resource "aws_internet_gateway" "worker" {
  vpc_id = aws_vpc.worker.id

  tags = {
    Name = "${local.nombre}-igw-worker"
  }
}

resource "aws_subnet" "publica" {
  count                   = length(local.zonas_worker)
  vpc_id                  = aws_vpc.worker.id
  cidr_block              = cidrsubnet(var.vpc_cidr, 8, count.index + 1)
  availability_zone       = local.zonas_worker[count.index]
  map_public_ip_on_launch = false

  tags = {
    Name = "${local.nombre}-subred-publica-${local.zonas_worker[count.index]}"
  }
}

resource "aws_route_table" "publica" {
  vpc_id = aws_vpc.worker.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.worker.id
  }

  tags = {
    Name = "${local.nombre}-rutas-publicas"
  }
}

resource "aws_route_table_association" "publica" {
  count          = length(aws_subnet.publica)
  subnet_id      = aws_subnet.publica[count.index].id
  route_table_id = aws_route_table.publica.id
}

# Registro de tráfico rechazado en la VPC del worker (RNF 17: las acciones no permitidas quedan registradas)
resource "aws_cloudwatch_log_group" "flujo_vpc" {
  name              = "/aws/vpc/${local.nombre}-worker"
  retention_in_days = var.dias_retencion_logs
  kms_key_id        = aws_kms_key.principal.arn
  # checkov:skip=CKV_AWS_338:El RNF 19 fija 30 dias de retencion; guardar 1 año contradice el requerimiento y la minimizacion de datos de la Ley 29733 (los registros incluyen ids de usuario)
}

data "aws_iam_policy_document" "flujo_vpc_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["vpc-flow-logs.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.actual.account_id]
    }
  }
}

resource "aws_iam_role" "flujo_vpc" {
  name               = "${local.nombre}-flujo-vpc-role"
  assume_role_policy = data.aws_iam_policy_document.flujo_vpc_assume.json
}

data "aws_iam_policy_document" "flujo_vpc" {
  statement {
    sid       = "EscribirFlujoEnSuGrupo"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents", "logs:DescribeLogStreams"]
    resources = ["${aws_cloudwatch_log_group.flujo_vpc.arn}:*"]
  }
}

resource "aws_iam_role_policy" "flujo_vpc" {
  name   = "${local.nombre}-flujo-vpc"
  role   = aws_iam_role.flujo_vpc.id
  policy = data.aws_iam_policy_document.flujo_vpc.json
}

resource "aws_flow_log" "worker" {
  vpc_id          = aws_vpc.worker.id
  traffic_type    = "REJECT"
  log_destination = aws_cloudwatch_log_group.flujo_vpc.arn
  iam_role_arn    = aws_iam_role.flujo_vpc.arn
}
