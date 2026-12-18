-- =====================================================================
-- FarmaSalud - Evaluación Final Transversal (EFT) - BDY1103
-- 03_eft_plsql_nuevo.sql                       Responsable: Vicente Mendoza
--
-- Ejecutar DESPUÉS de:
--   1) eval2_scripts/ScripEvaluacion2.txt   (tablas y datos)
--   2) eval2_scripts/CodigoEvaluacion2.txt  (funciones, procs, package, triggers)
--   3) sql/01_ingreso_clientes_productos.sql
--
-- Qué agrega (indicadores de la rúbrica):
--   IE1.1.1  Tipos compuestos RECORD y VARRAY       -> pkg_farma_tipos,
--            sp_resumen_cliente, fn_ultimas_compras, sp_reporte_fidelizacion
--   IE1.2.1  Cursores explícitos con y sin parámetros y loops anidados
--            -> sp_reporte_fidelizacion (3 cursores con parámetros
--               anidados en 3 niveles + 1 cursor sin parámetros con OPEN/FETCH/CLOSE)
--   IE1.3.1  Excepciones predefinidas por Oracle y definidas por el usuario
--            -> NO_DATA_FOUND, TOO_MANY_ROWS, ZERO_DIVIDE, DUP_VAL_ON_INDEX
--               + excepciones propias con PRAGMA EXCEPTION_INIT en pkg_farma_tipos
--
-- Información de negocio que genera:
--   * Resumen de fidelización de un cliente: total comprado, ticket promedio,
--     últimas 5 compras, tendencia, cuánto le falta para subir de categoría.
--   * Reporte de fidelización por categoría y período, guardado en la tabla
--     REPORTE_FIDELIZACION (la aplicación lo puede consultar con un SELECT).
-- =====================================================================
SET SERVEROUTPUT ON;

-- ---------------------------------------------------------------------
-- 1. TABLA DE RESULTADOS: REPORTE_FIDELIZACION
--    Una fila por cliente y fecha de corte. Si el reporte se vuelve a
--    generar con la misma fecha de corte, la fila se actualiza
--    (ver manejo de DUP_VAL_ON_INDEX en sp_reporte_fidelizacion).
-- ---------------------------------------------------------------------
CREATE TABLE reporte_fidelizacion (
    fecha_corte       DATE          NOT NULL,
    id_cliente        NUMBER(6)     NOT NULL,
    fecha_desde       DATE          NOT NULL,
    id_categoria      NUMBER(3),
    nombre_cliente    VARCHAR2(105) NOT NULL,
    cant_compras      NUMBER(6)     NOT NULL,
    total_periodo     NUMBER(12)    NOT NULL,
    ticket_promedio   NUMBER(12)    NOT NULL,
    producto_favorito VARCHAR2(100),
    generado_por      VARCHAR2(30)  DEFAULT USER    NOT NULL,
    fecha_generacion  DATE          DEFAULT SYSDATE NOT NULL,
    CONSTRAINT pk_reporte_fidelizacion PRIMARY KEY (fecha_corte, id_cliente),
    CONSTRAINT fk_reporte_cliente FOREIGN KEY (id_cliente)
        REFERENCES cliente (id_cliente)
);

