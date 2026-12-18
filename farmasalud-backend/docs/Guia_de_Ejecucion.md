---
title: "Guía de ejecución — FarmaSalud Evaluación Final Transversal"
subtitle: "Aplicación híbrida Oracle PL/SQL + MongoDB — BDY1103 Taller de Base de Datos"
author: "Vicente Mendoza · Felipe Garrido · Juan Valdenegro"
---

# 1. Qué contiene la entrega

| Carpeta / archivo | Para qué sirve |
|---|---|
| `sql/01_ingreso_clientes_productos.sql` | Objetos PL/SQL nuevos: `fn_rut_valido`, `fn_formatear_rut`, `sp_registrar_cliente`, `sp_registrar_producto`, `sp_crear_venta`, `sp_actualizar_precio` y secuencias `seq_cliente`, `seq_producto`. |
| `sql/02_pruebas_plsql.sql` | Pruebas de esos objetos directamente en SQL Developer. |
| `sql/03_eft_plsql_nuevo.sql` | **EFT (Vicente):** tabla `reporte_fidelizacion`, package de tipos y excepciones `pkg_farma_tipos`, funciones `fn_ultimas_compras`, `fn_ticket_promedio`, `fn_producto_favorito` y procedimientos `sp_resumen_cliente`, `sp_mostrar_resumen_cliente`, `sp_resumen_cliente_cursor`, `sp_reporte_fidelizacion`. |
| `sql/04_pruebas_eft.sql` | **EFT (Vicente):** 8 pruebas de los objetos anteriores (RECORD, VARRAY, cursores anidados, excepciones). No consume secuencias. |
| `sql/99_limpieza_eval3.sql` | Borra lo creado en la Evaluación 3 y en la EFT. |
| `mongo/01_setup_y_crud.js` | Crea colecciones con validación de esquema, índices y muestra el CRUD en `mongosh`. |
| `app/` | Aplicación Python: `main.py` (menú), `demo_crud.py` (demostración automática), `servicio.py`, `oracle_repo.py`, `mongo_repo.py`, `simulador.py`, `tests/`. |

**Cómo se reparte el trabajo:** Oracle (PL/SQL) sigue siendo la fuente de verdad transaccional: ids, precios, stock, montos y categorías. MongoDB guarda lo flexible: perfil del cliente (contacto, alergias, interacciones), ficha del producto (atributos variables) y la venta como documento con sus líneas embebidas. **Ningún cliente, producto o venta se ingresa con `INSERT` directo**: todo pasa por procedimientos almacenados.

# 2. Requisitos previos

1. Oracle Database con el esquema de la Evaluación 2 ya creado (el mismo usuario de siempre) y Oracle SQL Developer.
2. MongoDB Community Server 6 o superior, corriendo en `localhost:27017`, y `mongosh`.
3. Python 3.9 o superior.

# 3. Paso a paso

## Paso 1 — Oracle (SQL Developer)

Conéctese con su usuario y ejecute **en este orden** (F5, Ejecutar script):

1. `eval2_scripts/ScripEvaluacion2.txt` — tablas, secuencias y datos de prueba (si ya los tiene creados de la Evaluación 2, omita este paso).
2. `eval2_scripts/CodigoEvaluacion2.txt` — funciones, procedimientos, package y triggers.
3. `sql/01_ingreso_clientes_productos.sql` — objetos de la Evaluación 3.
4. `sql/03_eft_plsql_nuevo.sql` — **objetos nuevos de la EFT** (9 objetos, todos deben quedar `VALID`).

Al final de cada script debe verse la lista de objetos en estado `VALID` y la consulta de `user_errors` vacía.

**Importante:** todavía no ejecute `sql/02_pruebas_plsql.sql`. Ese script registra su propio cliente, producto y venta, y consume los ids 106, 505 y 1005 de las secuencias. Se ejecuta en el Paso 5, después de la demostración, para que la demo muestre los mismos ids que el informe.

## Paso 2 — MongoDB

