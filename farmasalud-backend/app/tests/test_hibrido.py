import os, sys
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import pytest
from bootstrap import crear_servicio
from errores import ErrorNegocio


@pytest.fixture
def s():
    srv = crear_servicio(simulado=True)
    srv.sincronizar()
    return srv


def test_cliente_sin_insert_y_con_mongo(s):
    r = s.registrar_cliente("17.654.321-3", "Camila", "Soto", "c@m.cl")
    assert r["id_cliente"] == 106 and r["categoria"] == "Bronce" and r["mongo"] == "ok"
    assert s.mongo.leer_perfil(106)["contacto"]["email"] == "c@m.cl"


def test_rut_formato_sin_puntos(s):
    assert s.registrar_cliente("176543213", "A", "B")["rut"] == "17.654.321-3"


@pytest.mark.parametrize("rut", ["11.111.111-2", "", "abc", None])
def test_rut_invalido(s, rut):
    with pytest.raises(ErrorNegocio):
        s.registrar_cliente(rut, "A", "B")


def test_rut_duplicado(s):
    s.registrar_cliente("17.654.321-3", "A", "B")
    with pytest.raises(ErrorNegocio):
        s.registrar_cliente("17654321-3", "C", "D")


def test_producto_validaciones(s):
    assert s.registrar_producto("Loratadina", 4200, 60)["id_producto"] == 505
    for args in [("loratadina", 1, 1), ("X", 0, 1), ("X", 10, -1), ("  ", 10, 1)]:
        with pytest.raises(ErrorNegocio):
            s.registrar_producto(*args)


def test_venta_actualiza_stock_categoria_y_snapshot(s):
    r = s.registrar_venta(105, [(504, 10)])           # 185.000 -> Plata
    assert r["monto_total"] == 185000 and r["categoria_cliente"] == "Plata"
    assert s.ora.obtener_producto(504)["stock"] == 20
    assert s.mongo.leer_venta(r["id_venta"])["monto_neto"] == round(185000 * .9)


def test_venta_atomica_si_falla(s):
    with pytest.raises(ErrorNegocio):
        s.registrar_venta(105, [(503, 1), (504, 999)])
    assert s.ora.obtener_producto(503)["stock"] == 80   # rollback


def test_crud_mongo(s):
    s.registrar_cliente("17.654.321-3", "A", "B")
    assert s.mongo.actualizar_perfil(106, {"acepta_marketing": True}) == 1
    s.mongo.agregar_alergia(106, "x"); s.mongo.agregar_alergia(106, "x")
    assert s.mongo.leer_perfil(106)["alergias"] == ["x"]          # $addToSet
    assert s.mongo.eliminar_perfil(106) == 1 and s.mongo.leer_perfil(106) is None
    assert s.ora.obtener_cliente(106) is not None                 # Oracle intacto


def test_sincronizar_repara(s):
    s.mongo.eliminar_perfil(101)
    assert s.sincronizar()["perfiles_creados"] == 1


def test_reporte_aggregation(s):
    s.registrar_venta(101, [(501, 2), (503, 1)])
    r = {x["_id"]: x for x in s.mongo.reporte_por_producto()}
    assert r["Paracetamol 500mg (16 comp)"]["unidades"] == 2
