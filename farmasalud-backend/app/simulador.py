"""Oracle SIMULADO en memoria (mismas reglas que los PL/SQL) para ensayar sin servidores.
Úsese solo para pruebas/ensayo: la entrega real usa oracle_repo.OracleRepo."""
import re
from datetime import datetime
from errores import ErrorNegocio

CATS = {1: ("Bronce", .05, 0), 2: ("Plata", .10, 150000),
        3: ("Oro", .15, 300000), 4: ("Platinium", .20, 500000)}


def rut_valido(rut):
    if not rut:
        return False
    s = re.sub(r"[.\-]", "", rut.strip()).upper()
    if not re.fullmatch(r"\d+[\dK]", s) or len(s) < 2:
        return False
    suma, f = 0, 2
    for ch in reversed(s[:-1]):
        suma += int(ch) * f
        f = 2 if f == 7 else f + 1
    r = 11 - suma % 11
    return s[-1] == ("0" if r == 11 else "K" if r == 10 else str(r))


def formatear_rut(rut):
    s = re.sub(r"[.\-]", "", rut.strip()).upper()
    return f"{int(s[:-1]):,}".replace(",", ".") + "-" + s[-1]


def cat_por_monto(m):
    return max(k for k, v in CATS.items() if v[2] <= (m or 0))


class OracleSimulado:
    def __init__(self):
        self.clientes = {101: ["15.234.567-8", "Carlos", "Mendoza", 1],
                         102: ["18.876.543-2", "María", "González", 2],
                         103: ["12.345.678-9", "Roberto", "Silva", 3],
                         104: ["20.112.233-4", "Ana", "Rojas", None],
                         105: ["16.555.444-1", "Pedro", "Morales", 1]}
        self.productos = {501: ["Paracetamol 500mg (16 comp)", 2500, 150],
                          502: ["Ibuprofeno 600mg (20 comp)", 3800, 120],
                          503: ["Vitamina C 1000mg Efervescente", 8900, 80],
                          504: ["Termómetro Digital Infrarrojo", 18500, 30]}
        self.ventas = {1001: [101, 11400, []], 1002: [101, 18500, []],
                       1003: [102, 185000, []], 1004: [103, 178000, []]}
        self.sig_cli, self.sig_prod, self.sig_venta = 106, 505, 1005

    def _total(self, idc):
        return sum(v[1] for v in self.ventas.values() if v[0] == idc)

    def registrar_cliente(self, rut, nombre, apellido):
        if not (nombre or "").strip() or not (apellido or "").strip():
            raise ErrorNegocio("Nombre y apellido son obligatorios.")
        if not rut_valido(rut):
            raise ErrorNegocio(f"RUT inválido: {rut}")
        r = formatear_rut(rut)
        if any(c[0] == r for c in self.clientes.values()):
            raise ErrorNegocio(f"Ya existe un cliente con el RUT {r}")
        i, self.sig_cli = self.sig_cli, self.sig_cli + 1
        self.clientes[i] = [r, nombre.strip(), apellido.strip(), cat_por_monto(0)]
        return i

    def registrar_producto(self, nombre, precio, stock):
        if not (nombre or "").strip():
            raise ErrorNegocio("El nombre del producto es obligatorio.")
        if precio is None or precio <= 0 or precio != int(precio):
            raise ErrorNegocio("Precio inválido: debe ser un entero mayor que 0.")
        if stock is None or stock < 0 or stock != int(stock):
            raise ErrorNegocio("Stock inválido: debe ser un entero mayor o igual a 0.")
        if any(p[0].upper() == nombre.strip().upper() for p in self.productos.values()):
            raise ErrorNegocio(f'Ya existe un producto llamado "{nombre.strip()}".')
        i, self.sig_prod = self.sig_prod, self.sig_prod + 1
        self.productos[i] = [nombre.strip(), int(precio), int(stock)]
        return i

    def registrar_venta(self, id_cliente, items):
        if id_cliente not in self.clientes:
            raise ErrorNegocio(f"El cliente {id_cliente} no existe.")
        stock_ant = {k: v[2] for k, v in self.productos.items()}
        det, monto = [], 0
        try:
            for ip, cant in items:
                if cant is None or cant <= 0:
                    raise ErrorNegocio("Cantidad inválida: debe ser mayor que 0.")
                if ip not in self.productos:
                    raise ErrorNegocio(f"El producto {ip} no existe.")
                n, pr, st = self.productos[ip]
                if st < cant:
                    raise ErrorNegocio(f"Stock insuficiente para el producto {ip} (disponible: {st}).")
                self.productos[ip][2] -= cant
                det.append({"id_producto": ip, "nombre": n, "cantidad": cant,
                            "precio_unitario": pr, "subtotal": pr * cant})
                monto += pr * cant
        except ErrorNegocio:
            for k, v in stock_ant.items():
                self.productos[k][2] = v          # rollback
            raise
        i, self.sig_venta = self.sig_venta, self.sig_venta + 1
        self.ventas[i] = [id_cliente, monto, det, datetime.now()]
        self.clientes[id_cliente][3] = cat_por_monto(self._total(id_cliente))  # trigger
        return i

    def actualizar_precio(self, idp, precio):
        if idp not in self.productos:
            raise ErrorNegocio(f"El producto {idp} no existe.")
        if precio <= 0:
            raise ErrorNegocio(f"El precio del producto {idp} debe ser mayor que 0.")
        self.productos[idp][1] = precio

    def obtener_cliente(self, idc):
        if idc not in self.clientes:
            return None
        rut, n, a, cat = self.clientes[idc]
        return {"id_cliente": idc, "rut": rut, "nombre": n, "apellido": a,
                "id_categoria": cat, "categoria": CATS[cat][0] if cat else None,
                "descuento": CATS[cat][1] if cat else 0, "total_comprado": self._total(idc)}

    def obtener_producto(self, idp):
        if idp not in self.productos:
            return None
        n, p, s = self.productos[idp]
        return {"id_producto": idp, "nombre": n, "precio": p, "stock": s}

    def listar_clientes(self):
        return [{"id_cliente": i} for i in sorted(self.clientes)]

    def listar_productos(self):
        return [{"id_producto": i} for i in sorted(self.productos)]

    def obtener_venta(self, idv):
        if idv not in self.ventas:
            return None
        c, m, d, *f = self.ventas[idv]
        return {"id_venta": idv, "id_cliente": c, "monto_total": m, "items": d,
                "fecha_venta": f[0] if f else datetime(2024, 6, 1)}