-- ---------------------------------------------------------------------
-- 2. PKG_FARMA_TIPOS (solo especificación)
--    Centraliza los tipos compuestos y las excepciones de negocio para
--    que cualquier otro programa PL/SQL (o el package de Felipe) los
--    reutilice sin volver a declararlos.
-- ---------------------------------------------------------------------
CREATE OR REPLACE PACKAGE pkg_farma_tipos IS

    c_version CONSTANT VARCHAR2(10) := 'EFT-1.0';

    -- RECORD: una categoría del programa de fidelización
    TYPE t_categoria IS RECORD (
        id_categoria   categoria_cliente.id_categoria%TYPE,
        nombre         categoria_cliente.nombre_categoria%TYPE,
        consumo_minimo categoria_cliente.consumo_minimo%TYPE,
        descuento_pct  categoria_cliente.descuento_pct%TYPE
    );

    -- VARRAY de RECORD: las categorías ordenadas por consumo mínimo.
    -- Se usa VARRAY porque el número de categorías es pequeño y acotado
    -- (hoy 4, máximo 10) y el orden importa.
    TYPE t_categorias IS VARRAY(10) OF t_categoria;

    -- VARRAY: montos de las últimas compras de un cliente (máximo 5,
    -- la más reciente en la posición 1).
    TYPE t_ultimas_compras IS VARRAY(5) OF NUMBER(10);

    -- RECORD: resumen de fidelización de un cliente.
    -- Contiene un VARRAY como campo (tipo compuesto anidado).
    TYPE t_resumen_cliente IS RECORD (
        id_cliente          cliente.id_cliente%TYPE,
        nombre_completo     VARCHAR2(105),
        rut                 cliente.rut%TYPE,
        categoria           categoria_cliente.nombre_categoria%TYPE,
        descuento_pct       categoria_cliente.descuento_pct%TYPE,
        cant_compras        NUMBER,
        total_comprado      NUMBER,
        ticket_promedio     NUMBER,
        ultima_compra       DATE,
        siguiente_categoria categoria_cliente.nombre_categoria%TYPE,
        falta_para_subir    NUMBER,
        tendencia           VARCHAR2(20),
        ultimas_compras     t_ultimas_compras
    );

    -- Excepciones definidas por el usuario, asociadas a un código con
    -- PRAGMA EXCEPTION_INIT. Así un programa que recibe el error
    -- ORA-20041 puede atraparlo por su nombre (WHEN e_cliente_inexistente).
    e_stock_insuficiente    EXCEPTION;  -- la lanza trg_detalle_stock / sp_registrar_detalle_venta
    PRAGMA EXCEPTION_INIT (e_stock_insuficiente, -20001);
    e_cliente_inexistente   EXCEPTION;
    PRAGMA EXCEPTION_INIT (e_cliente_inexistente, -20041);
    e_periodo_invalido      EXCEPTION;
    PRAGMA EXCEPTION_INIT (e_periodo_invalido, -20042);
    e_categoria_inexistente EXCEPTION;
    PRAGMA EXCEPTION_INIT (e_categoria_inexistente, -20043);

    c_err_cliente_inexistente   CONSTANT PLS_INTEGER := -20041;
    c_err_periodo_invalido      CONSTANT PLS_INTEGER := -20042;
    c_err_categoria_inexistente CONSTANT PLS_INTEGER := -20043;

END pkg_farma_tipos;
/

-- ---------------------------------------------------------------------
-- 3. FN_ULTIMAS_COMPRAS (VARRAY + cursor con parámetro)
--    Devuelve hasta 5 montos de compra del cliente, el más reciente
--    primero. EXIT WHEN COUNT = LIMIT evita desbordar el VARRAY
--    (si no, Oracle lanzaría SUBSCRIPT_OUTSIDE_LIMIT).
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_ultimas_compras (
    p_id_cliente IN cliente.id_cliente%TYPE
) RETURN pkg_farma_tipos.t_ultimas_compras IS

    v_compras pkg_farma_tipos.t_ultimas_compras := pkg_farma_tipos.t_ultimas_compras();

    CURSOR cur_ultimas (p_id cliente.id_cliente%TYPE) IS
        SELECT monto_total
          FROM venta
         WHERE id_cliente = p_id
         ORDER BY fecha_venta DESC, id_venta DESC;
BEGIN
    FOR r IN cur_ultimas(p_id_cliente) LOOP
        EXIT WHEN v_compras.COUNT = v_compras.LIMIT;
        v_compras.EXTEND;
        v_compras(v_compras.COUNT) := r.monto_total;
    END LOOP;
    RETURN v_compras;
END fn_ultimas_compras;
/

-- ---------------------------------------------------------------------
-- 4. FN_TICKET_PROMEDIO (excepción predefinida ZERO_DIVIDE)
--    Monto promedio por compra. Un cliente sin compras provoca una
--    división por cero, que se controla devolviendo 0.
--    Se puede usar en SQL: SELECT fn_ticket_promedio(id_cliente) FROM cliente;
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_ticket_promedio (
    p_id_cliente IN cliente.id_cliente%TYPE
) RETURN NUMBER IS
    v_total NUMBER;
    v_cant  NUMBER;
BEGIN
    SELECT nvl(SUM(monto_total), 0), COUNT(*)
      INTO v_total, v_cant
      FROM venta
     WHERE id_cliente = p_id_cliente;

    RETURN round(v_total / v_cant);
