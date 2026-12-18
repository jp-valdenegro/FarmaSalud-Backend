"""Capa Oracle: SOLO invoca procedimientos/funciones PL/SQL (no hay INSERT directo)."""
import re
import oracledb
from errores import ErrorNegocio


def _traducir(exc):
    """Convierte ORA-200xx en ErrorNegocio con el mensaje limpio."""
    msg = str(exc.args[0].message if exc.args and hasattr(exc.args[0], "message") else exc)
    m = re.search(r"ORA-200\d\d: (.*?)(?:\nORA-|$)", msg, re.S)
    return ErrorNegocio(m.group(1).strip() if m else msg)


class OracleRepo:
    def __init__(self, user, password, dsn):
        self.conn = oracledb.connect(user=user, password=password, dsn=dsn)

    def _filas(self, sql, **bind):
        cur = self.conn.cursor()
        cur.execute(sql, bind)
        cols = [c[0].lower() for c in cur.description]
        return [dict(zip(cols, r)) for r in cur.fetchall()]

    # ---------- escritura (siempre vía PL/SQL) ----------
    def registrar_cliente(self, rut, nombre, apellido):
        cur = self.conn.cursor()
        out = cur.var(int)
        try:
            cur.callproc("sp_registrar_cliente", [rut, nombre, apellido, out])
            self.conn.commit()
        except oracledb.DatabaseError as e:
            self.conn.rollback()
            raise _traducir(e)
        return int(out.getvalue())

    def registrar_producto(self, nombre, precio, stock):
        cur = self.conn.cursor()
        out = cur.var(int)
        try:
            cur.callproc("sp_registrar_producto", [nombre, precio, stock, out])
            self.conn.commit()
        except oracledb.DatabaseError as e:
            self.conn.rollback()
            raise _traducir(e)
        return int(out.getvalue())

    def registrar_venta(self, id_cliente, items):
        """items = [(id_producto, cantidad), ...]. Todo o nada (una transacción)."""
        cur = self.conn.cursor()
        out = cur.var(int)
        try:
            cur.callproc("sp_crear_venta", [id_cliente, out])
            id_venta = int(out.getvalue())
            for id_prod, cant in items:
                cur.callproc("sp_registrar_detalle_venta", [id_venta, id_prod, cant])
            self.conn.commit()
        except oracledb.DatabaseError as e:
            self.conn.rollback()
            raise _traducir(e)
        return id_venta

    def actualizar_precio(self, id_producto, precio):
        cur = self.conn.cursor()
        try:
            cur.callproc("sp_actualizar_precio", [id_producto, precio])
            self.conn.commit()
        except oracledb.DatabaseError as e:
            self.conn.rollback()
            raise _traducir(e)

    # ---------- lectura ----------
    def obtener_cliente(self, id_cliente):
        f = self._filas(
            """SELECT c.id_cliente, c.rut, c.nombre, c.apellido, c.id_categoria,
                      cat.nombre_categoria AS categoria,
                      fn_descuento_vigente(c.id_cliente) AS descuento,
                      pkg_fidelizacion.fn_total_comprado(c.id_cliente) AS total_comprado
                 FROM cliente c LEFT JOIN categoria_cliente cat
                   ON cat.id_categoria = c.id_categoria
                WHERE c.id_cliente = :id""", id=id_cliente)
        return f[0] if f else None

    def obtener_producto(self, id_producto):
        f = self._filas("""SELECT id_producto, nombre_producto AS nombre, precio, stock
                             FROM producto WHERE id_producto = :id""", id=id_producto)
        return f[0] if f else None

    def listar_clientes(self):
        return self._filas("SELECT id_cliente FROM cliente ORDER BY id_cliente")

    def listar_productos(self):
        return self._filas("SELECT id_producto FROM producto ORDER BY id_producto")

    def obtener_venta(self, id_venta):
        cab = self._filas("""SELECT id_venta, id_cliente, fecha_venta, monto_total
                               FROM venta WHERE id_venta = :id""", id=id_venta)
        if not cab:
            return None
        det = self._filas("""SELECT d.id_producto, p.nombre_producto AS nombre, d.cantidad,
                                    d.precio_unitario, d.subtotal
                               FROM detalle_venta d JOIN producto p ON p.id_producto = d.id_producto
                              WHERE d.id_venta = :id ORDER BY d.id_detalle""", id=id_venta)
        cab[0]["items"] = det
        return cab[0]
