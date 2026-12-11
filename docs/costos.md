# Costo mensual estimado

Estimación de la configuración de **producción** (`terraform/prod.tfvars`) en la **etapa 1** (lanzamiento: 50 usuarios a la vez en el pico, unos 100 al día), región São Paulo (`sa-east-1`).

El uso supuesto es el que está en `terraform/infracost-usage.yml`.

## Resumen

| | US$ al mes |
|---|---|
| Producción, etapa 1, con 1 EC2 del worker todo el mes | **≈ 51,70** |
| Cada EC2 adicional del worker que Auto Scaling encienda (por hora) | 0,0386 |
| Desarrollo, mientras está desplegado (por hora) | ≈ 0,057 |
| Desarrollo, una prueba de 3 horas y luego destroy | ≈ 0,17 |

Casi todo el costo es fijo: la EC2 del worker y el WAF suman cerca del 75 %. Lo que depende de la cantidad de usuarios (Lambda, API Gateway, DynamoDB, SQS, SES) cuesta centavos en esta etapa.

## De Infracost al costo de producción

La cifra parte de lo que calcula Infracost en cada PR con `prod.tfvars` y `terraform/infracost-usage.yml`, y se ajusta en lo que la herramienta no refleja bien de esta arquitectura.

| Concepto | US$/mes |
|---|---|
| Estimación de Infracost (última revisión de PR) | 80,05 |
| Quitar el Network Load Balancer que Infracost supone para Elastic Beanstalk; el entorno Worker no crea balanceador | −24,82 |
| Registros: Infracost supone 1 GB de ingesta en cada uno de los 13 grupos (11,53); en la etapa 1 se espera cerca de 1 GB en total (0,94) | −10,59 |
| Sumar la IPv4 pública de la EC2 del worker, que Infracost no cuenta | +3,65 |
| Sumar 3 reglas del WAF: el código tiene 4 y Infracost cuenta 1 | +3,00 |
| Sumar SES (unos 3000 correos) y AWS Backup, que no aparecen en Infracost | +0,40 |
| **Producción, etapa 1** | **≈ 51,69** |

En ese total, la EC2 del worker con su disco y su IP cuesta 29,40, el WAF 9,12, el panel de CloudWatch 3,00, Route 53 2,08, las dos llaves KMS 2,00 y los registros 0,94; el resto de servicios suma unos 5 US$. No se descuenta la capa gratuita de AWS; con ella el total bajaría unos 3 US$ (Lambda, SQS, almacenamiento de DynamoDB y alarmas). No incluye impuestos ni descuentos.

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
