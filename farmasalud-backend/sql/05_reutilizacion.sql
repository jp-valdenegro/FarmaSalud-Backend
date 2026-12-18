-- =============================================================================
-- sql/05_reutilizacion.sql   (EFT FarmaSalud · parte de Felipe Garrido)
-- 1) Integra al package pkg_fidelizacion los objetos de Vicente (RECORD/VARRAY).
-- 2) Demuestra la REUTILIZACION (IE2.1.1 / IE2.1.2): funciones dentro de un SELECT
--    y procedimientos llamados desde otro bloque PL/SQL.
-- ORDEN: ejecutar DESPUES de 03_eft_plsql_nuevo.sql (el package pasa a depender
--        de pkg_farma_tipos). Se puede ejecutar varias veces.
-- OJO: la prueba C1 inserta una venta y la revierte, pero las secuencias no
--      retroceden: ejecutelo DESPUES de python demo_crud.py (ids 106, 505, 1005).
-- Los triggers que usan el package (trg_venta_categoria) se recompilan solos.
-- =============================================================================
SET SERVEROUTPUT ON;

CREATE OR REPLACE PACKAGE pkg_fidelizacion IS
    c_version CONSTANT VARCHAR2(10) := '3.0';
    FUNCTION fn_total_comprado (
        p_id_cliente IN cliente.id_cliente%TYPE
    ) RETURN NUMBER;

    FUNCTION fn_ejecuciones RETURN NUMBER;

    PROCEDURE sp_recalcular_categoria (
        p_id_cliente IN cliente.id_cliente%TYPE
    );

    PROCEDURE sp_recalcular_masivo;

    PROCEDURE sp_reporte_cliente (
        p_id_cliente IN cliente.id_cliente%TYPE
    );


    -- NUEVO EFT: integran los objetos de pkg_farma_tipos (RECORD / VARRAY)
    PROCEDURE sp_resumen (
        p_id_cliente IN  cliente.id_cliente%TYPE,
        p_resumen    OUT pkg_farma_tipos.t_resumen_cliente
    );

    PROCEDURE sp_resumen_cursor (
        p_id_cliente IN  cliente.id_cliente%TYPE,
        p_cursor     OUT SYS_REFCURSOR
    );

    PROCEDURE sp_reporte (
        p_desde        IN  DATE,
        p_hasta        IN  DATE,
        p_id_categoria IN  NUMBER DEFAULT NULL,
        p_filas        OUT NUMBER
    );

END pkg_fidelizacion;
/

