"""Pruebas de los endpoints con Oracle SIMULADO + mongomock (sin servidores).
Ejecutar desde backend/:  python -m pytest tests
Los reportes PL/SQL se prueban con un doble que replica el contrato de reportes_eft.py."""
import os
import sys

BASE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, BASE)
sys.path.insert(0, os.path.join(BASE, "..", "app"))

import pytest  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402

import api  # noqa: E402
from bootstrap import crear_servicio  # noqa: E402


class ErrorReporte(Exception):
    def __init__(self, codigo, tipo, mensaje):
        super().__init__(mensaje)
        self.codigo, self.tipo, self.mensaje = codigo, tipo, mensaje


class ReportesFalsos:
    def resumen_cliente(self, i):
        if i != 101:
            raise ErrorReporte(20041, "cliente_inexistente", f"Cliente {i} no existe")
        return {"id_cliente": 101, "cant_compras": 2, "ticket_promedio": 14950,
                "tendencia": "Al alza", "ultimas_compras": [18500, 11400]}

    def generar_fidelizacion(self, d, h, c=None):
        if d > h:
            raise ErrorReporte(20042, "periodo_invalido", "Período inválido")
        return {"filas": 5, "detalle": []}

    def leer_fidelizacion(self, corte, c=None):
        return []

    def recalcular_masivo(self):
        return {"clientes_con_categoria": 4}


@pytest.fixture
def cli():
    srv = crear_servicio(simulado=True)
    srv.sincronizar()
    api.configurar(srv, ReportesFalsos())
    return TestClient(api.app)


def test_crear_cliente_201(cli):
    r = cli.post("/clientes", json={"rut": "17.654.321-3", "nombre": "Camila",
                                    "apellido": "Soto", "email": "c@m.cl"})
    assert r.status_code == 201 and r.json()["id_cliente"] == 106 and r.json()["mongo"] == "ok"


def test_rut_invalido_400(cli):
    r = cli.post("/clientes", json={"rut": "11.111.111-2", "nombre": "A", "apellido": "B"})
    assert r.status_code == 400 and "RUT" in r.json()["detail"]


def test_crear_producto_y_ficha(cli):
    r = cli.post("/productos", json={"nombre": "Loratadina", "precio": 4200, "stock": 60})
    assert r.status_code == 201 and r.json()["id_producto"] == 505
    assert cli.get("/productos/505").json()["oracle"]["precio"] == 4200


def test_venta_multilinea_cambia_categoria(cli):
    r = cli.post("/ventas", json={"id_cliente": 105, "items": [{"id_producto": 504, "cantidad": 10}]})
    assert r.status_code == 201 and r.json()["categoria_cliente"] == "Plata"


def test_venta_stock_insuficiente_400_y_rollback(cli):
    r = cli.post("/ventas", json={"id_cliente": 105, "items": [
        {"id_producto": 503, "cantidad": 1}, {"id_producto": 504, "cantidad": 999}]})
    assert r.status_code == 400
    assert cli.get("/productos/503").json()["oracle"]["stock"] == 80


def test_venta_sin_lineas_400(cli):
    assert cli.post("/ventas", json={"id_cliente": 101, "items": []}).status_code == 400


def test_ficha_inexistente_404(cli):
    assert cli.get("/clientes/9999").status_code == 404
    assert cli.get("/productos/9999").status_code == 404


def test_ficha_cliente_combinada(cli):
    j = cli.get("/clientes/101").json()
    assert j["oracle"]["id_cliente"] == 101 and j["mongo"]["id_cliente"] == 101


def test_put_perfil_y_delete(cli):
    r = cli.put("/clientes/101/perfil", json={"email": "n@x.cl", "alergias": ["penicilina"]})
    assert r.status_code == 200 and r.json()["contacto"]["email"] == "n@x.cl"
    assert r.json()["alergias"] == ["penicilina"]
    assert cli.put("/clientes/101/perfil", json={}).status_code == 400
    assert cli.delete("/clientes/101/perfil").status_code == 200
    assert cli.delete("/clientes/101/perfil").status_code == 404
    assert cli.get("/clientes/101").json()["oracle"]["id_cliente"] == 101   # Oracle intacto


def test_cambiar_precio_y_validaciones(cli):
    assert cli.put("/productos/501/precio", json={"precio": 2700}).json()["precio"] == 2700
    assert cli.put("/productos/501/precio", json={"precio": 0}).status_code == 400
    assert cli.put("/productos/9999/precio", json={"precio": 10}).status_code == 404


def test_borrar_ficha(cli):
    assert cli.delete("/productos/501/ficha").status_code == 200
    assert cli.delete("/productos/501/ficha").status_code == 404


def test_reporte_ventas_por_producto(cli):
    cli.post("/ventas", json={"id_cliente": 101, "items": [{"id_producto": 501, "cantidad": 2}]})
    nombres = {x["_id"]: x for x in cli.get("/reportes/ventas-por-producto").json()}
    assert nombres["Paracetamol 500mg (16 comp)"]["unidades"] == 2


def test_reporte_cliente_ok_y_404(cli):
    r = cli.get("/reportes/cliente/101")
    assert r.status_code == 200 and r.json()["ultimas_compras"] == [18500, 11400]
    assert cli.get("/reportes/cliente/99999").status_code == 404


def test_fidelizacion_ok_y_periodo_invalido(cli):
    assert cli.post("/reportes/fidelizacion?desde=2024-01-01&hasta=2024-12-31").json()["filas"] == 5
    assert cli.post("/reportes/fidelizacion?desde=2024-12-31&hasta=2024-01-01").status_code == 400
    assert cli.get("/reportes/fidelizacion?fecha_corte=2024-12-31").status_code == 200


def test_recalcular_y_sincronizar(cli):
    assert cli.post("/categorias/recalcular").json()["clientes_con_categoria"] == 4
    cli.delete("/clientes/101/perfil")
    assert cli.post("/sincronizar").json()["perfiles_creados"] == 1


def test_reportes_sin_oracle_real_503():
    srv = crear_servicio(simulado=True)
    api.configurar(srv, None)
    assert TestClient(api.app).get("/reportes/cliente/101").status_code == 503
