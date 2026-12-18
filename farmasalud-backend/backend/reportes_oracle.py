"""Adaptador de los reportes PL/SQL para la API.

Solo llama a procedimientos almacenados (no arma SQL de negocio). Reutiliza
app/reportes_eft.py (Vicente) y agrega la llamada al package pkg_fidelizacion.
Los tests inyectan un objeto con la misma interfaz (ver tests/test_api.py).
"""
import reportes_eft
from reportes_eft import ErrorReporte  # noqa: F401  (se reexporta)


class ReportesOracle:
    def __init__(self, con):
        self.con = con

    def resumen_cliente(self, id_cliente):
        return reportes_eft.resumen_cliente(self.con, id_cliente)

    def generar_fidelizacion(self, desde, hasta, id_categoria=None):
        return reportes_eft.generar_reporte_fidelizacion(self.con, desde, hasta, id_categoria)

    def leer_fidelizacion(self, fecha_corte, id_categoria=None):
        return reportes_eft.leer_reporte_fidelizacion(self.con, fecha_corte, id_categoria)

    def recalcular_masivo(self):
        """pkg_fidelizacion.sp_recalcular_masivo: recalcula la categoria de todos."""
        with self.con.cursor() as cur:
            try:
                cur.callproc("pkg_fidelizacion.sp_recalcular_masivo")
                self.con.commit()
            except Exception:
                self.con.rollback()
                raise
        with self.con.cursor() as cur:
            cur.execute("SELECT COUNT(*) FROM cliente WHERE id_categoria IS NOT NULL")
            return {"clientes_con_categoria": cur.fetchone()[0]}
