# Desarrollo: límites bajos para las pruebas.
# Uso: terraform plan -var-file=dev.tfvars

entorno    = "dev"
prefijo    = "lab09"
aws_region = "sa-east-1"

worker_min_instancias   = 1
worker_max_instancias   = 2
worker_conexiones       = 2
beanstalk_instance_type = "t3.small"

lambda_concurrencia_reservada = 20
api_limite_rps                = 50
api_rafaga                    = 100

# Se usa la URL de CloudFront.
dominio            = ""
crear_zona_route53 = false

habilitar_multiregion = false

presupuesto_mensual_usd = 15
