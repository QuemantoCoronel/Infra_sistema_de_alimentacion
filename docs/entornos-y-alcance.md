# Entornos, alcance y exposición

## Un solo código, dos entornos

Todo el Terraform está en la carpeta `terraform/`, sin módulos y sin una carpeta por entorno. La diferencia entre desarrollo y producción está solo en el archivo de variables que se pasa al plan, y cada entorno tiene su propio estado en S3 (`lab09/dev/...` y `lab09/prod/...`), así que nunca comparten recursos ni bloqueo.

| Variable | dev (`dev.tfvars`) | prod (`prod.tfvars`) | Por qué cambia |
|---|---|---|---|
| Nombre de los recursos | `lab09-dev-*` | `nutriperu-prod-*` | Se distinguen a simple vista en la consola |
| Worker (Auto Scaling) | 1 a 2 EC2 t3.small | 1 a 7 EC2 t3.small en sa-east-1a y sa-east-1b | Prod es lo que dice el diagrama; dev solo se usa para pruebas cortas |
| Planes a la vez por EC2 | 2 | 3 | 7 × 3 = 21 cubre la concurrencia de la etapa 2 (20, RNF 12) |
| Ejecuciones reservadas por Lambda | 20 | 100 | Tope de costo y de cuota en dev |
| Límite de la API | 50 solicitudes/s | 1000 solicitudes/s (RNF 11) | Una prueba en dev no puede disparar el costo |
| Dominio y certificado | Sin dominio: `*.cloudfront.net` | `nutriperu-grupo1.com` con ACM y TLS 1.2 | Ver la sección de Route 53 |
| Multirregión (etapa 4) | Apagada | Apagada | En el diagrama la etapa 4 está planificada; el código existe y se activa con `habilitar_multiregion = true` |
| Presupuesto mensual | 15 US$ | 60 US$ | Avisos al 60 % y 80 % del gasto real |

Lo demás es igual en los dos entornos: los mismos servicios, la misma seguridad (KMS, WAF, Cognito, permisos por función), las mismas alarmas, los mismos respaldos (PITR de 35 días y copia diaria de 7 días en us-east-1) y la misma retención de registros (30 días, RNF 19).

### Cómo se ejecuta cada uno

| Qué | Workflow | Cuándo |
|---|---|---|
| Revisar un cambio | `revision-pr.yml` | En cada PR hacia `main` o `development`: fmt, validate, Checkov + OPA (prod y dev) e Infracost |
| Desplegar dev | `deploy-dev.yml` | Al hacer push a `development`; primero corre Checkov y, si pasa, `plan` y `apply` con `dev.tfvars` |
| Destruir dev | `destroy-dev.yml` | Manual, escribiendo `destruir` |
| Producción | `produccion.yml` | Manual. `plan` muestra lo que se crearía y lo que se borraría sin tocar nada (se lanza desde `development`). `apply` y `destroy` necesitan el environment `prod` con aprobación y escribir `produccion` |

Producción no queda encendida: el profesor aceptó que basta con que el plan demuestre que se puede crear y eliminar.

## Route 53 sin dominio comprado

El diagrama dice "Route 53 (pendiente: sin dominio)". El alcance es este:

- **Lo que ya está en código (prod):** la zona hospedada, el certificado de la web en us-east-1 (CloudFront lo exige ahí), el certificado de la API, los registros A y AAAA de la web hacia CloudFront, el registro `api.` hacia API Gateway con su chequeo de salud y el registro de consultas DNS. El plan de producción los muestra.
- **Lo único que falta:** comprar el dominio y copiar en el registrador los servidores de nombres que da la salida `servidores_dns`. Hasta entonces ACM no puede validar el certificado, por eso el `apply` de producción no se completa y por eso el diagrama lo marca como pendiente.
- **En dev** no se usa dominio. La web se abre por `https://<id>.cloudfront.net` (también cifrado) y la API por su dirección de `execute-api`.
- **DNSSEC** necesita publicar el registro DS en el registrador, así que se activa junto con la delegación del dominio.
- **Failover entre regiones** (etapa 4): el registro `api.` ya tiene la política PRIMARY/SECONDARY y el chequeo de salud de `/salud`; se activa con la multirregión.

## TLS

- CloudFront de producción usa el certificado de ACM con `TLSv1.2_2021` como mínimo (RNF 13).
- La API con dominio propio usa la política `TLS_1_2`.
- Solo en dev, sin dominio, CloudFront usa el certificado por defecto, que AWS deja con mínimo TLSv1. Es la única salvedad de desarrollo y está registrada en `checkov-deuda.json` (`CKV_AWS_174`, solo dev).

## Qué está expuesto a internet

No hay ningún balanceador de carga. Las únicas entradas son:

| Entrada | Protección |
|---|---|
| CloudFront (web estática) | WAF con límite de 10 000 solicitudes cada 5 minutos por IP (RNF 14), reglas OWASP, entradas maliciosas conocidas e IP anónimas; HTTPS obligatorio; el bucket S3 es privado y solo CloudFront lo lee (OAC) |
| API Gateway HTTP | Token JWT de Cognito en todas las rutas menos `GET /salud`; límite de 1000 solicitudes por segundo con respuesta 429 (RNF 11); CORS solo para el dominio de la web; registro de cada acceso (RNF 13) y alarma si hay más de 50 respuestas 4xx en 5 minutos (RNF 15) |

El worker de Elastic Beanstalk es de tipo **Worker**: no tiene balanceador ni recibe tráfico de internet. Sus EC2 están en subredes públicas solo para salir a SQS y DynamoDB sin pagar un NAT. Terraform no les abre puertos de entrada ni les asigna llave SSH (el daemon sqsd lee la cola desde dentro de la EC2), y el tráfico rechazado queda en los flow logs de la VPC. En cada despliegue se revisa que el grupo de seguridad que crea Beanstalk no tenga entradas abiertas a internet.

El WAF va en CloudFront y no en la API porque las API HTTP de API Gateway no admiten WAF. Lo que haría el WAF en la API (cortar el abuso) lo cubren el límite por segundo, el JWT y la concurrencia reservada de cada Lambda.
