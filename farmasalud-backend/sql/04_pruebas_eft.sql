-- =====================================================================
-- FarmaSalud - EFT - 04_pruebas_eft.sql            Responsable: Vicente Mendoza
-- Pruebas de los objetos de 03_eft_plsql_nuevo.sql (ejecutar con F5,
-- "Ejecutar script", en SQL Developer).
--
-- Este script NO crea clientes, productos ni ventas, así que no consume
-- las secuencias y no cambia los ids de la demo de Python (106, 505, 1005).
-- Solo escribe en REPORTE_FIDELIZACION.
-- =====================================================================
SET SERVEROUTPUT ON;

-- ---------------------------------------------------------------------
-- PRUEBA 1. Funciones usadas dentro de una sentencia SQL (reutilización)
--   Esperado (datos de la Evaluación 2):
--     101 ticket 14950 | 'Empate entre varios productos'  (TOO_MANY_ROWS)
--     102 ticket 185000| Termómetro Digital Infrarrojo
--     103 ticket 178000| Vitamina C 1000mg Efervescente
--     104 ticket 0     | 'Sin compras'                    (ZERO_DIVIDE y NO_DATA_FOUND)
--     105 ticket 0     | 'Sin compras'
-- ---------------------------------------------------------------------
SELECT id_cliente,
       nombre || ' ' || apellido      AS cliente,
       fn_ticket_promedio(id_cliente)   AS ticket_promedio,
       fn_producto_favorito(id_cliente) AS producto_favorito
  FROM cliente
 ORDER BY id_cliente;

-- ---------------------------------------------------------------------
-- PRUEBA 2. RECORD y VARRAY: resumen impreso de clientes
--   101: 2 compras, total $29900, últimas compras 18500 y 11400, tendencia "Al alza",
--        le faltan $120100 para Plata.
--   104: sin compras, tendencia "Sin historial".
-- ---------------------------------------------------------------------
BEGIN
    sp_mostrar_resumen_cliente(101);
    sp_mostrar_resumen_cliente(104);
END;
/

-- ---------------------------------------------------------------------
-- PRUEBA 3. Uso directo del RECORD y del VARRAY desde un bloque anónimo
--   Demuestra que otro programa PL/SQL puede reutilizar los tipos del
--   package pkg_farma_tipos.
-- ---------------------------------------------------------------------
DECLARE
    v_r      pkg_farma_tipos.t_resumen_cliente;     -- RECORD
    v_montos pkg_farma_tipos.t_ultimas_compras;     -- VARRAY
BEGIN
    sp_resumen_cliente(102, v_r);
    dbms_output.put_line('RECORD -> ' || v_r.nombre_completo || ' | ' || v_r.categoria
                         || ' | siguiente: ' || v_r.siguiente_categoria
                         || ' (faltan $' || v_r.falta_para_subir || ')');

    v_montos := fn_ultimas_compras(101);
    dbms_output.put_line('VARRAY -> ' || v_montos.COUNT || ' elementos (límite ' || v_montos.LIMIT || ')');
    FOR i IN 1 .. v_montos.COUNT LOOP
        dbms_output.put_line('   posición ' || i || ': $' || v_montos(i));
    END LOOP;
END;
/

-- ---------------------------------------------------------------------
-- PRUEBA 4. Reporte con cursores anidados (todas las categorías, año 2024)
--   Esperado: 5 filas; total general $392900;
--   Bronce 29900 (7,6%), Plata 185000 (47,1%), Oro 178000 (45,3%),
--   Platinium 0, Sin categoría 0. Top 3: María, Roberto, Carlos.
-- ---------------------------------------------------------------------
DECLARE
    v_filas NUMBER;
BEGIN
    sp_reporte_fidelizacion(DATE '2024-01-01', DATE '2024-12-31', NULL, v_filas);
    COMMIT;
END;
/

SELECT fecha_corte, id_cliente, nombre_cliente, id_categoria, cant_compras,
       total_periodo, ticket_promedio, producto_favorito
  FROM reporte_fidelizacion
 WHERE fecha_corte = DATE '2024-12-31'
 ORDER BY id_categoria NULLS LAST, id_cliente;

-- ---------------------------------------------------------------------
-- PRUEBA 5. Se vuelve a generar el MISMO corte: entra por DUP_VAL_ON_INDEX
--   y actualiza en vez de duplicar. Esperado: siguen siendo 5 filas.
-- ---------------------------------------------------------------------
DECLARE
    v_filas NUMBER;
BEGIN
    sp_reporte_fidelizacion(DATE '2024-01-01', DATE '2024-12-31', NULL, v_filas);
    COMMIT;
END;
/
SELECT COUNT(*) AS filas_corte_2024 FROM reporte_fidelizacion WHERE fecha_corte = DATE '2024-12-31';

-- ---------------------------------------------------------------------
-- PRUEBA 6. Reporte filtrado por una categoría (2 = Plata)
-- ---------------------------------------------------------------------
DECLARE
    v_filas NUMBER;
BEGIN
    sp_reporte_fidelizacion(DATE '2024-01-01', DATE '2024-12-31', 2, v_filas);
    ROLLBACK;   -- solo para mirar la salida
END;
/

-- ---------------------------------------------------------------------
-- PRUEBA 7. Errores esperados. Cada excepción definida por el usuario se
--   atrapa POR SU NOMBRE gracias a PRAGMA EXCEPTION_INIT.
-- ---------------------------------------------------------------------
DECLARE
    v_filas NUMBER;
BEGIN
    sp_reporte_fidelizacion(DATE '2024-12-31', DATE '2024-01-01', NULL, v_filas);
EXCEPTION
    WHEN pkg_farma_tipos.e_periodo_invalido THEN
        dbms_output.put_line('ESPERADO (período inválido): ' || sqlerrm);
END;
/

DECLARE
    v_filas NUMBER;
BEGIN
    sp_reporte_fidelizacion(DATE '2024-01-01', DATE '2024-12-31', 99, v_filas);
EXCEPTION
    WHEN pkg_farma_tipos.e_categoria_inexistente THEN
        dbms_output.put_line('ESPERADO (categoría inexistente): ' || sqlerrm);
END;
/

DECLARE
    v_r pkg_farma_tipos.t_resumen_cliente;
BEGIN
    sp_resumen_cliente(99999, v_r);
EXCEPTION
    WHEN pkg_farma_tipos.e_cliente_inexistente THEN
        dbms_output.put_line('ESPERADO (cliente inexistente): ' || sqlerrm);
END;
/

-- El error -20001 lo lanza el código de la Evaluación 2; aquí se atrapa por nombre.
-- Se usa la venta 1001 que ya existe: no se consume ninguna secuencia.
BEGIN
    sp_registrar_detalle_venta(1001, 504, 99999);
EXCEPTION
    WHEN pkg_farma_tipos.e_stock_insuficiente THEN
        dbms_output.put_line('ESPERADO (stock insuficiente): ' || sqlerrm);
        ROLLBACK;
END;
/

-- ---------------------------------------------------------------------
-- PRUEBA 8. Lo mismo que leerá la aplicación (SYS_REFCURSOR)
-- ---------------------------------------------------------------------
VARIABLE rc REFCURSOR;
EXEC sp_resumen_cliente_cursor(101, :rc);
PRINT rc;