EXCEPTION
    WHEN ZERO_DIVIDE THEN
        RETURN 0;
END fn_ticket_promedio;
/

-- ---------------------------------------------------------------------
-- 5. FN_PRODUCTO_FAVORITO (excepciones predefinidas NO_DATA_FOUND y
--    TOO_MANY_ROWS)
--    Producto que el cliente más ha comprado (en unidades).
--      * Sin compras           -> NO_DATA_FOUND -> 'Sin compras'
--      * Empate entre productos -> TOO_MANY_ROWS -> 'Empate entre varios productos'
--    Se puede usar en SQL: SELECT fn_producto_favorito(id_cliente) FROM cliente;
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_producto_favorito (
    p_id_cliente IN cliente.id_cliente%TYPE
) RETURN VARCHAR2 IS
    v_nombre producto.nombre_producto%TYPE;
BEGIN
    SELECT p.nombre_producto
      INTO v_nombre
      FROM detalle_venta dv
      JOIN venta    v ON v.id_venta    = dv.id_venta
      JOIN producto p ON p.id_producto = dv.id_producto
     WHERE v.id_cliente = p_id_cliente
     GROUP BY p.id_producto, p.nombre_producto
    HAVING SUM(dv.cantidad) = (SELECT MAX(SUM(dv2.cantidad))
                                 FROM detalle_venta dv2
                                 JOIN venta v2 ON v2.id_venta = dv2.id_venta
                                WHERE v2.id_cliente = p_id_cliente
                                GROUP BY dv2.id_producto);
    RETURN v_nombre;
EXCEPTION
    WHEN NO_DATA_FOUND THEN
        RETURN 'Sin compras';
    WHEN TOO_MANY_ROWS THEN
        RETURN 'Empate entre varios productos';
END fn_producto_favorito;
/

-- ---------------------------------------------------------------------
-- 6. SP_RESUMEN_CLIENTE (RECORD + VARRAY de RECORD + VARRAY)
--    Llena un RECORD t_resumen_cliente con la información de
--    fidelización del cliente. Lo usan sp_mostrar_resumen_cliente,
--    sp_resumen_cliente_cursor (para la API) y cualquier otro programa.
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE sp_resumen_cliente (
    p_id_cliente IN  cliente.id_cliente%TYPE,
    p_resumen    OUT pkg_farma_tipos.t_resumen_cliente
) IS
    v_categorias pkg_farma_tipos.t_categorias;
BEGIN
    -- Datos del cliente. Si no existe, Oracle lanza NO_DATA_FOUND.
    SELECT c.id_cliente,
           c.nombre || ' ' || c.apellido,
           c.rut,
           nvl(cat.nombre_categoria, 'Sin categoría'),
           nvl(cat.descuento_pct, 0)
      INTO p_resumen.id_cliente,
           p_resumen.nombre_completo,
           p_resumen.rut,
           p_resumen.categoria,
           p_resumen.descuento_pct
      FROM cliente c
      LEFT JOIN categoria_cliente cat ON cat.id_categoria = c.id_categoria
     WHERE c.id_cliente = p_id_cliente;

    SELECT COUNT(*), nvl(SUM(monto_total), 0), MAX(fecha_venta)
      INTO p_resumen.cant_compras, p_resumen.total_comprado, p_resumen.ultima_compra
      FROM venta
     WHERE id_cliente = p_id_cliente;

    -- Reutiliza las funciones anteriores
    p_resumen.ticket_promedio := fn_ticket_promedio(p_id_cliente);
    p_resumen.ultimas_compras := fn_ultimas_compras(p_id_cliente);

    -- Carga las categorías en un VARRAY de RECORD (ordenadas por umbral)
    SELECT id_categoria, nombre_categoria, consumo_minimo, descuento_pct
      BULK COLLECT INTO v_categorias
      FROM categoria_cliente
     ORDER BY consumo_minimo;

    -- La siguiente categoría es la primera cuyo umbral supera lo comprado
    p_resumen.siguiente_categoria := 'Categoría máxima';
    p_resumen.falta_para_subir    := 0;
    FOR i IN 1 .. v_categorias.COUNT LOOP
        IF v_categorias(i).consumo_minimo > p_resumen.total_comprado THEN
            p_resumen.siguiente_categoria := v_categorias(i).nombre;
            p_resumen.falta_para_subir    := v_categorias(i).consumo_minimo - p_resumen.total_comprado;
            EXIT;
        END IF;
    END LOOP;

    -- Tendencia: compara la compra más reciente con la anterior (VARRAY)
    IF p_resumen.ultimas_compras.COUNT < 2 THEN
        p_resumen.tendencia := 'Sin historial';
    ELSIF p_resumen.ultimas_compras(1) > p_resumen.ultimas_compras(2) THEN
        p_resumen.tendencia := 'Al alza';
    ELSIF p_resumen.ultimas_compras(1) < p_resumen.ultimas_compras(2) THEN
        p_resumen.tendencia := 'A la baja';
    ELSE
        p_resumen.tendencia := 'Estable';
    END IF;

