-- =====================================================================
-- FarmaSalud - Evaluación Parcial 3
-- 01_ingreso_clientes_productos.sql
-- Ejecutar DESPUÉS de ScripEvaluacion2.txt y CodigoEvaluacion2.txt
-- Objetivo: ingresar clientes, productos y ventas SIN usar INSERT directo.
-- =====================================================================
SET SERVEROUTPUT ON;

-- Secuencias: continúan después de los datos de prueba (clientes 101-105,
-- productos 501-504)
CREATE SEQUENCE seq_cliente  START WITH 106 INCREMENT BY 1 NOCACHE;
CREATE SEQUENCE seq_producto START WITH 505 INCREMENT BY 1 NOCACHE;

-- ---------------------------------------------------------------------
-- FN_RUT_VALIDO: valida un RUT chileno con el algoritmo módulo 11.
-- Acepta con o sin puntos/guion. Devuelve 1 (válido) o 0 (inválido).
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_rut_valido (
    p_rut IN VARCHAR2
) RETURN NUMBER IS
    v_limpio  VARCHAR2(12);
    v_cuerpo  VARCHAR2(11);
    v_dv      VARCHAR2(1);
    v_suma    NUMBER := 0;
    v_factor  NUMBER := 2;
    v_resto   NUMBER;
    v_dv_calc VARCHAR2(1);
BEGIN
    IF p_rut IS NULL THEN
        RETURN 0;
    END IF;
    v_limpio := upper(replace(replace(trim(p_rut), '.', ''), '-', ''));
    IF length(v_limpio) < 2 OR NOT regexp_like(v_limpio, '^[0-9]+[0-9K]$') THEN
        RETURN 0;
    END IF;
    v_cuerpo := substr(v_limpio, 1, length(v_limpio) - 1);
    v_dv     := substr(v_limpio, -1);
    FOR i IN REVERSE 1..length(v_cuerpo) LOOP
        v_suma   := v_suma + to_number(substr(v_cuerpo, i, 1)) * v_factor;
        v_factor := CASE WHEN v_factor = 7 THEN 2 ELSE v_factor + 1 END;
    END LOOP;
    v_resto := 11 - MOD(v_suma, 11);
    v_dv_calc := CASE v_resto WHEN 11 THEN '0' WHEN 10 THEN 'K' ELSE to_char(v_resto) END;
    RETURN CASE WHEN v_dv = v_dv_calc THEN 1 ELSE 0 END;
END fn_rut_valido;
/

-- ---------------------------------------------------------------------
-- FN_FORMATEAR_RUT: normaliza a 12.345.678-5 (el formato de la tabla)
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_formatear_rut (
    p_rut IN VARCHAR2
) RETURN VARCHAR2 IS
    v_limpio VARCHAR2(12) := upper(replace(replace(trim(p_rut), '.', ''), '-', ''));
BEGIN
    RETURN to_char(to_number(substr(v_limpio, 1, length(v_limpio) - 1)),
                   'FM999G999G999', 'NLS_NUMERIC_CHARACTERS=''.,''')
           || '-' || substr(v_limpio, -1);
END fn_formatear_rut;
/

-- ---------------------------------------------------------------------
-- SP_REGISTRAR_CLIENTE: reemplaza el INSERT directo en CLIENTE.
--  * valida nombre, apellido y RUT (módulo 11) y evita RUT duplicado
--  * genera el id con seq_cliente
--  * asigna la categoría inicial según fn_categoria_por_monto(0) (Bronce)
--  * deja registro en log_cambio_categoria
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE sp_registrar_cliente (
    p_rut         IN  VARCHAR2,
    p_nombre      IN  VARCHAR2,
    p_apellido    IN  VARCHAR2,
    p_id_cliente  OUT cliente.id_cliente%TYPE
) IS
    v_rut     cliente.rut%TYPE;
    v_cat     categoria_cliente.id_categoria%TYPE;
    v_existe  NUMBER;