1. Inicie el servicio (`mongod`, o el servicio de Windows «MongoDB Server»).
2. Ejecute: `mongosh "mongodb://localhost:27017" mongo/01_setup_y_crud.js`
3. Debe terminar sin errores. Esto crea la base `farmasalud` con sus tres colecciones e imprime en pantalla el resultado de cada operación CRUD de ejemplo (`printjson`).

## Paso 3 — Python

```
cd app
python -m venv venv
venv\Scripts\activate          (Linux/Mac: source venv/bin/activate)
pip install -r requirements.txt
```

Defina las variables de conexión (ajústelas a su entorno):

```
Windows (cmd):    set ORACLE_USER=su_usuario
                  set ORACLE_PASSWORD=su_clave
                  set ORACLE_DSN=localhost:1521/XEPDB1
Linux/Mac:        export ORACLE_USER=su_usuario ORACLE_PASSWORD=su_clave
                  export ORACLE_DSN=localhost:1521/XEPDB1
```

`MONGO_URI` (por defecto `mongodb://localhost:27017`) y `MONGO_DB` (`farmasalud`) solo hay que definirlos si cambian. El DSN se obtiene en SQL Developer, en las propiedades de la conexión (host, puerto y nombre de servicio).

## Paso 4 — Ejecutar

| Qué | Comando |
|---|---|
| Demostración automática del CRUD completo | `python demo_crud.py` |
| Menú interactivo | `python main.py` |
| Ensayo sin servidores (Oracle y Mongo simulados) | `python demo_crud.py --simulado` |
| Pruebas automáticas | `python -m pytest tests` |

La primera ejecución de la demo hace una **sincronización inicial** que copia a MongoDB los 5 clientes y 4 productos de la Evaluación 2.

Ejecute `python demo_crud.py` **antes** que el menú interactivo o cualquier otra alta: así el cliente, el producto y la venta nuevos reciben los ids 106, 505 y 1005, los mismos que aparecen en el informe y en la presentación.

## Paso 5 — Pruebas PL/SQL en SQL Developer (después de la demo)

**Pruebas de la EFT:** ejecute `sql/04_pruebas_eft.sql` (F5) cuando quiera; no crea clientes, productos ni ventas, así que no cambia los ids de la demo. Debe ver el resumen del cliente 101 (VARRAY con 18500 y 11400, tendencia «Al alza»), el reporte de fidelización 2024 con total $392.900 y 4 líneas `ESPERADO (...)`. Los valores esperados están comentados en cada prueba.

**Pruebas de la Evaluación 3:**

Ejecute `sql/02_pruebas_plsql.sql` y verifique que los errores esperados aparecen como `ESPERADO (...)`. Este script registra otro cliente (Javiera Pinto), otro producto (Omeprazol) y otra venta, que recibirán los ids siguientes a los de la demo.

# 4. Qué debería ver

- **Create:** cliente nuevo con id 106 (categoría Bronce), producto con id 505 y la venta 1005 por $17.300 (neto $16.435 con el 5% de Bronce); los tres quedan también en MongoDB. Si antes ya se registraron otras altas, los ids serán mayores.
- **Errores esperados:** RUT inválido, RUT duplicado, producto duplicado, precio inválido y stock insuficiente, cada uno con su mensaje.
- **Read:** ficha combinada (datos de Oracle + documento de Mongo), búsqueda por alergia y reporte de ventas por producto (aggregation).
- **Update:** correo, alergias, interacciones y ficha en Mongo; precio en Oracle (el trigger guarda `hist_precio`).
- **Delete:** se borran perfil, ficha y venta en Mongo; el cliente sigue existiendo en Oracle.

Para comprobarlo en Oracle después de la demo:

```
SELECT * FROM cliente ORDER BY id_cliente;
SELECT * FROM hist_precio;
SELECT * FROM log_auditoria;
```

y en `mongosh`: `db.getSiblingDB("farmasalud").perfil_cliente.find()`.

# 5. Menú interactivo (`main.py`)