CREATE OR REPLACE PACKAGE BODY pkg_fidelizacion IS

    c_prefijo     CONSTANT VARCHAR2(12) := '[FIDELIZ]';
    v_ejecuciones NUMBER := 0;

    PROCEDURE pr_registrar_cambio (
        p_id_cliente IN NUMBER,
        p_anterior   IN NUMBER,
        p_nueva      IN NUMBER
    ) IS
    BEGIN
        INSERT INTO log_cambio_categoria (
            id_log,
            id_cliente,
            categoria_anterior,
            categoria_nueva
        ) VALUES ( seq_log_cat.NEXTVAL,
                   p_id_cliente,
                   p_anterior,
                   p_nueva );

    END pr_registrar_cambio;

    FUNCTION fn_categoria_para_total (
        p_total IN NUMBER
    ) RETURN NUMBER IS
    BEGIN
        RETURN fn_categoria_por_monto(p_total);
    END fn_categoria_para_total;

    FUNCTION fn_total_comprado (
        p_id_cliente IN cliente.id_cliente%TYPE
    ) RETURN NUMBER IS
        v_total NUMBER := 0;
    BEGIN
        SELECT
            nvl(
                sum(monto_total),
                0
            )
        INTO v_total
        FROM
            venta
        WHERE
            id_cliente = p_id_cliente;

        RETURN v_total;
    END fn_total_comprado;

    FUNCTION fn_ejecuciones RETURN NUMBER IS
    BEGIN
        RETURN v_ejecuciones;
    END fn_ejecuciones;

    PROCEDURE sp_recalcular_categoria (
        p_id_cliente IN cliente.id_cliente%TYPE
    ) IS
        v_actual cliente.id_categoria%TYPE;
        v_total  NUMBER;
        v_nueva  NUMBER;
    BEGIN
        v_ejecuciones := v_ejecuciones + 1;
        SELECT
            id_categoria
        INTO v_actual
        FROM
            cliente
        WHERE
            id_cliente = p_id_cliente;

        v_total := fn_total_comprado(p_id_cliente);
        v_nueva := fn_categoria_para_total(v_total);
        IF nvl(v_actual, -1) <> v_nueva THEN
            UPDATE cliente
            SET
                id_categoria = v_nueva
            WHERE
                id_cliente = p_id_cliente;

            pr_registrar_cambio(p_id_cliente, v_actual, v_nueva);
            dbms_output.put_line(c_prefijo
                                 || ' Cliente '
                                 || p_id_cliente
                                 || ': '
                                 || nvl(
                to_char(v_actual),
                'sin cat.'
            )
                                 || ' -> '
                                 || v_nueva);

        END IF;

    EXCEPTION
        WHEN no_data_found THEN
            raise_application_error(-20010, 'Cliente '
                                            || p_id_cliente
                                            || ' no existe.');
    END sp_recalcular_categoria;

    PROCEDURE sp_recalcular_masivo IS
    BEGIN
        v_ejecuciones := v_ejecuciones + 1;
        sp_recalcular_todas_categorias;
        dbms_output.put_line(c_prefijo
                             || ' Recálculo masivo. Llamada N° '
                             || v_ejecuciones);
    END sp_recalcular_masivo;

    PROCEDURE sp_reporte_cliente (
        p_id_cliente IN cliente.id_cliente%TYPE
    ) IS

        v_nombre VARCHAR2(105);
        v_cat    VARCHAR2(30);
        CURSOR cur_compras (
            p_id NUMBER
        ) IS
        SELECT
            v.id_venta,
            v.fecha_venta,
            v.monto_total
        FROM
            venta v
        WHERE
            v.id_cliente = p_id
        ORDER BY
            v.fecha_venta;

    BEGIN
        SELECT
            c.nombre
            || ' '
            || c.apellido,
            nvl(cat.nombre_categoria, 'Sin categoría')
        INTO
            v_nombre,
            v_cat
        FROM
            cliente           c
            LEFT JOIN categoria_cliente cat ON cat.id_categoria = c.id_categoria
        WHERE
            c.id_cliente = p_id_cliente;

        dbms_output.put_line('Cliente '
                             || p_id_cliente
                             || ' - '
                             || v_nombre
                             || ' | '
                             || v_cat
                             || ' | Descuento: '
                             ||(fn_descuento_vigente(p_id_cliente) * 100)
                             || '% | Total: $'
                             || fn_total_comprado(p_id_cliente));

        FOR r IN cur_compras(p_id_cliente) LOOP
            dbms_output.put_line('   Venta '
                                 || r.id_venta
                                 || ' '
                                 || to_char(r.fecha_venta, 'DD/MM/YYYY')
                                 || ' $'
                                 || r.monto_total);
        END LOOP;

    EXCEPTION
        WHEN no_data_found THEN
            raise_application_error(-20010, 'Cliente '
                                            || p_id_cliente
                                            || ' no existe.');
    END sp_reporte_cliente;

    -- NUEVO EFT: delegan en los programas de 03_eft_plsql_nuevo.sql (no se duplica lógica)
    PROCEDURE sp_resumen (
        p_id_cliente IN  cliente.id_cliente%TYPE,
        p_resumen    OUT pkg_farma_tipos.t_resumen_cliente
    ) IS
    BEGIN
        v_ejecuciones := v_ejecuciones + 1;
        sp_resumen_cliente(p_id_cliente, p_resumen);
    END sp_resumen;

    PROCEDURE sp_resumen_cursor (
        p_id_cliente IN  cliente.id_cliente%TYPE,
        p_cursor     OUT SYS_REFCURSOR
    ) IS
    BEGIN
        v_ejecuciones := v_ejecuciones + 1;
        sp_resumen_cliente_cursor(p_id_cliente, p_cursor);
    END sp_resumen_cursor;

    PROCEDURE sp_reporte (
        p_desde        IN  DATE,
        p_hasta        IN  DATE,
        p_id_categoria IN  NUMBER DEFAULT NULL,
        p_filas        OUT NUMBER
    ) IS
    BEGIN
        v_ejecuciones := v_ejecuciones + 1;
        sp_reporte_fidelizacion(p_desde, p_hasta, p_id_categoria, p_filas);
    END sp_reporte;

END pkg_fidelizacion;
/

-- Verificacion de compilacion: todo debe quedar VALID y user_errors vacio
SELECT object_type, object_name, status
  FROM user_objects
 WHERE object_name IN ('PKG_FIDELIZACION','TRG_VENTA_CATEGORIA','PKG_FARMA_TIPOS')
 ORDER BY object_name, object_type;

SELECT name, type, line, text FROM user_errors WHERE name IN ('PKG_FIDELIZACION','TRG_VENTA_CATEGORIA');

