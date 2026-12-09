import json

import comun
import crear_plan
import guardar_perfil
import obtener_plan
import salud
from conftest import evento

PERFIL = {"peso": 70, "talla": 170, "edad": 25, "sexo": "M", "objetivo": "mantener"}


def cuerpo(resp):
    return json.loads(resp["body"])
def test_salud_responde_200():
    resp = salud.handler({}, None)
    assert resp["statusCode"] == 200
    assert cuerpo(resp)["estado"] == "ok"
def test_respuesta_usa_el_origen_permitido():
    resp = comun.respuesta(200, {})
    assert resp["headers"]["Access-Control-Allow-Origin"] == "https://ejemplo.cloudfront.net"
def test_usuario_sale_del_token():
    ev = evento({"usuario_id": "otro"}, usuario="dueno")
    usuario, email = comun.extraer_usuario(ev, {"usuario_id": "otro"})
    assert usuario == "dueno"
    assert email == "prueba@ejemplo.com"
def test_crear_plan_rechaza_json_invalido():
    resp = crear_plan.handler(evento("{no es json"), None)
    assert resp["statusCode"] == 400


def test_crear_plan_pide_campos_obligatorios():
    crear_plan.tabla_perfiles.get_item.return_value = {}
    resp = crear_plan.handler(evento({"peso": 70}), None)
    assert resp["statusCode"] == 400
    assert set(cuerpo(resp)["campos"]) == {"talla", "edad", "sexo"}


def test_crear_plan_responde_202_y_encola():
    crear_plan.tabla_planes.put_item.reset_mock()
    crear_plan.sqs.send_message.reset_mock()

    resp = crear_plan.handler(evento(PERFIL), None)

    assert resp["statusCode"] == 202
    assert cuerpo(resp)["estado"] == "pendiente"
    item = crear_plan.tabla_planes.put_item.call_args.kwargs["Item"]
    assert item["estado"] == "pendiente"
    assert item["usuario_id"] == "usuario-123"
    mensaje = json.loads(crear_plan.sqs.send_message.call_args.kwargs["MessageBody"])
    assert mensaje["id"] == item["id"]
def test_obtener_plan_sin_id_da_400():
    resp = obtener_plan.handler(evento(), None)
    assert resp["statusCode"] == 400


def test_obtener_plan_de_otro_usuario_da_404():
    obtener_plan.tabla.get_item.return_value = {"Item": {"id": "p1", "usuario_id": "otro"}}
    resp = obtener_plan.handler(evento(ruta={"id": "p1"}), None)
    assert resp["statusCode"] == 404


def test_obtener_plan_propio_da_200():
    obtener_plan.tabla.get_item.return_value = {
        "Item": {"id": "p1", "usuario_id": "usuario-123", "estado": "generado", "plan_generado": "{\"desayuno\": []}"}
    }
    resp = obtener_plan.handler(evento(ruta={"id": "p1"}), None)
    assert resp["statusCode"] == 200
    assert cuerpo(resp)["plan_generado"] == {"desayuno": []}
def test_guardar_perfil_pide_campos():
    resp = guardar_perfil.handler(evento({"peso": 70}), None)
    assert resp["statusCode"] == 400


def test_guardar_perfil_guarda_con_el_usuario_del_token():
    guardar_perfil.tabla_perfiles.put_item.reset_mock()
    resp = guardar_perfil.handler(evento(PERFIL), None)
    assert resp["statusCode"] == 200
    assert guardar_perfil.tabla_perfiles.put_item.call_args.kwargs["Item"]["usuario_id"] == "usuario-123"
