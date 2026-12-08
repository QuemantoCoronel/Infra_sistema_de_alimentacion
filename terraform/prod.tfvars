# Uso: terraform plan -var-file=prod.tfvars

entorno    = "prod"
prefijo    = "nutriperu"
aws_region = "sa-east-1"

# Capacidad prevista para la etapa 2.
worker_min_instancias   = 1
worker_max_instancias   = 7
worker_conexiones       = 3
beanstalk_instance_type = "t3.small"

# RNF 11: límite de 1000 solicitudes por segundo.
lambda_concurrencia_reservada = 100
api_limite_rps                = 1000
api_rafaga                    = 2000

# Dominio propio para la web y la API.
dominio            = "nutriperu-g1.click"
crear_zona_route53 = true

# Etapa 4: multirregión aún desactivada.
habilitar_multiregion = false

# Estimación de costos en docs/costos.md.
presupuesto_mensual_usd = 60