EXCEPTION
    WHEN NO_DATA_FOUND THEN
        -- Excepción predefinida transformada en una de negocio con código propio
        raise_application_error(pkg_farma_tipos.c_err_cliente_inexistente,
                                'El cliente ' || p_id_cliente || ' no existe.');
END sp_resumen_cliente;
/

-- ---------------------------------------------------------------------
-- 7. SP_MOSTRAR_RESUMEN_CLIENTE
--    Imprime el RECORD y recorre el VARRAY. Atrapa la excepción de
--    usuario e_cliente_inexistente POR SU NOMBRE (gracias al PRAGMA).
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE sp_mostrar_resumen_cliente (
    p_id_cliente IN cliente.id_cliente%TYPE
) IS
    v_r pkg_farma_tipos.t_resumen_cliente;
BEGIN
    sp_resumen_cliente(p_id_cliente, v_r);

    dbms_output.put_line('==== Resumen de fidelización - cliente ' || v_r.id_cliente || ' ====');
    dbms_output.put_line('Nombre        : ' || v_r.nombre_completo || ' (' || v_r.rut || ')');
    dbms_output.put_line('Categoría     : ' || v_r.categoria || ' | descuento ' || (v_r.descuento_pct * 100) || '%');
    dbms_output.put_line('Compras       : ' || v_r.cant_compras || ' | total $' || v_r.total_comprado
                         || ' | ticket promedio $' || v_r.ticket_promedio);
    dbms_output.put_line('Última compra : ' || nvl(to_char(v_r.ultima_compra, 'DD/MM/YYYY'), '-'));
    IF v_r.falta_para_subir > 0 THEN
        dbms_output.put_line('Próximo nivel : ' || v_r.siguiente_categoria || ' (le faltan $' || v_r.falta_para_subir || ')');
    ELSE
        dbms_output.put_line('Próximo nivel : ' || v_r.siguiente_categoria);
    END IF;
    dbms_output.put_line('Tendencia     : ' || v_r.tendencia);
    dbms_output.put_line('Últimas compras (VARRAY, ' || v_r.ultimas_compras.COUNT || ' de '
                         || v_r.ultimas_compras.LIMIT || '):');
    FOR i IN 1 .. v_r.ultimas_compras.COUNT LOOP
        dbms_output.put_line('   ' || i || ') $' || v_r.ultimas_compras(i));
    END LOOP;
EXCEPTION
    WHEN pkg_farma_tipos.e_cliente_inexistente THEN
        dbms_output.put_line('[AVISO] ' || sqlerrm);
        RAISE;   -- se informa y se propaga al programa que llamó
END sp_mostrar_resumen_cliente;
/

-- ---------------------------------------------------------------------
-- 8. SP_RESUMEN_CLIENTE_CURSOR (para la aplicación / API)
--    Devuelve el mismo resumen como SYS_REFCURSOR de una fila, para
--    que Python (oracledb) lo lea como una consulta normal. El VARRAY
--    se entrega como texto separado por comas (ej: '18500,11400').
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE sp_resumen_cliente_cursor (
    p_id_cliente IN  cliente.id_cliente%TYPE,
    p_cursor     OUT SYS_REFCURSOR
) IS
    v_r       pkg_farma_tipos.t_resumen_cliente;
    v_ultimas VARCHAR2(200);
