"""Capa MongoDB: operaciones CRUD sobre 3 colecciones de documentos.

perfil_cliente  -> datos flexibles del cliente (contacto, alergias, interacciones)
ficha_producto  -> ficha clínica/comercial con atributos variables por producto
ventas_snapshot -> venta desnormalizada (cabecera + líneas embebidas) para reportes
"""
from datetime import datetime
from pymongo import ASCENDING


def _ahora():
    return datetime.now()


class MongoRepo:
    def __init__(self, db):
        self.db = db
        self.perfiles = db["perfil_cliente"]
        self.fichas = db["ficha_producto"]
        self.ventas = db["ventas_snapshot"]
        self.perfiles.create_index([("id_cliente", ASCENDING)], unique=True)
        self.fichas.create_index([("id_producto", ASCENDING)], unique=True)
        self.ventas.create_index([("id_venta", ASCENDING)], unique=True)
        self.ventas.create_index([("cliente.id_cliente", ASCENDING)])

    # ============ CREATE ============
    def crear_perfil(self, id_cliente, rut, nombre, apellido, email=None,
                     telefono=None, alergias=None, acepta_marketing=False):
        doc = {"id_cliente": id_cliente, "rut": rut, "nombre": nombre,
               "apellido": apellido,
               "contacto": {"email": email, "telefono": telefono},
               "alergias": list(alergias or []),
               "acepta_marketing": acepta_marketing,
               "interacciones": [], "creado_en": _ahora()}
        self.perfiles.insert_one(doc)
        return doc

    def crear_ficha(self, id_producto, nombre, categoria_terapeutica=None,
                    principio_activo=None, laboratorio=None,
                    requiere_receta=False, etiquetas=None, atributos=None):
        doc = {"id_producto": id_producto, "nombre": nombre,
               "categoria_terapeutica": categoria_terapeutica,
               "principio_activo": principio_activo, "laboratorio": laboratorio,
               "requiere_receta": requiere_receta,
               "etiquetas": list(etiquetas or []),
               "atributos": dict(atributos or {}),   # campos libres, distintos por producto
               "creado_en": _ahora()}
        self.fichas.insert_one(doc)
        return doc

    def guardar_venta(self, snapshot):
        """Upsert: reintentar la sincronización no duplica la venta."""
        self.ventas.replace_one({"id_venta": snapshot["id_venta"]}, snapshot, upsert=True)

    # ============ READ ============
    def leer_perfil(self, id_cliente):
        return self.perfiles.find_one({"id_cliente": id_cliente}, {"_id": 0})

    def buscar_perfiles(self, filtro=None):
        return list(self.perfiles.find(filtro or {}, {"_id": 0}).sort("id_cliente", 1))

    def leer_ficha(self, id_producto):
        return self.fichas.find_one({"id_producto": id_producto}, {"_id": 0})

    def buscar_fichas(self, filtro=None):
        return list(self.fichas.find(filtro or {}, {"_id": 0}).sort("id_producto", 1))

    def leer_venta(self, id_venta):
        return self.ventas.find_one({"id_venta": id_venta}, {"_id": 0})

    def ventas_de_cliente(self, id_cliente):
        return list(self.ventas.find({"cliente.id_cliente": id_cliente}, {"_id": 0})
                    .sort("id_venta", 1))

    def reporte_por_producto(self):
        """Aggregation pipeline: unidades y monto vendidos por producto."""
        return list(self.ventas.aggregate([
            {"$unwind": "$items"},
            {"$group": {"_id": "$items.nombre",
                        "unidades": {"$sum": "$items.cantidad"},
                        "monto": {"$sum": "$items.subtotal"}}},
            {"$sort": {"monto": -1}}]))

    # ============ UPDATE ============
    def actualizar_perfil(self, id_cliente, campos):
        """campos = {'contacto.email': 'x@y.cl', 'acepta_marketing': True}"""
        return self.perfiles.update_one({"id_cliente": id_cliente},
                                        {"$set": campos}).matched_count

    def agregar_alergia(self, id_cliente, alergia):
        return self.perfiles.update_one({"id_cliente": id_cliente},
                                        {"$addToSet": {"alergias": alergia}}).matched_count

    def agregar_interaccion(self, id_cliente, canal, nota):
        return self.perfiles.update_one(
            {"id_cliente": id_cliente},
            {"$push": {"interacciones": {"fecha": _ahora(), "canal": canal, "nota": nota}}}
        ).matched_count

    def actualizar_ficha(self, id_producto, campos):
        return self.fichas.update_one({"id_producto": id_producto},
                                      {"$set": campos}).matched_count

    # ============ DELETE ============
    def eliminar_perfil(self, id_cliente):
        return self.perfiles.delete_one({"id_cliente": id_cliente}).deleted_count

    def eliminar_ficha(self, id_producto):
        return self.fichas.delete_one({"id_producto": id_producto}).deleted_count

    def eliminar_venta(self, id_venta):
        return self.ventas.delete_one({"id_venta": id_venta}).deleted_count
