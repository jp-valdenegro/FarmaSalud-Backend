"""Demostración automática de las 4 operaciones CRUD (híbrido Oracle + MongoDB).
Uso:  python demo_crud.py            (servidores reales)
      python demo_crud.py --simulado (ensayo sin Oracle ni MongoDB)"""
import sys
from pprint import pprint
from bootstrap import crear_servicio
from errores import ErrorNegocio


def titulo(t):
    print("\n" + "=" * 70 + f"\n{t}\n" + "=" * 70)


def main():
    s = crear_servicio("--simulado" in sys.argv)
    m = s.mongo

    titulo("0. Sincronización inicial Oracle -> Mongo (datos de la Evaluación 2)")
    pprint(s.sincronizar())

    titulo("1. CREATE - cliente y producto nuevos SIN insert directo")
    RUTS = ["17.654.321-3", "19.876.543-0", "14.111.222-8", "21.000.111-5"]
    for rut in RUTS:                       # permite repetir la demo: salta RUT ya usados
        try:
            cli = s.registrar_cliente(rut, "Camila", "Soto", "camila@mail.cl",
                                      "+56911112222", ["penicilina"], True)
            break
        except ErrorNegocio as e:
            print(f"(RUT {rut} no disponible: {e})")
    else:
        sys.exit("Todos los RUT de ejemplo están en uso; limpie los datos (ver guía).")
    pprint(cli)
    nombre_prod = "Loratadina 10mg (30 comp)"
    prod = s.registrar_producto(nombre_prod, 4200, 60,
                                "Antialérgico", "Loratadina", "Lab Chile", False,
                                ["alergia", "oral"], {"presentacion": "comprimidos", "dosis_mg": 10})
    pprint(prod)
    venta = s.registrar_venta(cli["id_cliente"], [(prod["id_producto"], 2), (503, 1)])
    pprint(venta)

    titulo("1b. CREATE con errores esperados (validaciones PL/SQL)")
    for etiqueta, f in [
        ("RUT inválido", lambda: s.registrar_cliente("11.111.111-2", "X", "Y")),
        ("RUT duplicado", lambda: s.registrar_cliente(rut, "Otra", "Persona")),
        ("Producto duplicado", lambda: s.registrar_producto("loratadina 10mg (30 comp)", 100, 1)),
        ("Precio inválido", lambda: s.registrar_producto("Producto X", -5, 1)),
        ("Stock insuficiente", lambda: s.registrar_venta(cli["id_cliente"], [(504, 999)])),
    ]:
        try:
            f()
        except ErrorNegocio as e:
            print(f"ESPERADO [{etiqueta}]: {e}")

    titulo("2. READ - ficha combinada (Oracle + Mongo) y reporte con aggregation")
    pprint(s.ficha_cliente(cli["id_cliente"]))
    pprint(s.ficha_producto(prod["id_producto"]))
    print("Alérgicos a penicilina:", [p["nombre"] for p in m.buscar_perfiles({"alergias": "penicilina"})])
    print("Ventas por producto:")
    pprint(m.reporte_por_producto())

    titulo("3. UPDATE - Mongo (perfil/ficha) y Oracle (precio con historial)")
    m.actualizar_perfil(cli["id_cliente"], {"contacto.email": "camila.soto@nuevo.cl"})
    m.agregar_alergia(cli["id_cliente"], "látex")
    m.agregar_interaccion(cli["id_cliente"], "telefono", "Consulta por stock de loratadina")
    m.actualizar_ficha(prod["id_producto"], {"requiere_receta": False, "atributos.dosis_mg": 10,
                                             "etiquetas": ["alergia", "oral", "sin receta"]})
    pprint(s.cambiar_precio(prod["id_producto"], 4500))
    pprint(m.leer_perfil(cli["id_cliente"]))

    titulo("4. DELETE - solo en Mongo (Oracle conserva el historial por integridad)")
    print("perfil eliminado:", m.eliminar_perfil(cli["id_cliente"]))
    print("ficha eliminada:", m.eliminar_ficha(prod["id_producto"]))
    print("snapshot de venta eliminado:", m.eliminar_venta(venta["id_venta"]))
    print("Oracle aún conserva al cliente:", s.ora.obtener_cliente(cli["id_cliente"])["nombre"])
    print("Mongo ya no tiene su perfil:", m.leer_perfil(cli["id_cliente"]))


if __name__ == "__main__":
    main()
