"""Acceso desde Python a los objetos PL/SQL de la EFT (sql/03_eft_plsql_nuevo.sql).

Responsable: Vicente Mendoza. Lo usa el backend (Felipe) para exponer los
endpoints de reportes. Solo llama a procedimientos almacenados: no arma SQL de
negocio en Python.

    import oracledb
    from reportes_eft import resumen_cliente, generar_reporte_fidelizacion, ErrorReporte
    con = oracledb.connect(user=..., password=..., dsn=...)
    resumen_cliente(con, 101)
    generar_reporte_fidelizacion(con, date(2024, 1, 1), date(2024, 12, 31))
"""
from datetime import date, datetime

import oracledb

# Códigos de las excepciones de negocio (PRAGMA EXCEPTION_INIT en pkg_farma_tipos)
ERRORES = {
    20001: "stock_insuficiente",
    20041: "cliente_inexistente",
    20042: "periodo_invalido",
    20043: "categoria_inexistente",
}


class ErrorReporte(Exception):
    """Error de negocio lanzado por Oracle (ORA-200xx) con un mensaje legible."""

    def __init__(self, codigo, tipo, mensaje):
        super().__init__(mensaje)
        self.codigo, self.tipo, self.mensaje = codigo, tipo, mensaje


def _traducir(exc):
    err = exc.args[0]
    if getattr(err, "code", None) in ERRORES:
        # primera línea sin el prefijo "ORA-200xx: "
        msg = err.message.splitlines()[0].split(": ", 1)[-1]
        return ErrorReporte(err.code, ERRORES[err.code], msg)
    return exc


def _a_dicts(cursor):
    cols = [d[0].lower() for d in cursor.description]
    return [dict(zip(cols, fila)) for fila in cursor.fetchall()]


def resumen_cliente(con, id_cliente):
    """Llama a sp_resumen_cliente_cursor y devuelve un dict.

    Campos: id_cliente, nombre_completo, rut, categoria, descuento_pct,
    cant_compras, total_comprado, ticket_promedio, ultima_compra (datetime o None),
    siguiente_categoria, falta_para_subir, tendencia,
    ultimas_compras (lista de int, la más reciente primero; máx. 5).
    Lanza ErrorReporte(tipo='cliente_inexistente') si el cliente no existe.
    """
    with con.cursor() as cur:
        rc = cur.var(oracledb.DB_TYPE_CURSOR)
        try:
            cur.callproc("sp_resumen_cliente_cursor", [id_cliente, rc])
        except oracledb.DatabaseError as exc:
            raise _traducir(exc) from exc
        fila = _a_dicts(rc.getvalue())[0]
    texto = fila.get("ultimas_compras") or ""
    fila["ultimas_compras"] = [int(x) for x in texto.split(",") if x]
    return fila


def generar_reporte_fidelizacion(con, desde, hasta, id_categoria=None, confirmar=True):
    """Ejecuta sp_reporte_fidelizacion y devuelve las filas guardadas.

    id_categoria: None = todas, 0 = clientes sin categoría, 1..4 = una categoría.
    El procedimiento no hace COMMIT; aquí se confirma si confirmar=True.
    Devuelve {"filas": n, "detalle": [ {id_cliente, nombre_cliente, id_categoria,
    cant_compras, total_periodo, ticket_promedio, producto_favorito}, ... ]}
    ordenado de mayor a menor total.
    """
    if isinstance(desde, datetime):
        desde = desde.date()
    if isinstance(hasta, datetime):
        hasta = hasta.date()
    with con.cursor() as cur:
        filas = cur.var(int)
        try:
            cur.callproc("sp_reporte_fidelizacion", [desde, hasta, id_categoria, filas])
        except oracledb.DatabaseError as exc:
            con.rollback()
            raise _traducir(exc) from exc
        if confirmar:
            con.commit()
        detalle = leer_reporte_fidelizacion(con, hasta, id_categoria, cur)
    return {"filas": filas.getvalue(), "detalle": detalle}


def leer_reporte_fidelizacion(con, fecha_corte, id_categoria=None, cur=None):
    """Lee un corte ya generado de REPORTE_FIDELIZACION (sin recalcular)."""
    sql = """SELECT id_cliente, nombre_cliente, id_categoria, cant_compras,
                    total_periodo, ticket_promedio, producto_favorito
               FROM reporte_fidelizacion
              WHERE fecha_corte = TRUNC(:corte)
                AND (:cat IS NULL OR NVL(id_categoria, 0) = :cat)
              ORDER BY total_periodo DESC, id_cliente"""
    propio = cur is None
    cur = cur or con.cursor()
    try:
        cur.execute(sql, corte=fecha_corte, cat=id_categoria)
        return _a_dicts(cur)
    finally:
        if propio:
            cur.close()


if __name__ == "__main__":  # prueba rápida: python reportes_eft.py
    import os
    from pprint import pprint

    con = oracledb.connect(user=os.environ["ORACLE_USER"], password=os.environ["ORACLE_PASSWORD"],
                           dsn=os.environ.get("ORACLE_DSN", "localhost:1521/XEPDB1"))
    pprint(resumen_cliente(con, 101))
    pprint(generar_reporte_fidelizacion(con, date(2024, 1, 1), date(2024, 12, 31)))
    try:
        resumen_cliente(con, 99999)
    except ErrorReporte as e:
        print("Error esperado:", e.codigo, e.tipo, e.mensaje)
