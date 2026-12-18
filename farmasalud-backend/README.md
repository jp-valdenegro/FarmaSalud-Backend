# FarmaSalud · backend

API REST (FastAPI) sobre una aplicación híbrida **Oracle PL/SQL + MongoDB**.
Proyecto de la Evaluación Final Transversal, BDY1103 Taller de Base de Datos (DUOC UC).
Equipo: Felipe Garrido, Vicente Mendoza, Juan Valdenegro.

La interfaz web está en el repositorio del frontend y consume esta API.

## Estructura
| Carpeta | Contenido |
|---|---|
| `backend/` | API FastAPI (`api.py`) y pruebas |
| `app/` | Capa de servicio, repositorios Oracle y Mongo, menú de consola y demo |
| `eval2_scripts/`, `sql/` | Esquema, datos y objetos PL/SQL |
| `mongo/` | Colecciones, validación, índices y CRUD |
| `docs/` | Guía de ejecución y manual de usuario |

`backend/` importa la capa de servicio desde `../app`: mantenga ambas carpetas juntas.

## Puesta en marcha
1. **Oracle** (SQL Developer, F5), en orden: `eval2_scripts/ScripEvaluacion2.txt` → `eval2_scripts/CodigoEvaluacion2.txt` → `sql/01_ingreso_clientes_productos.sql` → `sql/03_eft_plsql_nuevo.sql`.
2. **MongoDB:** `mongosh "mongodb://localhost:27017" mongo/01_setup_y_crud.js`.
3. **Variables de entorno:** ver `.env.example`.
4. `cd app && pip install -r requirements.txt && python demo_crud.py` (sincroniza y muestra el CRUD).
5. `sql/05_reutilizacion.sql` (después de la demo).
6. **API:**
   ```
   cd backend
   pip install -r requirements.txt
   uvicorn api:app --reload
   ```
   Documentación: http://localhost:8000/docs

Pruebas sin servidores: `cd backend && python -m pytest tests` (también `cd app && python -m pytest tests`).
Detalle en `docs/Guia_de_Ejecucion.md`.

## Endpoints
`POST /clientes` · `POST /productos` · `POST /ventas` · `GET /clientes/{id}` · `GET /productos/{id}` · `PUT /clientes/{id}/perfil` · `PUT /productos/{id}/precio` · `DELETE /clientes/{id}/perfil` · `DELETE /productos/{id}/ficha` · `GET /reportes/ventas-por-producto` · `GET /reportes/cliente/{id}` · `POST` y `GET /reportes/fidelizacion` · `POST /categorias/recalcular` · `POST /sincronizar`

Errores de negocio: 400 con `{"detail": "mensaje"}`; no existe: 404.
