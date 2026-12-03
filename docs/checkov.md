# Checkov en el pipeline

## Dónde corre

| Momento | Workflow | Qué revisa |
|---|---|---|
| Cada PR hacia `main` o `development` | `revision-pr.yml` | prod y dev, y compara la deuda con la rama destino |
| Cada despliegue de dev | `deploy-dev.yml` (job `checkov`, del que depende el `apply`) | dev |
| Cada plan, apply o destroy de producción | `produccion.yml` | prod |

El script `.github/scripts/revisar-checkov.sh` corre Checkov con el archivo de variables del entorno, guarda los reportes (cli, json y junit) como artefacto y evalúa la política OPA `.github/politicas/checkov_deuda.rego`.

## Política de deuda técnica (OPA)

La deuda que todavía no se resuelve está en `terraform/checkov-deuda.json`, con el plan para cada tipo de hallazgo. La política rechaza el cambio si:

1. aparece un hallazgo que no está en esa lista (no se puede agregar un problema nuevo);
2. la lista crece respecto a la rama destino del PR;
3. el PR cambia archivos `.tf` o `.tfvars` y no resuelve al menos `reduccion_minima_por_pr` hallazgos (hoy 1);
4. un hallazgo ya resuelto sigue en la lista (la deuda registrada siempre es la real).

Así cada cambio de infraestructura deja el proyecto igual o mejor, con evidencia en el historial de Git.

## Avance

| | Antes (main 4f26701) | Ahora (prod) |
|---|---|---|
| Pasan | 366 | 504 |
| Fallan | 95 | 19 (deuda registrada) |
| Saltados con razón técnica | 0 | 59 |

## Skips y su razón

Ningún skip es por falta de tiempo o de dinero. Cada uno está en el código, junto al recurso, con su razón.

| Regla | Recursos | Razón |
|---|---|---|
| CKV_AWS_338 (logs 1 año) | grupos de logs | El RNF 19 fija 30 días; guardar 1 año contradice el requerimiento y la minimización de datos de la Ley 29733 |
| CKV_AWS_117 (Lambda en VPC) | Lambdas | Solo llaman a APIs regionales de AWS por HTTPS firmado; no hay recursos privados que alcanzar. El diagrama las deja fuera de la VPC |
| CKV_AWS_116 (DLQ de Lambda) | Lambdas | Las rutas son síncronas (el error vuelve al usuario); la única asíncrona, enviar-correo, ya manda sus fallos a `correos-dlq` |
| CKV_AWS_173 (KMS en variables de entorno) | Lambdas | Las variables solo tienen nombres de tablas y colas, ningún secreto (RNF 16) |
| CKV_AWS_309 (ruta sin autorización) | `GET /salud` | El chequeo de salud de Route 53 no puede mandar un token; la ruta no devuelve datos |
| CKV_AWS_144 (replicar bucket) | web y versiones del worker | Su contenido se regenera desde el repositorio con `terraform apply` (RNF 23) |
| CKV_AWS_310 (origen de respaldo) | CloudFront | S3 ya es multizona y CloudFront sirve desde caché si S3 falla; un segundo origen es parte de la etapa 4 |
| CKV_AWS_374 (restricción por país) | CloudFront | El producto crece a otros continentes en las etapas 3 y 4; el abuso lo corta el WAF |
| CKV2_AWS_42 (certificado propio) | CloudFront | En prod se usa ACM con TLS 1.2; Checkov no resuelve la condición. En dev es la salvedad sin dominio |
| CKV2_AWS_38 (DNSSEC) | zona Route 53 | Necesita el registro DS en el registrador; se activa al comprar y delegar el dominio |
| CKV_AWS_312 (salud mejorada) | Beanstalk | Está activa; la regla busca la opción en un namespace donde Beanstalk no la acepta |
| CKV_AWS_109, 111, 356 (recurso `*`) | política de las llaves KMS | En una política de llave el recurso solo puede ser `*` y significa la propia llave; el uso se limita con `kms:ViaService` y `kms:CallerAccount` |

## Deuda pendiente (19 en prod)

| Regla | Cantidad | Plan |
|---|---|---|
| CKV_AWS_272 | 9 | Firmar el zip de las Lambdas con AWS Signer |
| CKV_AWS_18 | 3 | Bucket de registros de acceso para los 3 buckets |
| CKV2_AWS_62 | 3 | Notificaciones de eventos de S3 hacia EventBridge |
| CKV_AWS_86 | 1 | Registro de accesos de CloudFront |
| CKV_AWS_252 | 1 | Tópico SNS para CloudTrail |
| CKV2_AWS_57 | 1 | Rotación automática del secreto cada 30 días (RNF 16) |
| CKV_AWS_144 | 1 | Replicar el bucket de auditoría a us-east-1 |