BEGIN
    sp_resumen_cliente(p_id_cliente, v_r);

    FOR i IN 1 .. v_r.ultimas_compras.COUNT LOOP
        v_ultimas := v_ultimas || CASE WHEN i > 1 THEN ',' END || v_r.ultimas_compras(i);
    END LOOP;

    OPEN p_cursor FOR
        SELECT v_r.id_cliente          AS id_cliente,
               v_r.nombre_completo     AS nombre_completo,
               v_r.rut                 AS rut,
               v_r.categoria           AS categoria,
               v_r.descuento_pct       AS descuento_pct,
               v_r.cant_compras        AS cant_compras,
               v_r.total_comprado      AS total_comprado,
               v_r.ticket_promedio     AS ticket_promedio,
               v_r.ultima_compra       AS ultima_compra,
               v_r.siguiente_categoria AS siguiente_categoria,
               v_r.falta_para_subir    AS falta_para_subir,
               v_r.tendencia           AS tendencia,
               v_ultimas               AS ultimas_compras
          FROM dual;
END sp_resumen_cliente_cursor;
/

-- ---------------------------------------------------------------------
-- 9. SP_REPORTE_FIDELIZACION
--    Cursores explícitos CON parámetros en 3 loops anidados:
--      loop 1: cur_categorias(p_cat)              -> cada categoría
--        loop 2: cur_clientes(p_cat)              -> cada cliente de esa categoría
--          loop 3: cur_compras(p_cli, p_ini, p_fin) -> compras del cliente por producto
--    + 1 cursor SIN parámetros (cur_top) con OPEN / FETCH / CLOSE.
--    Tipos compuestos: RECORD %ROWTYPE (v_fila) y VARRAY de RECORD
--    (v_resumen) para el cuadro final por categoría.
--    Excepciones: e_periodo_invalido y e_categoria_inexistente (usuario),
--    ZERO_DIVIDE y DUP_VAL_ON_INDEX (predefinidas).
--    No hace COMMIT: la transacción la confirma quien lo llama.
--
--    p_id_categoria: NULL = todas, 0 = solo clientes sin categoría,
--                    1..4 = una categoría.
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE sp_reporte_fidelizacion (
    p_desde        IN  DATE,
    p_hasta        IN  DATE,
    p_id_categoria IN  categoria_cliente.id_categoria%TYPE DEFAULT NULL,
    p_filas        OUT NUMBER
) IS
    -- Tipos locales: VARRAY de RECORD para el resumen por categoría
    TYPE t_resumen_cat IS RECORD (
        nombre   categoria_cliente.nombre_categoria%TYPE,
        clientes NUMBER,
        total    NUMBER
    );
    TYPE t_resumenes IS VARRAY(11) OF t_resumen_cat;   -- 10 categorías + "Sin categoría"

    v_fecha_corte   DATE := trunc(p_hasta);
    v_fila          reporte_fidelizacion%ROWTYPE;      -- RECORD con la forma de la tabla
    v_resumen       t_resumenes := t_resumenes();
    v_total_cat     NUMBER;
    v_clientes_cat  NUMBER;
    v_total_general NUMBER := 0;
    v_existe        NUMBER;
    v_pct           NUMBER;
    v_top_nombre    reporte_fidelizacion.nombre_cliente%TYPE;
    v_top_total     reporte_fidelizacion.total_periodo%TYPE;

    -- Cursor 1 (con parámetro): categorías a procesar ("Sin categoría" al final)
    CURSOR cur_categorias (p_cat NUMBER) IS
        SELECT id_categoria, nombre_categoria, consumo_minimo AS orden
          FROM categoria_cliente
         WHERE p_cat IS NULL OR id_categoria = p_cat
        UNION ALL
        SELECT 0, 'Sin categoría', 999999999
          FROM dual
         WHERE p_cat IS NULL OR p_cat = 0
         ORDER BY orden;

    -- Cursor 2 (con parámetro): clientes de una categoría (0 = sin categoría)
    CURSOR cur_clientes (p_cat NUMBER) IS
        SELECT id_cliente, nombre || ' ' || apellido AS nombre_completo, id_categoria
          FROM cliente
         WHERE nvl(id_categoria, 0) = p_cat
         ORDER BY id_cliente;

    -- Cursor 3 (con 3 parámetros): compras de un cliente en el período, por producto
    CURSOR cur_compras (p_cli NUMBER, p_ini DATE, p_fin DATE) IS
        SELECT p.nombre_producto,
               SUM(dv.cantidad) AS unidades,
               SUM(dv.subtotal) AS monto
          FROM venta v
          JOIN detalle_venta dv ON dv.id_venta    = v.id_venta
          JOIN producto      p  ON p.id_producto  = dv.id_producto
         WHERE v.id_cliente  = p_cli
           AND v.fecha_venta >= trunc(p_ini)
           AND v.fecha_venta <  trunc(p_fin) + 1
         GROUP BY p.nombre_producto
         ORDER BY unidades DESC, monto DESC;

    -- Cursor 4 (SIN parámetros): los 3 clientes con mayor compra en el corte
    -- (respeta el filtro de categoría con que se llamó al procedimiento)
    CURSOR cur_top IS
        SELECT nombre_cliente, total_periodo
          FROM reporte_fidelizacion
         WHERE fecha_corte = v_fecha_corte
           AND total_periodo > 0
           AND (p_id_categoria IS NULL OR nvl(id_categoria, 0) = p_id_categoria)
         ORDER BY total_periodo DESC, id_cliente;