-- =============================================================================
-- A) FUNCIONES USADAS DENTRO DE UNA SENTENCIA SQL (IE2.1.2)
--    Una funcion almacenada se llama como una columna mas. Por eso deben ser
--    deterministas, sin DML ni COMMIT.
-- =============================================================================
PROMPT === A1. Funciones con parametro dentro de un SELECT ===
SELECT c.id_cliente,
       c.nombre || ' ' || c.apellido                         AS cliente,
       pkg_fidelizacion.fn_total_comprado(c.id_cliente)      AS total_comprado,
       fn_ticket_promedio(c.id_cliente)                      AS ticket_promedio,
       fn_descuento_vigente(c.id_cliente)                    AS descuento,
       fn_producto_favorito(c.id_cliente)                    AS producto_favorito
  FROM cliente c
 ORDER BY total_comprado DESC;

PROMPT === A2. Funcion en un WHERE y una funcion SIN parametros ===
SELECT id_cliente, nombre, apellido
  FROM cliente
 WHERE pkg_fidelizacion.fn_total_comprado(id_cliente) > 100000;

SELECT fn_total_ventas_global AS total_global,
       fn_clientes_sin_categoria AS clientes_sin_categoria
  FROM dual;

-- =============================================================================
-- B) PROCEDIMIENTOS LLAMADOS DESDE OTRO BLOQUE PL/SQL (IE2.1.1)
--    Un programa "orquestador" reutiliza procedimientos y funciones ya hechos,
--    en vez de repetir SELECT. Aqui: procedimiento sin parametros, con
--    parametros IN, con OUT (RECORD) y el package integrado.
-- =============================================================================
PROMPT === B1. Otro bloque PL/SQL reutiliza el package y el RECORD ===
DECLARE
    v_res   pkg_farma_tipos.t_resumen_cliente;
    v_filas NUMBER;
BEGIN
    -- procedimiento SIN parametros (via package): recalcula todas las categorias
    pkg_fidelizacion.sp_recalcular_masivo;

    -- procedimiento con IN + OUT que entrega un RECORD (objeto de Vicente, via package)
    pkg_fidelizacion.sp_resumen(101, v_res);
    DBMS_OUTPUT.PUT_LINE('Cliente 101 -> compras: ' || v_res.cant_compras
                         || ', ticket: ' || v_res.ticket_promedio
                         || ', tendencia: ' || v_res.tendencia);

    -- procedimiento con 4 parametros (IN, IN, IN con DEFAULT, OUT)
    pkg_fidelizacion.sp_reporte(DATE '2024-01-01', DATE '2024-12-31', NULL, v_filas);
    DBMS_OUTPUT.PUT_LINE('Reporte de fidelizacion 2024: ' || v_filas || ' filas');
    ROLLBACK;   -- la prueba no deja datos nuevos

    DBMS_OUTPUT.PUT_LINE('Llamadas al package en esta sesion: ' || pkg_fidelizacion.fn_ejecuciones);
END;
/

PROMPT === B2. Recorrer clientes y llamar procedimiento + funcion por cada uno ===
BEGIN
    FOR r IN (SELECT id_cliente FROM cliente ORDER BY id_cliente) LOOP
        pkg_fidelizacion.sp_reporte_cliente(r.id_cliente);
    END LOOP;
END;
/

PROMPT === B3. Error de negocio propagado al bloque que llama (ORA-20041) ===
DECLARE
    v_res pkg_farma_tipos.t_resumen_cliente;
BEGIN
    pkg_fidelizacion.sp_resumen(99999, v_res);
EXCEPTION
    WHEN pkg_farma_tipos.e_cliente_inexistente THEN
        DBMS_OUTPUT.PUT_LINE('ESPERADO (cliente inexistente): ' || SQLERRM);
END;
/

-- =============================================================================
-- C) TRIGGERS: comprobar que siguen funcionando con el package nuevo
--    (la prueba se revierte con ROLLBACK)
-- =============================================================================
PROMPT === C1. trg_venta_categoria (compound) + trg_detalle_stock (fila) ===
DECLARE
    v_id_venta NUMBER;
    v_cat_antes  cliente.id_categoria%TYPE;
    v_cat_despues cliente.id_categoria%TYPE;
BEGIN
    SELECT id_categoria INTO v_cat_antes FROM cliente WHERE id_cliente = 105;
    sp_crear_venta(105, v_id_venta);
    sp_registrar_detalle_venta(v_id_venta, 504, 10);      -- 10 termometros = $185.000
    SELECT id_categoria INTO v_cat_despues FROM cliente WHERE id_cliente = 105;
    DBMS_OUTPUT.PUT_LINE('Cliente 105: categoria ' || NVL(TO_CHAR(v_cat_antes),'-')
                         || ' -> ' || v_cat_despues || '  (ESPERADO: 1 -> 2)');
    ROLLBACK;
EXCEPTION
    WHEN OTHERS THEN
        ROLLBACK;
        DBMS_OUTPUT.PUT_LINE('ERROR: ' || SQLERRM);
END;
/
