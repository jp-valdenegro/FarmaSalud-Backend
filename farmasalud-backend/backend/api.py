"""API REST de FarmaSalud (FastAPI) sobre app/servicio.py.

Ejecutar (desde la carpeta backend/):
    uvicorn api:app --reload                 # Oracle y Mongo reales (variables de entorno)
    FARMA_SIMULADO=1 uvicorn api:app         # ensayo sin servidores (sin reportes Oracle)
Documentacion interactiva: http://localhost:8000/docs

Capas: endpoint -> Servicio (hibrido) -> OracleRepo (solo PL/SQL) + MongoRepo (CRUD).
"""
import os
import sys
import threading
from datetime import date
from typing import List, Optional

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "app"))

from fastapi import FastAPI, HTTPException  # noqa: E402
from fastapi.middleware.cors import CORSMiddleware  # noqa: E402
from pydantic import BaseModel, Field  # noqa: E402

from errores import ErrorNegocio  # noqa: E402

app = FastAPI(title="FarmaSalud API", version="1.0",
              description="Oracle PL/SQL (transaccional) + MongoDB (flexible)")
# El frontend (HTML/JS) se sirve desde otro puerto: se permite el origen local.
app.add_middleware(CORSMiddleware, allow_origins=["*"], allow_methods=["*"], allow_headers=["*"])

_lock = threading.Lock()   # una sola conexion Oracle compartida: se serializan las llamadas
_estado = {"servicio": None, "reportes": None}


def configurar(servicio, reportes=None):
    """Inyecta las dependencias (lo usan el arranque y los tests)."""
    _estado["servicio"], _estado["reportes"] = servicio, reportes


def _servicio():
    if _estado["servicio"] is None:
        from bootstrap import crear_servicio
        simulado = os.getenv("FARMA_SIMULADO") == "1"
        srv = crear_servicio(simulado)
        rep = None
        if not simulado:
            from reportes_oracle import ReportesOracle
            rep = ReportesOracle(srv.ora.conn)
        configurar(srv, rep)
    return _estado["servicio"]


def _reportes():
    _servicio()
    if _estado["reportes"] is None:
        raise HTTPException(503, "Los reportes PL/SQL requieren Oracle real (modo simulado).")
    return _estado["reportes"]


def _ejecutar(fn, *args, **kw):
    """Serializa la llamada y traduce errores de negocio (ORA-200xx) a HTTP."""
    try:
        with _lock:
            return fn(*args, **kw)
    except ErrorNegocio as e:
        raise HTTPException(400, str(e))
    except Exception as e:  # ErrorReporte de reportes_eft u otros
        if e.__class__.__name__ == "ErrorReporte":
            raise HTTPException(404 if e.tipo == "cliente_inexistente" else 400, e.mensaje)
        raise


# ----------------------------- modelos de entrada -----------------------------
class ClienteIn(BaseModel):
    rut: str
    nombre: str
    apellido: str
    email: Optional[str] = None
    telefono: Optional[str] = None
    alergias: List[str] = []
    acepta_marketing: bool = False


class ProductoIn(BaseModel):
    nombre: str
    precio: int = Field(..., description="Pesos chilenos")
    stock: int
    categoria_terapeutica: Optional[str] = None
    principio_activo: Optional[str] = None
    laboratorio: Optional[str] = None
    requiere_receta: bool = False
    etiquetas: List[str] = []
    atributos: dict = {}


class LineaVenta(BaseModel):
    id_producto: int
    cantidad: int


class VentaIn(BaseModel):
    id_cliente: int
    items: List[LineaVenta]


class PerfilIn(BaseModel):
    email: Optional[str] = None
    telefono: Optional[str] = None
    alergias: Optional[List[str]] = None
    acepta_marketing: Optional[bool] = None


class PrecioIn(BaseModel):
    precio: int


# --------------------------------- altas ---------------------------------
@app.post("/clientes", status_code=201)
def crear_cliente(c: ClienteIn):
    return _ejecutar(_servicio().registrar_cliente, c.rut, c.nombre, c.apellido, c.email,
                     c.telefono, c.alergias, c.acepta_marketing)


@app.post("/productos", status_code=201)
def crear_producto(p: ProductoIn):
    return _ejecutar(_servicio().registrar_producto, p.nombre, p.precio, p.stock,
                     p.categoria_terapeutica, p.principio_activo, p.laboratorio,
                     p.requiere_receta, p.etiquetas, p.atributos)