BEGIN
    -- Validaciones -> excepciones definidas por el usuario
    IF p_desde IS NULL OR p_hasta IS NULL OR p_desde > p_hasta THEN
        RAISE pkg_farma_tipos.e_periodo_invalido;
    END IF;
    IF nvl(p_id_categoria, 0) <> 0 THEN
        SELECT COUNT(*) INTO v_existe FROM categoria_cliente WHERE id_categoria = p_id_categoria;
        IF v_existe = 0 THEN
            RAISE pkg_farma_tipos.e_categoria_inexistente;
        END IF;
    END IF;

    p_filas := 0;
    dbms_output.put_line('==== Reporte de fidelización ' || to_char(p_desde, 'DD/MM/YYYY')
                         || ' - ' || to_char(p_hasta, 'DD/MM/YYYY') || ' ====');

    -- LOOP 1: categorías
    FOR r_cat IN cur_categorias(p_id_categoria) LOOP
        v_total_cat    := 0;
        v_clientes_cat := 0;
        dbms_output.put_line('Categoría: ' || r_cat.nombre_categoria);

        -- LOOP 2: clientes de la categoría
        FOR r_cli IN cur_clientes(r_cat.id_categoria) LOOP
            v_fila.fecha_corte       := v_fecha_corte;
            v_fila.id_cliente        := r_cli.id_cliente;
            v_fila.fecha_desde       := trunc(p_desde);
            v_fila.id_categoria      := r_cli.id_categoria;
            v_fila.nombre_cliente    := r_cli.nombre_completo;
            v_fila.total_periodo     := 0;
            v_fila.producto_favorito := NULL;
            v_fila.generado_por      := USER;
            v_fila.fecha_generacion  := SYSDATE;

            -- LOOP 3: compras del cliente agrupadas por producto
            FOR r_comp IN cur_compras(r_cli.id_cliente, p_desde, p_hasta) LOOP
                v_fila.total_periodo := v_fila.total_periodo + r_comp.monto;
                -- La 1.ª fila es la de más unidades; si hay empate en unidades, el
                -- cursor desempata por monto (fn_producto_favorito, en cambio,
                -- informa el empate con TOO_MANY_ROWS).
                IF v_fila.producto_favorito IS NULL THEN
                    v_fila.producto_favorito := r_comp.nombre_producto;
                END IF;
            END LOOP;

            SELECT COUNT(*) INTO v_fila.cant_compras
              FROM venta
             WHERE id_cliente  = r_cli.id_cliente
               AND fecha_venta >= trunc(p_desde)
               AND fecha_venta <  trunc(p_hasta) + 1;

            BEGIN
                v_fila.ticket_promedio := round(v_fila.total_periodo / v_fila.cant_compras);
            EXCEPTION
                WHEN ZERO_DIVIDE THEN                          -- cliente sin compras en el período
                    v_fila.ticket_promedio := 0;
            END;

            -- Guarda la fila. Si ya existe el mismo corte, la actualiza.
            BEGIN
                INSERT INTO reporte_fidelizacion VALUES v_fila;
            EXCEPTION
                WHEN DUP_VAL_ON_INDEX THEN
                    UPDATE reporte_fidelizacion
                       SET ROW = v_fila
                     WHERE fecha_corte = v_fila.fecha_corte
                       AND id_cliente  = v_fila.id_cliente;
            END;

            p_filas        := p_filas + 1;
            v_clientes_cat := v_clientes_cat + 1;
            v_total_cat    := v_total_cat + v_fila.total_periodo;

            dbms_output.put_line('   ' || rpad(r_cli.id_cliente || ' ' || r_cli.nombre_completo, 24)
                                 || ' compras: ' || v_fila.cant_compras
                                 || ' | total $' || v_fila.total_periodo
                                 || ' | ticket $' || v_fila.ticket_promedio
                                 || ' | favorito: ' || nvl(v_fila.producto_favorito, '-'));
        END LOOP;

        -- Acumula el resultado de la categoría en el VARRAY de RECORD
        v_resumen.EXTEND;
        v_resumen(v_resumen.COUNT).nombre   := r_cat.nombre_categoria;
        v_resumen(v_resumen.COUNT).clientes := v_clientes_cat;
        v_resumen(v_resumen.COUNT).total    := v_total_cat;
        v_total_general := v_total_general + v_total_cat;
    END LOOP;

    -- Cuadro final: participación de cada categoría (necesita el total general,
    -- por eso los subtotales se guardaron en el VARRAY)
    dbms_output.put_line('---- Participación por categoría (total $' || v_total_general || ') ----');
    FOR i IN 1 .. v_resumen.COUNT LOOP
        BEGIN
            v_pct := round(v_resumen(i).total * 100 / v_total_general, 1);
        EXCEPTION
            WHEN ZERO_DIVIDE THEN
                v_pct := 0;
        END;
        dbms_output.put_line('   ' || rpad(v_resumen(i).nombre, 15) || ' clientes: ' || v_resumen(i).clientes
                             || ' | total $' || v_resumen(i).total || ' | ' || v_pct || '%');
    END LOOP;

    -- Cursor sin parámetros, manejado a mano: OPEN / FETCH / CLOSE y atributos
    dbms_output.put_line('---- Top 3 clientes del período ----');
    OPEN cur_top;
    LOOP
        FETCH cur_top INTO v_top_nombre, v_top_total;
        EXIT WHEN cur_top%NOTFOUND OR cur_top%ROWCOUNT > 3;
        dbms_output.put_line('   ' || cur_top%ROWCOUNT || ') ' || v_top_nombre || ' $' || v_top_total);
    END LOOP;
    IF cur_top%ROWCOUNT = 0 THEN
        dbms_output.put_line('   (sin compras en el período)');
    END IF;
    CLOSE cur_top;

    dbms_output.put_line('Filas guardadas en REPORTE_FIDELIZACION: ' || p_filas);