| Opción | Acción | Dónde actúa |
|---|---|---|
| 1 | Registrar cliente | `sp_registrar_cliente` + perfil en Mongo |
| 2 | Registrar producto | `sp_registrar_producto` + ficha en Mongo |
| 3 | Registrar venta | `sp_crear_venta` + `sp_registrar_detalle_venta` + snapshot en Mongo |
| 4 / 5 | Consultar cliente / producto | Oracle + Mongo combinados |
| 6 | Actualizar perfil | Mongo |
| 7 | Cambiar precio | Oracle (con historial) |
| 8 | Eliminar perfil o ficha | Mongo |
| 9 | Reporte de ventas por producto | Mongo (aggregation) |
| 10 | Sincronizar Oracle → Mongo | Repara documentos faltantes |

RUT válidos para probar: `17.654.321-3`, `19.876.543-0`, `14.111.222-8`, `21.000.111-5` (el sistema valida el dígito verificador, así que un RUT inventado será rechazado). Si ya usó alguno, el sistema responderá «RUT duplicado»: use otro.

# 6. Limpieza para repetir la demo

1. Oracle: `sql/99_limpieza_eval3.sql` (borra los objetos de la Evaluación 3 y de la EFT; después vuelva a correr los scripts 01 y 03). Los clientes, productos y ventas creados por la demo se eliminan al ejecutar `eval2_scripts/CodigoParaLimpiarLosDatosQueEjecutamos.txt` y volver a correr `eval2_scripts/ScripEvaluacion2.txt`.
2. MongoDB: `mongosh --eval 'db.getSiblingDB("farmasalud").dropDatabase()'` y vuelva a ejecutar el script del Paso 2.

Las secuencias no retroceden; después de limpiar solo parcialmente, los ids nuevos seguirán aumentando.

# 7. Backend y frontend (EFT)

## Paso 6 — Integrar el package (Oracle)

Después de `sql/03_eft_plsql_nuevo.sql`, ejecute `sql/05_reutilizacion.sql`: integra al package `pkg_fidelizacion` (v3.0) los objetos de la EFT y demuestra su reutilización. Los objetos deben quedar `VALID`. Ejecútelo **después** de `python demo_crud.py`, porque la prueba C1 consume ids de secuencia.

## Paso 7 — API (FastAPI)

La carpeta `backend/` debe quedar al lado de `app/`. Con las mismas variables `ORACLE_*` y `MONGO_URI` del Paso 3:

```
cd backend
pip install -r requirements.txt
uvicorn api:app --reload
python -m pytest tests          (16 pruebas sin servidores)
```

Documentación interactiva: `http://localhost:8000/docs`. Ensayo sin servidores: `FARMA_SIMULADO=1` (los reportes PL/SQL responden 503).

## Paso 8 — Frontend

Con la API levantada, desde `frontend/`: `npm install` y `npm run dev`; abra `http://localhost:5173`. Consume la API en `http://localhost:8000` (cambiable con `VITE_API_URL`).

Más detalle de uso en `docs/Manual_de_Usuario_FarmaSalud.docx`.

# 8. Problemas frecuentes

| Síntoma | Causa y solución |
|---|---|
| `ORA-01017` o `DPY-6005` al conectar | Usuario, clave o DSN incorrectos; revise las variables de entorno. |
| `ORA-00955` al correr el script 01 o 03 | Ya lo ejecutó antes; use `99_limpieza_eval3.sql` y repita 01 y 03. |
| `PLS-00201: identifier 'PKG_FARMA_TIPOS...'` | Falta ejecutar `sql/03_eft_plsql_nuevo.sql`. |
| `PLS-00201: identifier ... must be declared` | Falta ejecutar `eval2_scripts/CodigoEvaluacion2.txt` antes del script 01. |
| `ServerSelectionTimeoutError` | MongoDB no está corriendo o el `MONGO_URI` es otro. |
| `mongo: pendiente (...)` en un alta | Oracle guardó el dato pero Mongo falló; levante Mongo y use la opción 10 (sincronizar). |
| `DuplicateKeyError` | Ese id ya tiene documento en Mongo; use la opción 10 o borre el documento. |
