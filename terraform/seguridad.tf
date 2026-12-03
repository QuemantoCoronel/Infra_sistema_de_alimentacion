# 1. AWS Secrets Manager: almacena secretos de aplicación y claves de API (ej. Gemini LLM)
resource "aws_secretsmanager_secret" "app" {
  name                    = "${local.nombre}-secretos-app"
  description             = "Secretos de configuracion e integracion LLM para NutriPeru"
  recovery_window_in_days = 0
  kms_key_id              = aws_kms_key.principal.arn
}

resource "aws_secretsmanager_secret_version" "app" {
  secret_id = aws_secretsmanager_secret.app.id
  secret_string = jsonencode({
    servicio         = "nutriperu"
    entorno          = var.entorno
    correo_remitente = var.correo_remitente
  })
}

# 2. AWS Backup: respaldos automatizados para las tablas de DynamoDB (planes y perfiles)
resource "aws_backup_vault" "principal" {
  name          = "${local.nombre}-backup-vault"
  kms_key_arn   = aws_kms_key.principal.arn
  force_destroy = true
}

resource "aws_backup_vault" "secundaria" {
  provider      = aws.secundaria
  name          = "${local.nombre}-backup-vault-secundaria"
  kms_key_arn   = aws_kms_key.secundaria.arn
  force_destroy = true
}

resource "aws_backup_region_settings" "principal" {
  resource_type_opt_in_preference = {
    "DynamoDB" = true
  }

  resource_type_management_preference = {
    "DynamoDB" = true
  }
}

resource "aws_backup_plan" "dynamodb" {
  name = "${local.nombre}-backup-plan"

  rule {
    rule_name         = "respaldo-diario-dynamodb"
    target_vault_name = aws_backup_vault.principal.name
    schedule          = "cron(0 5 * * ? *)"

    lifecycle {
      delete_after = 7
    }

    copy_action {
      destination_vault_arn = aws_backup_vault.secundaria.arn

      lifecycle {
        delete_after = 7
      }
    }
  }

  depends_on = [aws_backup_region_settings.principal]
}

data "aws_iam_policy_document" "backup_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["backup.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "backup" {
  name               = "${local.nombre}-backup-role"
  assume_role_policy = data.aws_iam_policy_document.backup_assume.json
}

resource "aws_iam_role_policy_attachment" "backup_service" {
  role       = aws_iam_role.backup.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForBackup"
}

resource "aws_iam_role_policy_attachment" "backup_restore" {
  role       = aws_iam_role.backup.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForRestores"
}

resource "aws_backup_selection" "tablas" {
  name         = "${local.nombre}-backup-tablas"
  iam_role_arn = aws_iam_role.backup.arn
  plan_id      = aws_backup_plan.dynamodb.id

  resources = [
    aws_dynamodb_table.planes.arn,
    aws_dynamodb_table.perfiles.arn,
  ]
}

# 3. AWS CloudTrail: auditoría de llamadas a la API de AWS en un bucket S3 dedicado
resource "aws_s3_bucket" "cloudtrail" {
  bucket        = "${local.nombre}-cloudtrail-${data.aws_caller_identity.actual.account_id}"
  force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "cloudtrail" {
  bucket                  = aws_s3_bucket.cloudtrail.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "cloudtrail" {
  bucket = aws_s3_bucket.cloudtrail.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "cloudtrail" {
  bucket = aws_s3_bucket.cloudtrail.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.principal.arn
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "cloudtrail" {
  bucket = aws_s3_bucket.cloudtrail.id

  rule {
    id     = "limpiar-versiones-viejas"
    status = "Enabled"

    filter {}

    # La auditoría se guarda 90 días, lo mismo que el historial de eventos de la consola
    expiration {
      days = 90
    }

    noncurrent_version_expiration {
      noncurrent_days = 30
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  depends_on = [aws_s3_bucket_versioning.cloudtrail]
}

data "aws_iam_policy_document" "cloudtrail_bucket" {
  statement {
    sid       = "AWSCloudTrailAclCheck"
    actions   = ["s3:GetBucketAcl"]
    resources = [aws_s3_bucket.cloudtrail.arn]

    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
  }

  statement {
    sid       = "AWSCloudTrailWrite"
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.cloudtrail.arn}/AWSLogs/${data.aws_caller_identity.actual.account_id}/*"]

    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "s3:x-amz-acl"
      values   = ["bucket-owner-full-control"]
    }
  }
}

resource "aws_s3_bucket_policy" "cloudtrail" {
  bucket = aws_s3_bucket.cloudtrail.id
  policy = data.aws_iam_policy_document.cloudtrail_bucket.json
}

# La auditoría también llega a CloudWatch Logs (RNF 19: todos los registros en un monitoreo central)
resource "aws_cloudwatch_log_group" "cloudtrail" {
  name              = "/aws/cloudtrail/${local.nombre}"
  retention_in_days = var.dias_retencion_logs
  kms_key_id        = aws_kms_key.principal.arn
  # checkov:skip=CKV_AWS_338:El RNF 19 fija 30 dias de retencion en el monitoreo central; la auditoria completa se guarda 90 dias en S3
}

data "aws_iam_policy_document" "cloudtrail_logs_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.actual.account_id]
    }
  }
}

resource "aws_iam_role" "cloudtrail_logs" {
  name               = "${local.nombre}-cloudtrail-logs-role"
  assume_role_policy = data.aws_iam_policy_document.cloudtrail_logs_assume.json
}

data "aws_iam_policy_document" "cloudtrail_logs" {
  statement {
    sid       = "EscribirAuditoriaEnSuGrupo"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.cloudtrail.arn}:*"]
  }
}

resource "aws_iam_role_policy" "cloudtrail_logs" {
  name   = "${local.nombre}-cloudtrail-logs"
  role   = aws_iam_role.cloudtrail_logs.id
  policy = data.aws_iam_policy_document.cloudtrail_logs.json
}

resource "aws_cloudtrail" "auditoria" {
  name                          = "${local.nombre}-trail"
  s3_bucket_name                = aws_s3_bucket.cloudtrail.id
  include_global_service_events = true
  is_multi_region_trail         = true
  enable_logging                = true
  enable_log_file_validation    = true
  kms_key_id                    = aws_kms_key.principal.arn
  cloud_watch_logs_group_arn    = "${aws_cloudwatch_log_group.cloudtrail.arn}:*"
  cloud_watch_logs_role_arn     = aws_iam_role.cloudtrail_logs.arn

  depends_on = [aws_s3_bucket_policy.cloudtrail, aws_iam_role_policy.cloudtrail_logs]
}