EXCEPTION
    WHEN pkg_farma_tipos.e_periodo_invalido THEN
        raise_application_error(pkg_farma_tipos.c_err_periodo_invalido,
            'Período inválido: las fechas son obligatorias y "desde" no puede ser posterior a "hasta".');
    WHEN pkg_farma_tipos.e_categoria_inexistente THEN
        raise_application_error(pkg_farma_tipos.c_err_categoria_inexistente,
            'La categoría ' || p_id_categoria || ' no existe.');
    WHEN OTHERS THEN
        IF cur_top%ISOPEN THEN
            CLOSE cur_top;
        END IF;
        RAISE;
END sp_reporte_fidelizacion;
/

-- ---------------------------------------------------------------------
-- Verificación: todos los objetos deben quedar VALID y sin errores
-- ---------------------------------------------------------------------
SELECT object_type, object_name, status
  FROM user_objects
 WHERE object_name IN ('REPORTE_FIDELIZACION', 'PKG_FARMA_TIPOS', 'FN_ULTIMAS_COMPRAS',
                       'FN_TICKET_PROMEDIO', 'FN_PRODUCTO_FAVORITO', 'SP_RESUMEN_CLIENTE',
                       'SP_MOSTRAR_RESUMEN_CLIENTE', 'SP_RESUMEN_CLIENTE_CURSOR',
                       'SP_REPORTE_FIDELIZACION')
 ORDER BY object_type, object_name;

SELECT name, type, line, position, text FROM user_errors ORDER BY name, type, sequence;
