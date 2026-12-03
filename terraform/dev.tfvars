# Entorno de desarrollo: misma arquitectura que producción, con menos capacidad y sin dominio.
# Se despliega desde la rama development y se destruye al terminar cada prueba.
# Uso: terraform plan -var-file=dev.tfvars

entorno    = "dev"
prefijo    = "lab09"
aws_region = "sa-east-1"

# Worker en Elastic Beanstalk: 1 a 2 EC2 (en producción 1 a 7, como el diagrama)
worker_min_instancias   = 1
worker_max_instancias   = 2
worker_conexiones       = 2
beanstalk_instance_type = "t3.small"

# Capacidad de la API: límites más bajos para que una prueba no dispare el costo
lambda_concurrencia_reservada = 20
api_limite_rps                = 50
api_rafaga                    = 100

# Sin dominio propio: CloudFront usa el certificado de *.cloudfront.net
dominio            = ""
crear_zona_route53 = false

# Multirregión (etapa 4) apagada, igual que en producción
habilitar_multiregion = false

# FinOps: avisos al 60 % y 80 % del gasto real y al 100 % del pronóstico
presupuesto_mensual_usd = 15
