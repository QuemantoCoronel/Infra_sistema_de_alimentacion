# NutriPerú — Sistema Inteligente de Recomendación Alimenticia

> Proyecto académico — Infraestructura como Código  
> Universidad Privada Antenor Orrego · Semestre 2026-20

Sistema de recomendación nutricional personalizada que genera planes alimenticios diarios completos (desayuno, almuerzo, cena, snack) con ingredientes peruanos. Integra un **Sistema Experto basado en reglas**, **optimización lineal entera (MILP)** y **K-Means clustering**.

---

## Arquitectura en AWS

![Diagrama de arquitectura](docs/diagrama-arquitectura.png)

| Parte | Servicios |
|---|---|
| Web | Route 53 (`nutriperu-g1.click`), ACM, WAF, CloudFront y S3 privado con OAC |
| Usuarios | Amazon Cognito (token JWT) |
| API | API Gateway HTTP con autorizador JWT y una Lambda por ruta, cada una con su rol IAM |
| Generación del plan | SQS con DLQ y un entorno Worker de Elastic Beanstalk (Auto Scaling de EC2 en una VPC con flow logs); el daemon sqsd envía cada mensaje a `POST /worker/procesar` |
| Datos | DynamoDB on-demand, cifrado con KMS y PITR de 35 días; AWS Backup diario con copia en us-east-1 |
| Correo | DynamoDB Streams, EventBridge Pipes, bus y regla, Lambda de correo y Amazon SES |
| Operación | CloudWatch (logs, alarmas y panel), SNS, CloudTrail, Secrets Manager, KMS y AWS Budgets |

Región principal: sa-east-1 (São Paulo). La contingencia en us-east-1 está definida en Terraform y apagada (`habilitar_multiregion = false`).

---

## Estructura del repositorio

```
Infra_sistema_de_alimentacion/
├── terraform/                 # Toda la infraestructura en una sola carpeta
│   ├── *.tf                   # Recursos agrupados por tema (api, datos, beanstalk, red, ...)
│   ├── dev.tfvars             # Valores de desarrollo
│   ├── prod.tfvars            # Valores de producción
│   └── lambdas/               # Código de las Lambdas de la API y del correo
├── webapp/
│   ├── main.py                # Worker de Elastic Beanstalk: endpoint de sqsd /worker/procesar
│   ├── ai_engine.py           # Motor: Mifflin-St Jeor, sistema experto, K-Means y PuLP
│   └── static/                # Web estática que se sube a S3
├── data/ingredientes_dataset.csv
├── tests/                     # Pruebas de las Lambdas (pytest)
├── .github/workflows/         # Pipeline de GitHub Actions
├── docs/                      # Costos, entornos, Checkov y decisiones
├── notebooks/demo.ipynb       # Desarrollo original del motor
├── Procfile y .ebextensions/  # Arranque del worker en Beanstalk
└── requirements.txt
```

---

## Pipeline

| Workflow | Disparador | Qué hace |
|---|---|---|
| `revision-pr.yml` | Pull request hacia `main` o `development` | fmt, validate, pytest, Checkov + OPA (dev y prod) e Infracost |
| `deploy-dev.yml` | Push a `development` (después del merge) | pytest, Checkov, plan y apply con `dev.tfvars`, prueba de `/salud` |
| `produccion.yml` | Manual | plan, o apply/destroy con `prod.tfvars` con el environment `prod` (aprobación) y prueba de `/salud` |
| `destroy-dev.yml` | Manual | destroy de dev escribiendo `destruir` |

La autenticación con AWS es por OIDC y el estado está en S3 con bloqueo, separado por entorno. Detalle de dev y prod en `docs/entornos-y-alcance.md` y costos en `docs/costos.md`.

---

## Pruebas locales

```bash
pip install -r requirements.txt pytest
python -m pytest tests -v
cd terraform && terraform init -backend=false && terraform validate
```

---

## Motor de recomendación

### Dataset

- **81 ingredientes** peruanos con 16 atributos nutricionales cada uno
- Validado contra USDA FoodData Central y Tabla Peruana (INS)
- Distribución: Carbohidratos (19) · Frutas (17) · Proteínas (14) · Verduras (12) · Grasas (7) · Condimentos (5) · Lácteos (4) · Bebidas (3)

---

### Sistema Experto — Base de Reglas (15 reglas)

| ID | Grupo | Descripción |
|----|-------|-------------|
| A1 | Salud | Penaliza ×0.5 ingredientes con grasa saturada >7g → objetivo `perder_grasa` |
| A2 | Salud | Incentiva ×1.5 proteínas ≥25g/100g → objetivo `ganar_musculo` |
| A3 | Salud | Penaliza ×0.5 grasa saturada >5g → edad >50 años |
| A4 | Salud | Incentiva ×1.5 grasas saludables (palta, nueces, chía, jurel...) → edad >50 |
| B1 | Contexto | Habilita carnes proteicas en desayuno → `ganar_musculo` |
| B2 | Contexto | Incentiva ×1.5 ingredientes etiquetados para snack |
| B3 | Contexto | Incentiva pescado/hojas verdes, penaliza carnes rojas en cena → `perder_grasa` |
| C1-C3 | Macros | Distribución P/C/G por objetivo: 40/35/25 · 30/45/25 · 35/40/25 |
| D1-D4 | Estructura | Ingredientes obligatorios por comida (ej. proteína+carbohidrato+verdura en almuerzo) |
| E1 | Seguridad | Mínimo calórico: 1500 kcal (H) / 1200 kcal (M) |

---

### Resultados de la Suite VV&E

| # | Perfil | Target (kcal) | Real (kcal) | Desv. Cal. |
|---|--------|:-------------:|:-----------:|:----------:|
| P1 | Hombre, 25a, 75kg, moderado, ganar músculo | 3073 | ~3052 | −0.7% |
| P2 | Mujer, 35a, 65kg, sedentaria, perder grasa | 1273 | ~1222 | −4.0% |
| P3 | Hombre, 55a, 80kg, ligero, mantener | 2190 | ~2194 | +0.2% |
| P4 | Mujer, 22a, 58kg, intensa, ganar músculo | 2659 | ~2610 | −1.8% |
| AVG | Promedio absoluto | — | — | **±1.7%** |

Desviacíon calórica promedio del **1.7%** — muy por debajo del umbral del 10% (RNF1).

---

## Equipo

| Integrante |
|------------|
| Aguilar Zavaleta, Karina Jacqueline |
| Angeles Pérez, Jhonny Luis |
| Muñoz Wong, Lucas Leonardo |

**Asignatura:** Infraestructura como Código  
**Programa:** Ingeniería de Sistemas e Inteligencia Artificial — UPAO 2026-20