BEGIN
    IF trim(p_nombre) IS NULL OR trim(p_apellido) IS NULL THEN
        raise_application_error(-20032, 'Nombre y apellido son obligatorios.');
    END IF;
    IF fn_rut_valido(p_rut) = 0 THEN
        raise_application_error(-20030, 'RUT inválido: ' || nvl(p_rut, '(nulo)'));
    END IF;

    v_rut := fn_formatear_rut(p_rut);

    SELECT COUNT(*) INTO v_existe FROM cliente WHERE rut = v_rut;
    IF v_existe > 0 THEN
        raise_application_error(-20031, 'Ya existe un cliente con el RUT ' || v_rut);
    END IF;

    v_cat := fn_categoria_por_monto(0);
    p_id_cliente := seq_cliente.NEXTVAL;

    INSERT INTO cliente (id_cliente, rut, nombre, apellido, id_categoria)
    VALUES (p_id_cliente, v_rut, trim(p_nombre), trim(p_apellido), v_cat);

    INSERT INTO log_cambio_categoria (id_log, id_cliente, categoria_anterior, categoria_nueva)
    VALUES (seq_log_cat.NEXTVAL, p_id_cliente, NULL, v_cat);

    dbms_output.put_line('[CLIENTE] Registrado ' || p_id_cliente || ' - ' || v_rut);
END sp_registrar_cliente;
/

-- ---------------------------------------------------------------------
-- SP_REGISTRAR_PRODUCTO: reemplaza el INSERT directo en PRODUCTO.
-- (el trigger trg_producto_auditoria deja el registro en log_auditoria)
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE sp_registrar_producto (
    p_nombre       IN  VARCHAR2,
    p_precio       IN  NUMBER,
    p_stock        IN  NUMBER,
    p_id_producto  OUT producto.id_producto%TYPE
) IS
    v_existe NUMBER;
BEGIN
    IF trim(p_nombre) IS NULL THEN
        raise_application_error(-20032, 'El nombre del producto es obligatorio.');
    END IF;
    IF p_precio IS NULL OR p_precio <= 0 OR p_precio <> trunc(p_precio) THEN
        raise_application_error(-20033, 'Precio inválido: debe ser un entero mayor que 0.');
    END IF;
    IF p_stock IS NULL OR p_stock < 0 OR p_stock <> trunc(p_stock) THEN
        raise_application_error(-20034, 'Stock inválido: debe ser un entero mayor o igual a 0.');
    END IF;

    SELECT COUNT(*) INTO v_existe
      FROM producto WHERE upper(nombre_producto) = upper(trim(p_nombre));
    IF v_existe > 0 THEN
        raise_application_error(-20035, 'Ya existe un producto llamado "' || trim(p_nombre) || '".');
    END IF;

    p_id_producto := seq_producto.NEXTVAL;
    INSERT INTO producto (id_producto, nombre_producto, precio, stock)
    VALUES (p_id_producto, trim(p_nombre), p_precio, p_stock);

    dbms_output.put_line('[PRODUCTO] Registrado ' || p_id_producto || ' - ' || trim(p_nombre));
END sp_registrar_producto;
/

-- ---------------------------------------------------------------------
-- SP_CREAR_VENTA: abre una venta sin INSERT directo (usa seq_venta).
-- Las líneas se agregan con sp_registrar_detalle_venta (Evaluación 2).
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE sp_crear_venta (
    p_id_cliente IN  cliente.id_cliente%TYPE,
    p_id_venta   OUT venta.id_venta%TYPE
) IS
    v_existe NUMBER;
BEGIN
    SELECT COUNT(*) INTO v_existe FROM cliente WHERE id_cliente = p_id_cliente;
    IF v_existe = 0 THEN
        raise_application_error(-20036, 'El cliente ' || p_id_cliente || ' no existe.');
    END IF;
    p_id_venta := seq_venta.NEXTVAL;
    INSERT INTO venta (id_venta, id_cliente) VALUES (p_id_venta, p_id_cliente);
END sp_crear_venta;
/

-- ---------------------------------------------------------------------
-- SP_ACTUALIZAR_PRECIO: cambia el precio (dispara trg_producto_hist_precio)
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE sp_actualizar_precio (
    p_id_producto IN producto.id_producto%TYPE,
    p_precio      IN NUMBER
) IS
BEGIN
    UPDATE producto SET precio = p_precio WHERE id_producto = p_id_producto;
    IF SQL%ROWCOUNT = 0 THEN
        raise_application_error(-20003, 'El producto ' || p_id_producto || ' no existe.');
    END IF;
END sp_actualizar_precio;
/

SELECT object_type, object_name, status FROM user_objects
 WHERE object_name IN ('FN_RUT_VALIDO','FN_FORMATEAR_RUT','SP_REGISTRAR_CLIENTE',
                       'SP_REGISTRAR_PRODUCTO','SP_CREAR_VENTA','SP_ACTUALIZAR_PRECIO')
 ORDER BY object_name;

SELECT name, type, line, text FROM user_errors ORDER BY name, sequence;
