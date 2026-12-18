-- Elimina SOLO lo creado en la Evaluación 3 y en la EFT (03_eft_plsql_nuevo.sql),
-- para volver al estado de la Evaluación 2.
SET SERVEROUTPUT ON;
BEGIN
    FOR r IN (SELECT object_type, object_name FROM user_objects
               WHERE object_type IN ('TABLE', 'PACKAGE', 'PROCEDURE', 'FUNCTION', 'SEQUENCE')
                 AND object_name IN (
                     -- Evaluación 3
                     'FN_RUT_VALIDO','FN_FORMATEAR_RUT','SP_REGISTRAR_CLIENTE',
                     'SP_REGISTRAR_PRODUCTO','SP_CREAR_VENTA','SP_ACTUALIZAR_PRECIO',
                     'SEQ_CLIENTE','SEQ_PRODUCTO',
                     -- EFT (Vicente): 03_eft_plsql_nuevo.sql
                     'SP_REPORTE_FIDELIZACION','SP_RESUMEN_CLIENTE_CURSOR',
                     'SP_MOSTRAR_RESUMEN_CLIENTE','SP_RESUMEN_CLIENTE',
                     'FN_PRODUCTO_FAVORITO','FN_TICKET_PROMEDIO','FN_ULTIMAS_COMPRAS',
                     'PKG_FARMA_TIPOS','REPORTE_FIDELIZACION',
                     -- depende de pkg_farma_tipos desde 05_reutilizacion.sql: si no se borra, queda INVALID
                     'PKG_FIDELIZACION')) LOOP
        IF r.object_type = 'TABLE' THEN
            EXECUTE IMMEDIATE 'DROP TABLE ' || r.object_name || ' CASCADE CONSTRAINTS PURGE';
        ELSE
            EXECUTE IMMEDIATE 'DROP ' || r.object_type || ' ' || r.object_name;
        END IF;
        DBMS_OUTPUT.PUT_LINE('Eliminado: ' || r.object_type || ' ' || r.object_name);
    END LOOP;
    DBMS_OUTPUT.PUT_LINE('AVISO: vuelva a ejecutar CodigoEvaluacion2.txt, luego 01, 03 y 05.');
END;
/
-- AVISO: se borra pkg_fidelizacion (Evaluación 2). Vuelva a ejecutar eval2_scripts/CodigoEvaluacion2.txt
-- para recrearlo y luego 01, 03 y 05.
-- Para limpiar TODO el proyecto use después CodigoParaLimpiarLosDatosQueEjecutamos.txt
-- y, en MongoDB:  mongosh --eval 'db.getSiblingDB("farmasalud").dropDatabase()'
