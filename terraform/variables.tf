variable "aws_region" {
  description = "Región principal de AWS (São Paulo)"
  type        = string
  default     = "sa-east-1"
}

variable "aws_region_secundaria" {
  description = "Región secundaria de AWS para replicación multirregión y contingencia"
  type        = string
  default     = "us-east-1"
}

variable "habilitar_multiregion" {
  description = "Habilita DynamoDB Global Tables y la API de respaldo en la región secundaria (apagado por defecto en dev)"
  type        = bool
  default     = false
}

variable "entorno" {
  description = "Nombre del entorno"
  type        = string
  default     = "dev"
}

variable "prefijo" {
  description = "Prefijo común para todos los recursos del proyecto"
  type        = string
  default     = "lab09"
}

variable "sqs_visibility_timeout" {
  description = "Tiempo de visibilidad en segundos de la cola SQS de solicitudes (5 minutos según el informe)"
  type        = number
  default     = 300
}

variable "sqs_max_receive_count" {
  description = "Número máximo de intentos en SQS antes de enviar a la cola de errores DLQ"
  type        = number
  default     = 5
}

variable "waf_rate_limit" {
  description = "Límite de peticiones por IP cada 5 minutos en AWS WAFv2 (10 000 según el informe)"
  type        = number
  default     = 10000
}

variable "correo_remitente" {
  description = "Correo real para verificar en Amazon SES y enviar los planes generados"
  type        = string
  default     = "quemantocoronelgamer@gmail.com"
}

variable "correo_alertas" {
  description = "Correo opcional para recibir notificaciones SNS de las alarmas de CloudWatch"
  type        = string
  default     = ""
}

variable "dominio" {
  description = "Dominio propio opcional en Route 53 (dejar vacío si no se tiene uno registrado)"
  type        = string
  default     = ""
}

variable "crear_zona_route53" {
  description = "Indica si Terraform debe crear la Hosted Zone en Route 53 cuando se define var.dominio"
  type        = bool
  default     = false
}

variable "habilitar_beanstalk" {
  description = "Habilita el despliegue del Worker (PuLP + K-Means) en AWS Elastic Beanstalk"
  type        = bool
  default     = true
}

variable "beanstalk_instance_type" {
  description = "Tipo de instancia EC2 para el Worker en AWS Elastic Beanstalk (2 vCPU para el optimizador)"
  type        = string
  default     = "t3.small"
}

variable "worker_min_instancias" {
  description = "Cantidad mínima de EC2 del worker en el grupo de Auto Scaling"
  type        = number
  default     = 1
}

variable "worker_max_instancias" {
  description = "Cantidad máxima de EC2 del worker en el grupo de Auto Scaling"
  type        = number
  default     = 7
}

variable "worker_conexiones" {
  description = "Planes que cada EC2 del worker procesa a la vez (daemon sqsd, HttpConnections)"
  type        = number
  default     = 2
}

variable "zonas_worker" {
  description = "Letras de las zonas de disponibilidad del worker (en el diagrama: sa-east-1a y sa-east-1b)"
  type        = list(string)
  default     = ["a", "b"]
}

variable "lambda_concurrencia_reservada" {
  description = "Ejecuciones simultáneas reservadas (y máximas) para cada Lambda de la API"
  type        = number
  default     = 20
}

variable "vpc_cidr" {
  description = "Rango de direcciones de la VPC del worker"
  type        = string
  default     = "10.20.0.0/16"
}

variable "dias_retencion_logs" {
  description = "Días que se guardan los registros en CloudWatch (RNF 19: 30 días)"
  type        = number
  default     = 30
}

variable "api_limite_rps" {
  description = "Solicitudes por segundo que acepta la API antes de responder 429 (RNF 11: 1000)"
  type        = number
  default     = 1000
}

variable "api_rafaga" {
  description = "Ráfaga máxima de solicitudes que acepta la API por encima del límite por segundo"
  type        = number
  default     = 2000
}

variable "presupuesto_mensual_usd" {
  description = "Presupuesto mensual del entorno en dólares; avisa al 60 % y 80 % del gasto real y al 100 % del pronóstico"
  type        = number
  default     = 15
}

variable "presupuesto_por_etiqueta" {
  description = "Si es true el presupuesto cuenta solo lo etiquetado con este entorno (requiere activar la etiqueta Entorno en Billing)"
  type        = bool
  default     = false
}

locals {
  nombre = "${var.prefijo}-${var.entorno}"

  # Etiquetas que llevan todos los recursos: permiten ver el costo por proyecto, entorno y equipo (FinOps)
  etiquetas = {
    Proyecto    = "sistema-recomendacion-alimenticia"
    Entorno     = var.entorno
    Equipo      = "grupo1-ic-upao"
    CentroCosto = "nutriperu-${var.entorno}"
    Gestionado  = "terraform"
  }
}
