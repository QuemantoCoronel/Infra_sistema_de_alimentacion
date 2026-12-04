# Costo mensual estimado

Estimación de la configuración de **producción** (`terraform/prod.tfvars`) en la **etapa 1** (lanzamiento: 50 usuarios a la vez en el pico, unos 100 al día), región São Paulo (`sa-east-1`).

Los precios salen de la lista pública de precios de AWS (Price List API, consultada el 28/11/2026). No incluyen impuestos ni descuentos. El uso supuesto es el mismo que está en `terraform/infracost-usage.yml`.

## Resumen

| | US$ al mes |
|---|---|
| Producción, etapa 1, con 1 EC2 del worker todo el mes | **≈ 45,50** |
| Cada EC2 adicional del worker que Auto Scaling encienda (por hora) | 0,0386 |
| Desarrollo, mientras está desplegado (por hora) | ≈ 0,057 |
| Desarrollo, una prueba de 3 horas y luego destroy | ≈ 0,17 |

Casi todo el costo es fijo: la EC2 del worker y el WAF suman cerca del 80 %. Lo que depende de la cantidad de usuarios (Lambda, API Gateway, DynamoDB, SQS, SES) cuesta centavos en esta etapa y en buena parte entra en la capa gratuita.

## Detalle de producción (etapa 1)

| Servicio | Qué se cobra | Cálculo | US$/mes |
|---|---|---|---|
| EC2 (worker Beanstalk) | 1 t3.small encendida todo el mes | 730 h × 0,0336 | 24,53 |
| EBS | Disco gp3 de 8 GB de la EC2 | 8 GB × 0,152 | 1,22 |
| IPv4 pública | La EC2 del worker tiene IP pública (no hay NAT) | 730 h × 0,005 | 3,65 |
| WAF | 1 web ACL + 4 reglas + 200 000 solicitudes | 5 + 4 × 1 + 0,2 M × 0,60 | 9,12 |
| KMS | 2 llaves propias (São Paulo y us-east-1) + solicitudes | 2 × 1 + 0,09 | 2,09 |
| Secrets Manager | 1 secreto | 0,40 | 0,40 |
| Route 53 | Zona del dominio + chequeo de salud HTTPS + consultas | 0,50 + 1,50 + 0,04 | 2,04 |
| CloudWatch | ~1 GB de registros al mes (las 9 alarmas entran en la capa gratuita) | 1 GB × 0,90 + almacenamiento | 0,94 |
| DynamoDB | Lecturas, escrituras y PITR (almacenamiento < 25 GB gratis) | 0,02 + 0,02 + 0,30 | 0,34 |
| CloudFront | 2 GB y 100 000 solicitudes HTTPS en Sudamérica | 0,22 + 0,22 | 0,44 |
| SES | ~3000 correos de planes | 3 × 0,10 | 0,30 |
| API Gateway (HTTP) | 60 000 solicitudes | 0,06 M × 1,59 | 0,10 |
| Lambda | 60 000 invocaciones de 300 ms con 256 MB | solicitudes + GB-s | 0,09 |
| AWS Backup | Copia diaria de 7 días y su copia en us-east-1 | almacenamiento mínimo | 0,10 |
| S3 y CloudTrail | Web, versiones del worker y auditoría (el primer trail es gratis) | almacenamiento mínimo | 0,05 |
| SQS, EventBridge Pipes, SNS, Cognito, X-Ray, Budgets | Dentro de la capa gratuita en esta etapa | | 0,00 |
| **Total** | | | **≈ 45,51** |

## Lo que Infracost no ve

Infracost lee el código de Terraform. Las EC2 del worker no están en el código como `aws_instance`: las crea Elastic Beanstalk por debajo con CloudFormation. Por eso el comentario de Infracost en los PR **no incluye** la EC2, el disco ni la IP pública (≈ 29,40 US$/mes); este documento los suma a mano. Lo mismo pasa con los precios negociados o los descuentos, que Infracost no conoce.

## Cómo crece con las etapas

- **Escalado del worker:** Auto Scaling enciende hasta 7 EC2 cuando la CPU pasa de 60 %. Cada EC2 extra cuesta 0,0386 US$/h (EC2 + IP). Si en las horas pico (2 h al día) se encienden 2 EC2 más, son ≈ 4,60 US$/mes adicionales.
- **Uso:** en la etapa 2 (10 veces más usuarios) lo que depende del uso pasa de ≈ 2,40 a ≈ 24 US$/mes (sin contar la capa gratuita); el costo fijo casi no cambia.
- **Etapa 4 (multirregión):** cada región extra repite la parte fija (worker, WAF regional si se agrega, llaves) y suma la réplica de DynamoDB (escrituras replicadas a 0,9375 US$ por millón).

## Control del gasto (FinOps)

1. **Informar:** todos los recursos llevan las etiquetas `Proyecto`, `Entorno`, `Equipo`, `CentroCosto` y `Gestionado`. Activando la etiqueta `Entorno` en Billing se ve el gasto de dev y de prod por separado (`presupuesto_por_etiqueta = true`).
2. **Estimar antes de desplegar:** cada PR corre Infracost (`.github/workflows/revision-pr.yml`) y comenta cuánto cambia el costo mensual frente a la rama destino.
3. **Operar:** `terraform/costos.tf` crea un presupuesto mensual por entorno (15 US$ en dev, 60 US$ en prod) que avisa por correo al **60 %** y al **80 %** del gasto real y al **100 %** del gasto pronosticado.
4. **Optimizar:** dev tiene menos capacidad (1 a 2 EC2, 20 ejecuciones por Lambda, 50 solicitudes por segundo) y se destruye al terminar cada prueba; los registros se guardan 30 días; las versiones viejas en S3 se borran a los 30 días.

Opciones de ahorro que no se aplicaron porque cambian la arquitectura del diagrama o comprometen el gasto por un año: un Savings Plan de 1 año para la EC2 del worker (≈ 30 % menos) o pasar a instancias Graviton (t4g), que habría que probar con el optimizador PuLP.
