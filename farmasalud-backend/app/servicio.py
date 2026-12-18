"""Capa de servicio HÍBRIDA.

Regla de oro: Oracle es la fuente de verdad transaccional (ids, stock, precios,
montos, categorías). MongoDB guarda lo flexible. Primero se confirma en Oracle
(COMMIT) y luego se escribe en Mongo; si Mongo falla, el dato queda a salvo en
Oracle y `sincronizar()` lo repone después (consistencia eventual).
"""


class Servicio:
    def __init__(self, ora, mongo):
        self.ora = ora
        self.mongo = mongo

    # ---------- altas (sin INSERT directo) ----------
    def registrar_cliente(self, rut, nombre, apellido, email=None, telefono=None,
                          alergias=None, acepta_marketing=False):
        id_cliente = self.ora.registrar_cliente(rut, nombre, apellido)        # PL/SQL
        c = self.ora.obtener_cliente(id_cliente)
        try:
            self.mongo.crear_perfil(id_cliente, c["rut"], c["nombre"], c["apellido"],
                                    email, telefono, alergias, acepta_marketing)
            sync = "ok"
        except Exception as e:                                                # noqa
            sync = f"pendiente ({e.__class__.__name__})"
        return {"id_cliente": id_cliente, "rut": c["rut"],
                "categoria": c["categoria"], "mongo": sync}

    def registrar_producto(self, nombre, precio, stock, categoria_terapeutica=None,
                           principio_activo=None, laboratorio=None,
                           requiere_receta=False, etiquetas=None, atributos=None):
        id_producto = self.ora.registrar_producto(nombre, precio, stock)      # PL/SQL
        try:
            self.mongo.crear_ficha(id_producto, nombre.strip(), categoria_terapeutica,
                                   principio_activo, laboratorio, requiere_receta,
                                   etiquetas, atributos)
            sync = "ok"
        except Exception as e:                                                # noqa
            sync = f"pendiente ({e.__class__.__name__})"
        return {"id_producto": id_producto, "mongo": sync}

    def registrar_venta(self, id_cliente, items):
        id_venta = self.ora.registrar_venta(id_cliente, items)                # PL/SQL
        v = self.ora.obtener_venta(id_venta)
        c = self.ora.obtener_cliente(id_cliente)                              # ya recategorizado por trigger
        neto = round(v["monto_total"] * (1 - float(c["descuento"])))
        snap = {"id_venta": id_venta,
                "cliente": {"id_cliente": id_cliente,
                            "nombre": f'{c["nombre"]} {c["apellido"]}',
                            "categoria": c["categoria"]},
                "fecha": v["fecha_venta"],
                "items": [{k: i[k] for k in ("id_producto", "nombre", "cantidad",
                                             "precio_unitario", "subtotal")}
                          for i in v["items"]],
                "monto_total": v["monto_total"], "monto_neto": neto}
        try:
            self.mongo.guardar_venta(snap)
            self.mongo.agregar_interaccion(id_cliente, "venta", f"Compra #{id_venta}")
            sync = "ok"
        except Exception as e:                                                # noqa
            sync = f"pendiente ({e.__class__.__name__})"
        return {"id_venta": id_venta, "monto_total": v["monto_total"],
                "monto_neto": neto, "categoria_cliente": c["categoria"], "mongo": sync}

    # ---------- consultas combinadas ----------
    def ficha_cliente(self, id_cliente):
        base = self.ora.obtener_cliente(id_cliente)
        if base is None:
            return None
        return {"oracle": base, "mongo": self.mongo.leer_perfil(id_cliente),
                "ventas": self.mongo.ventas_de_cliente(id_cliente)}

    def ficha_producto(self, id_producto):
        base = self.ora.obtener_producto(id_producto)
        if base is None:
            return None
        return {"oracle": base, "mongo": self.mongo.leer_ficha(id_producto)}

    def cambiar_precio(self, id_producto, precio):
        self.ora.actualizar_precio(id_producto, precio)   # trigger guarda hist_precio
        return self.ora.obtener_producto(id_producto)

    # ---------- reparación / carga inicial ----------
    def sincronizar(self):
        """Crea en Mongo lo que exista en Oracle y aún no tenga documento."""
        nuevos_c = nuevos_p = 0
        for f in self.ora.listar_clientes():
            if self.mongo.leer_perfil(f["id_cliente"]) is None:
                c = self.ora.obtener_cliente(f["id_cliente"])
                self.mongo.crear_perfil(c["id_cliente"], c["rut"], c["nombre"], c["apellido"])
                nuevos_c += 1
        for f in self.ora.listar_productos():
            if self.mongo.leer_ficha(f["id_producto"]) is None:
                p = self.ora.obtener_producto(f["id_producto"])
                self.mongo.crear_ficha(p["id_producto"], p["nombre"])
                nuevos_p += 1
        return {"perfiles_creados": nuevos_c, "fichas_creadas": nuevos_p}
