"""Configuración por variables de entorno (ajuste los valores a su entorno)."""
import os

ORACLE_USER = os.getenv("ORACLE_USER", "farmasalud")
ORACLE_PASSWORD = os.getenv("ORACLE_PASSWORD", "farmasalud")
ORACLE_DSN = os.getenv("ORACLE_DSN", "localhost:1521/XEPDB1")   # host:puerto/servicio

MONGO_URI = os.getenv("MONGO_URI", "mongodb://localhost:27017")
MONGO_DB = os.getenv("MONGO_DB", "farmasalud")
