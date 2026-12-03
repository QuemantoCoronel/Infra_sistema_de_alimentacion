# Entorno de producción: es la configuración que se sustenta y la que debe coincidir con el diagrama.
# No queda encendido; el workflow "Producción" muestra el plan (lo que se crearía) sin desplegarlo.
# Uso: terraform plan -var-file=prod.tfvars

entorno    = "prod"
prefijo    = "nutriperu"
aws_region = "sa-east-1"

# Worker en Elastic Beanstalk: Auto Scaling de 1 a 7 EC2 t3.small en sa-east-1a y sa-east-1b (diagrama).
# 7 EC2 x 3 planes a la vez = 21, cubre la concurrencia de la etapa 2 (20, RNF 12).
worker_min_instancias   = 1
worker_max_instancias   = 7
worker_conexiones       = 3
beanstalk_instance_type = "t3.small"

# RNF 11: pasadas las 1000 solicitudes por segundo la API responde 429
lambda_concurrencia_reservada = 100
api_limite_rps                = 1000
api_rafaga                    = 2000

# Dominio de producción. Route 53 queda "pendiente: sin dominio" en el diagrama: el código crea la zona,
# los certificados (TLS 1.2) y los registros web y api, pero el apply solo termina cuando el dominio
# esté comprado y delegado a los servidores de nombres que muestra la salida servidores_dns.
dominio            = "nutriperu-grupo1.com"
crear_zona_route53 = true

# Multirregión: etapa 4, PLANIFICADA en el diagrama; el código existe y se activa con true
habilitar_multiregion = false

# FinOps: costo estimado en etapa 1 cerca de 45 US$/mes (docs/costos.md)
presupuesto_mensual_usd = 60
