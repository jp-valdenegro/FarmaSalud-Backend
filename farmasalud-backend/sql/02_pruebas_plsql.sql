-- Pruebas de los nuevos objetos directamente en SQL Developer (sin Python/Mongo)
SET SERVEROUTPUT ON;

-- 1) Validador de RUT
SELECT fn_rut_valido('17.654.321-3') AS valido, fn_rut_valido('11.111.111-2') AS invalido,
       fn_formatear_rut('176543213') AS formateado FROM dual;

-- 2) Cliente y producto nuevos SIN insert directo
DECLARE
    v_cli  NUMBER;
    v_prod NUMBER;
    v_vta  NUMBER;
BEGIN
    sp_registrar_cliente('19.876.543-0', 'Javiera', 'Pinto', v_cli);
    sp_registrar_producto('Omeprazol 20mg (28 caps)', 5200, 90, v_prod);
    sp_crear_venta(v_cli, v_vta);
    sp_registrar_detalle_venta(v_vta, v_prod, 3);
    COMMIT;
    DBMS_OUTPUT.PUT_LINE('Cliente=' || v_cli || ' Producto=' || v_prod || ' Venta=' || v_vta);
END;
/

-- 3) Errores esperados
DECLARE v NUMBER; BEGIN
    sp_registrar_cliente('11.111.111-2', 'X', 'Y', v);
EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('ESPERADO (RUT inválido): ' || SQLERRM); END;
/
DECLARE v NUMBER; BEGIN
    sp_registrar_cliente('19.876.543-0', 'Repetido', 'Y', v);
EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('ESPERADO (RUT duplicado): ' || SQLERRM); END;
/
DECLARE v NUMBER; BEGIN
    sp_registrar_producto('omeprazol 20mg (28 caps)', 100, 1, v);
EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('ESPERADO (producto duplicado): ' || SQLERRM); END;
/
DECLARE v NUMBER; BEGIN
    sp_registrar_producto('Producto X', -5, 1, v);
EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('ESPERADO (precio inválido): ' || SQLERRM); END;
/
DECLARE v NUMBER; BEGIN
    sp_crear_venta(99999, v);
EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('ESPERADO (cliente inexistente): ' || SQLERRM); END;
/

-- 4) Verificación
SELECT id_cliente, rut, nombre, apellido, id_categoria FROM cliente ORDER BY id_cliente;
SELECT id_producto, nombre_producto, precio, stock FROM producto ORDER BY id_producto;
SELECT id_log, tabla, operacion, detalle FROM log_auditoria ORDER BY id_log;