@app.post("/ventas", status_code=201)
def crear_venta(v: VentaIn):
    if not v.items:
        raise HTTPException(400, "La venta debe tener al menos una línea.")
    return _ejecutar(_servicio().registrar_venta, v.id_cliente,
                     [(i.id_producto, i.cantidad) for i in v.items])


# ------------------------------- consultas -------------------------------
@app.get("/clientes/{id_cliente}")
def ficha_cliente(id_cliente: int):
    r = _ejecutar(_servicio().ficha_cliente, id_cliente)
    if r is None:
        raise HTTPException(404, f"El cliente {id_cliente} no existe.")
    return r


@app.get("/productos/{id_producto}")
def ficha_producto(id_producto: int):
    r = _ejecutar(_servicio().ficha_producto, id_producto)
    if r is None:
        raise HTTPException(404, f"El producto {id_producto} no existe.")
    return r


# ------------------------------ modificaciones ------------------------------
@app.put("/clientes/{id_cliente}/perfil")
def actualizar_perfil(id_cliente: int, p: PerfilIn):
    campos = {}
    if p.email is not None:
        campos["contacto.email"] = p.email
    if p.telefono is not None:
        campos["contacto.telefono"] = p.telefono
    if p.alergias is not None:
        campos["alergias"] = p.alergias
    if p.acepta_marketing is not None:
        campos["acepta_marketing"] = p.acepta_marketing
    if not campos:
        raise HTTPException(400, "No se envió ningún campo para actualizar.")
    srv = _servicio()
    if _ejecutar(srv.mongo.actualizar_perfil, id_cliente, campos) == 0:
        raise HTTPException(404, f"El cliente {id_cliente} no tiene perfil en MongoDB.")
    return _ejecutar(srv.mongo.leer_perfil, id_cliente)


@app.put("/productos/{id_producto}/precio")
def cambiar_precio(id_producto: int, p: PrecioIn):
    srv = _servicio()
    if _ejecutar(srv.ora.obtener_producto, id_producto) is None:
        raise HTTPException(404, f"El producto {id_producto} no existe.")
    return _ejecutar(srv.cambiar_precio, id_producto, p.precio)


# --------------------------------- bajas ---------------------------------
@app.delete("/clientes/{id_cliente}/perfil")
def borrar_perfil(id_cliente: int):
    if _ejecutar(_servicio().mongo.eliminar_perfil, id_cliente) == 0:
        raise HTTPException(404, f"El cliente {id_cliente} no tiene perfil en MongoDB.")
    return {"eliminado": True, "nota": "El cliente sigue existiendo en Oracle."}


@app.delete("/productos/{id_producto}/ficha")
def borrar_ficha(id_producto: int):
    if _ejecutar(_servicio().mongo.eliminar_ficha, id_producto) == 0:
        raise HTTPException(404, f"El producto {id_producto} no tiene ficha en MongoDB.")
    return {"eliminado": True, "nota": "El producto sigue existiendo en Oracle."}


# --------------------------------- reportes ---------------------------------
@app.get("/reportes/ventas-por-producto")
def ventas_por_producto():
    """Aggregation pipeline de MongoDB (unidades y monto por producto)."""
    return _ejecutar(_servicio().mongo.reporte_por_producto)


@app.get("/reportes/cliente/{id_cliente}")
def reporte_cliente(id_cliente: int):
    """Procedimiento de Vicente con RECORD y VARRAY (sp_resumen_cliente_cursor)."""
    return _ejecutar(_reportes().resumen_cliente, id_cliente)


@app.post("/reportes/fidelizacion")
def generar_fidelizacion(desde: date, hasta: date, id_categoria: Optional[int] = None):
    """Ejecuta sp_reporte_fidelizacion (cursores anidados) y devuelve lo guardado."""
    return _ejecutar(_reportes().generar_fidelizacion, desde, hasta, id_categoria)


@app.get("/reportes/fidelizacion")
def leer_fidelizacion(fecha_corte: date, id_categoria: Optional[int] = None):
    """Lee un corte ya generado, sin recalcular."""
    return _ejecutar(_reportes().leer_fidelizacion, fecha_corte, id_categoria)


# ------------------------------- mantenimiento -------------------------------
@app.post("/categorias/recalcular")
def recalcular_categorias():
    """pkg_fidelizacion.sp_recalcular_masivo."""
    return _ejecutar(_reportes().recalcular_masivo)


@app.post("/sincronizar")
def sincronizar():
    """Crea en Mongo los documentos que falten respecto de Oracle."""
    return _ejecutar(_servicio().sincronizar)
