"""Menú interactivo FarmaSalud (híbrido Oracle PL/SQL + MongoDB).
Uso: python main.py   |   python main.py --simulado"""
import sys
from pprint import pprint
from bootstrap import crear_servicio
from errores import ErrorNegocio

MENU = """
===== FarmaSalud - Gestión híbrida =====
 1) Registrar cliente           6) Actualizar perfil de cliente (Mongo)
 2) Registrar producto          7) Cambiar precio de producto (Oracle)
 3) Registrar venta             8) Eliminar perfil / ficha (Mongo)
 4) Consultar cliente           9) Reporte de ventas por producto (Mongo)
 5) Consultar producto         10) Sincronizar Oracle -> Mongo
 0) Salir
"""


def pedir(txt, tipo=str, opcional=False):
    while True:
        v = input(f"  {txt}{' (enter = omitir)' if opcional else ''}: ").strip()
        if not v:
            if opcional:
                return None
            print("  Valor obligatorio.")
            continue
        try:
            return tipo(v)
        except ValueError:
            print("  Valor inválido.")


def lista(txt):
    v = input(f"  {txt} (separe con comas, enter = ninguno): ").strip()
    return [x.strip() for x in v.split(",") if x.strip()]


def opcion(s, op):
    if op == "1":
        r = s.registrar_cliente(pedir("RUT"), pedir("Nombre"), pedir("Apellido"),
                                pedir("Email", opcional=True), pedir("Teléfono", opcional=True),
                                lista("Alergias"), input("  ¿Acepta marketing? (s/n): ").lower() == "s")
        pprint(r)
    elif op == "2":
        r = s.registrar_producto(pedir("Nombre"), pedir("Precio", int), pedir("Stock", int),
                                 pedir("Categoría terapéutica", opcional=True),
                                 pedir("Principio activo", opcional=True),
                                 pedir("Laboratorio", opcional=True),
                                 input("  ¿Requiere receta? (s/n): ").lower() == "s",
                                 lista("Etiquetas"))
        pprint(r)
    elif op == "3":
        idc, items = pedir("ID cliente", int), []
        while True:
            ip = pedir("ID producto (enter = terminar)", int, opcional=True)
            if ip is None:
                break
            items.append((ip, pedir("Cantidad", int)))
        pprint(s.registrar_venta(idc, items))
    elif op == "4":
        pprint(s.ficha_cliente(pedir("ID cliente", int)) or "No existe en Oracle.")
    elif op == "5":
        pprint(s.ficha_producto(pedir("ID producto", int)) or "No existe en Oracle.")
    elif op == "6":
        idc = pedir("ID cliente", int)
        email, tel = pedir("Nuevo email", opcional=True), pedir("Nuevo teléfono", opcional=True)
        campos = {}
        if email: campos["contacto.email"] = email
        if tel: campos["contacto.telefono"] = tel
        if campos: s.mongo.actualizar_perfil(idc, campos)
        for a in lista("Alergias a agregar"):
            s.mongo.agregar_alergia(idc, a)
        pprint(s.mongo.leer_perfil(idc) or "Sin perfil en Mongo (use opción 10).")
    elif op == "7":
        pprint(s.cambiar_precio(pedir("ID producto", int), pedir("Nuevo precio", int)))
    elif op == "8":
        t = pedir("Eliminar (c = perfil cliente, p = ficha producto)")
        if t == "c":
            print("Eliminados:", s.mongo.eliminar_perfil(pedir("ID cliente", int)))
        elif t == "p":
            print("Eliminados:", s.mongo.eliminar_ficha(pedir("ID producto", int)))
    elif op == "9":
        pprint(s.mongo.reporte_por_producto())
    elif op == "10":
        pprint(s.sincronizar())
    else:
        print("Opción no válida.")


def main():
    s = crear_servicio("--simulado" in sys.argv)
    while True:
        print(MENU)
        op = input("Opción: ").strip()
        if op == "0":
            break
        try:
            opcion(s, op)
        except ErrorNegocio as e:
            print(f"\n[ERROR DE NEGOCIO] {e}")
        except Exception as e:                                   # noqa
            print(f"\n[ERROR] {e.__class__.__name__}: {e}")


if __name__ == "__main__":
    main()
