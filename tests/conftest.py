import os
import sys
import types
from unittest.mock import MagicMock

import pytest

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(RAIZ, "terraform", "lambdas"))

os.environ.setdefault("TABLA_PLANES", "planes-prueba")
os.environ.setdefault("TABLA_PERFILES", "perfiles-prueba")
os.environ.setdefault("COLA_URL", "https://sqs.sa-east-1.amazonaws.com/000000000000/cola-prueba")
os.environ.setdefault("CORS_ORIGIN", "https://ejemplo.cloudfront.net")
os.environ.setdefault("AWS_REGION", "sa-east-1")

boto3_falso = types.ModuleType("boto3")
boto3_falso.resource = MagicMock(name="boto3.resource")
boto3_falso.client = MagicMock(name="boto3.client")
sys.modules["boto3"] = boto3_falso


@pytest.fixture(autouse=True)
def limpiar_mocks():
    boto3_falso.resource.reset_mock()
    boto3_falso.client.reset_mock()
    yield


def evento(cuerpo=None, usuario="usuario-123", ruta=None):
    import json

    ev = {
        "requestContext": {"authorizer": {"jwt": {"claims": {"sub": usuario, "email": "prueba@ejemplo.com"}}}},
        "body": json.dumps(cuerpo) if isinstance(cuerpo, dict) else cuerpo,
    }
    if ruta:
        ev["pathParameters"] = ruta
    return ev
