# Llaves propias de KMS (CMK) para cifrar los datos de salud, los respaldos, los secretos y los registros.
# El informe dice que KMS protege la base de datos y los backups: con estas llaves el equipo controla
# quien puede usarlas, las rota cada año y puede desactivarlas si se compromete una credencial.
# Hay una llave en la región principal y otra en la secundaria (copia de AWS Backup y réplica de Global Tables).

locals {
  regiones_kms = {
    principal  = var.aws_region
    secundaria = var.aws_region_secundaria
  }
}

data "aws_iam_policy_document" "kms" {
  for_each = local.regiones_kms
  # checkov:skip=CKV_AWS_109:Es la politica de una llave KMS: el recurso "*" significa "esta misma llave" y la administracion queda solo en la cuenta duena (es la politica base que exige AWS para no perder el control de la llave)
  # checkov:skip=CKV_AWS_111:Es la politica de una llave KMS: el recurso "*" significa "esta misma llave"; el uso por servicios esta limitado con kms:ViaService, kms:CallerAccount y aws:SourceAccount
  # checkov:skip=CKV_AWS_356:Es la politica de una llave KMS: en una politica de llave el recurso solo puede ser "*" y se refiere a la propia llave

  # La cuenta administra la llave con políticas IAM (sin esto nadie podría cambiarla ni borrarla)
  statement {
    sid       = "AdministracionDeLaCuenta"
    actions   = ["kms:*"]
    resources = ["*"]

    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${data.aws_caller_identity.actual.account_id}:root"]
    }
  }

  # DynamoDB, Secrets Manager y AWS Backup usan la llave en nombre de quien los llama,
  # solo desde esta cuenta y solo a través de esos servicios (igual que las llaves administradas por AWS)
  statement {
    sid = "UsoAtravesDeServiciosDeDatos"
    actions = [
      "kms:Encrypt",
      "kms:Decrypt",
      "kms:ReEncrypt*",
      "kms:GenerateDataKey*",
      "kms:CreateGrant",
      "kms:DescribeKey",
    ]
    resources = ["*"]

    principals {
      type        = "AWS"
      identifiers = ["*"]
    }

    condition {
      test     = "StringEquals"
      variable = "kms:CallerAccount"
      values   = [data.aws_caller_identity.actual.account_id]
    }

    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values = [
        "dynamodb.${each.value}.amazonaws.com",
        "secretsmanager.${each.value}.amazonaws.com",
        "backup.${each.value}.amazonaws.com",
        "s3.${each.value}.amazonaws.com",
      ]
    }
  }

  # CloudWatch Logs cifra los grupos de logs de las Lambdas, la API y la VPC
  statement {
    sid = "CloudWatchLogs"
    actions = [
      "kms:Encrypt",
      "kms:Decrypt",
      "kms:ReEncrypt*",
      "kms:GenerateDataKey*",
      "kms:DescribeKey",
    ]
    resources = ["*"]

    principals {
      type        = "Service"
      identifiers = ["logs.${each.value}.amazonaws.com"]
    }

    condition {
      test     = "ArnLike"
      variable = "kms:EncryptionContext:aws:logs:arn"
      values   = ["arn:aws:logs:${each.value}:${data.aws_caller_identity.actual.account_id}:log-group:*"]
    }
  }

  # CloudWatch (alarmas) y EventBridge (fallos de Backup) publican en el tópico SNS cifrado con esta llave
  statement {
    sid       = "AlarmasPublicanEnSNS"
    actions   = ["kms:Decrypt", "kms:GenerateDataKey*"]
    resources = ["*"]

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

  # CloudFront (OAC) descifra los archivos de la web guardados en S3 con esta llave
  statement {
    sid       = "CloudFrontLeeLaWeb"
    actions   = ["kms:Decrypt"]
    resources = ["*"]

    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }

    condition {
      test     = "StringLike"
      variable = "aws:SourceArn"
      values   = ["arn:aws:cloudfront::${data.aws_caller_identity.actual.account_id}:distribution/*"]
    }
  }

  # CloudTrail cifra los archivos de auditoría que deja en S3
  statement {
    sid       = "CloudTrailCifraAuditoria"
    actions   = ["kms:GenerateDataKey*", "kms:DescribeKey"]
    resources = ["*"]

    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }

    condition {
      test     = "StringLike"
      variable = "kms:EncryptionContext:aws:cloudtrail:arn"
      values   = ["arn:aws:cloudtrail:*:${data.aws_caller_identity.actual.account_id}:trail/*"]
    }
  }
}

resource "aws_kms_key" "principal" {
  description             = "Llave de ${local.nombre} para datos de salud, respaldos, secretos y registros"
  deletion_window_in_days = 7
  enable_key_rotation     = true
  policy                  = data.aws_iam_policy_document.kms["principal"].json
}

resource "aws_kms_alias" "principal" {
  name          = "alias/${local.nombre}-datos"
  target_key_id = aws_kms_key.principal.key_id
}

resource "aws_kms_key" "secundaria" {
  provider                = aws.secundaria
  description             = "Llave de ${local.nombre} para la copia de respaldos y la réplica en la región secundaria"
  deletion_window_in_days = 7
  enable_key_rotation     = true
  policy                  = data.aws_iam_policy_document.kms["secundaria"].json
}

resource "aws_kms_alias" "secundaria" {
  provider      = aws.secundaria
  name          = "alias/${local.nombre}-datos"
  target_key_id = aws_kms_key.secundaria.key_id
}
