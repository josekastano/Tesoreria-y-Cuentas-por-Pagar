--------------------------------------------------------------------------------------------------------------------------------------
-- LIMPIEZA DE VERSIONES ANTERIORES
-- Borra todas las funciones de este archivo (cualquier firma) y las que ya no existen:
--   fun_delete_motivos_rechazo: la tabla pasó a tab_codigos_respuesta_banco.
--   fun_delete_tipos_pago: tab_tipos_pago ya no existe; el tipo del archivo plano sale de su tabla de detalle.
--------------------------------------------------------------------------------------------------------------------------------------
DO $$
DECLARE r RECORD;
BEGIN
    FOR r IN SELECT oid::regprocedure AS fn
               FROM pg_proc
              WHERE proname IN ('fun_delete_motivos_rechazo',
                                'fun_delete_tipos_pago',
                                'fun_delete_festivos',
                                'fun_delete_enc_caja_menor',
                                'fun_delete_ctas_empresa',
                                'fun_delete_bancoxprov',
                                'fun_delete_enc_cronopagos',
                                'fun_delete_det_cronopagos',
                                'fun_delete_codigos_respuesta_banco',
                                'fun_delete_bancos',
                                'fun_devolver_nomina_tesoreria',
                                'fun_devolver_cxp_nomina',
                                'fun_delete_det_cronopagos_nomina',
                                'fun_anular_archivo_nomina',
                                'fun_devolver_inversion_tesoreria') LOOP
        EXECUTE 'DROP FUNCTION ' || r.fn;
    END LOOP;
END $$;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE DELETE LÓGICO DE FESTIVOS
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_delete_festivos (wid_festivo     tab_festivos.id_festivo%TYPE) RETURNS BOOLEAN AS
$BODY$
BEGIN

-- VALIDAR QUE EL ID DEL FESTIVO NO SEA NULO
    IF wid_festivo IS NULL THEN
        RAISE EXCEPTION 'El ID del festivo no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL FESTIVO EXISTA Y NO ESTÉ YA BORRADO
    IF NOT EXISTS (SELECT 1 FROM tab_festivos WHERE id_festivo = wid_festivo AND ind_borrado = FALSE) THEN
        RAISE EXCEPTION 'El festivo % no existe o ya se encuentra inactivo.', wid_festivo;
    END IF;

-- SI TODO VA BIEN, SE BORRA LÓGICAMENTE EN tab_festivos
    UPDATE tab_festivos
    SET    ind_borrado = TRUE
    WHERE  id_festivo  = wid_festivo;

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE CIERRE DE CAJA MENOR
-- CORRECCIÓN: se bloquea la fila (FOR UPDATE) para que no entre un movimiento
-- nuevo entre la validación de pendientes y el cierre.
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_delete_enc_caja_menor (wid_caja_menor      tab_enc_caja_menor.id_caja_menor%TYPE) RETURNS BOOLEAN AS
$BODY$

DECLARE
    wmovs_sin_resolver  INTEGER;
    wcaja_activa        tab_enc_caja_menor.ind_estado_caja_m%TYPE;

BEGIN

-- VALIDAR QUE EL ID DE LA CAJA MENOR NO SEA NULO
    IF wid_caja_menor IS NULL THEN
        RAISE EXCEPTION 'El ID de la caja menor no puede ser nulo.';
    END IF;

-- VALIDAR QUE LA CAJA MENOR EXISTA Y ESTÉ ACTIVA (SE BLOQUEA LA FILA)
    SELECT ind_estado_caja_m INTO wcaja_activa
    FROM   tab_enc_caja_menor
    WHERE  id_caja_menor = wid_caja_menor
    FOR UPDATE;

    IF NOT FOUND OR wcaja_activa IS NOT TRUE THEN
        RAISE EXCEPTION 'La caja menor % no existe o ya fue cerrada.', wid_caja_menor;
    END IF;

-- VALIDAR QUE NO EXISTAN MOVIMIENTOS SIN RESOLVER (PENDIENTES O APROBADOS, AÚN NO REEMBOLSADOS)
    SELECT COUNT(id_movimiento) INTO wmovs_sin_resolver
    FROM   tab_det_caja_menor
    WHERE  id_caja_menor = wid_caja_menor AND ind_estado IN (1, 2);

    IF wmovs_sin_resolver > 0 THEN
        RAISE EXCEPTION 'La caja menor % tiene % movimiento(s) sin reembolsar. Debe reembolsarlos antes de cerrar la caja.', wid_caja_menor, wmovs_sin_resolver;
    END IF;

-- SI TODO VA BIEN, SE CIERRA LA CAJA EN tab_enc_caja_menor
    UPDATE tab_enc_caja_menor
    SET    fecha_cierre      = CURRENT_DATE,
           ind_estado_caja_m = FALSE
    WHERE  id_caja_menor     = wid_caja_menor;

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;


--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE DELETE LÓGICO DE CUENTAS DE LA EMPRESA
-- NOTA: No se permite borrar si la cuenta está siendo usada en un archivo plano
--       que aún no ha sido generado (ind_generado = FALSE).
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_delete_ctas_empresa (wid_empresa     tab_ctas_empresa.id_empresa%TYPE,
                                                    wcta_empresa    tab_ctas_empresa.cta_empresa%TYPE) RETURNS BOOLEAN AS
$BODY$
BEGIN

    IF wid_empresa IS NULL THEN
        RAISE EXCEPTION 'El ID de la empresa no puede ser nulo.';
    END IF;

    IF wcta_empresa IS NULL THEN
        RAISE EXCEPTION 'El número de cuenta de la empresa no puede ser nulo.';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM tab_ctas_empresa WHERE id_empresa = wid_empresa AND cta_empresa = wcta_empresa AND ind_borrado = FALSE) THEN
        RAISE EXCEPTION 'La cuenta % de la empresa % no existe o ya se encuentra inactiva.', wcta_empresa, wid_empresa;
    END IF;

-- VALIDAR QUE LA CUENTA NO SEA LA DE ORIGEN DE UN ARCHIVO PLANO PENDIENTE (NO GENERADO)
    IF EXISTS (SELECT 1 FROM tab_enc_archivo_plano
                WHERE id_empresa   = wid_empresa
                  AND cta_empresa  = wcta_empresa
                  AND ind_generado = FALSE) THEN
        RAISE EXCEPTION 'La cuenta % de la empresa % está siendo usada en un archivo plano pendiente y no puede ser borrada.', wcta_empresa, wid_empresa;
    END IF;

    UPDATE tab_ctas_empresa
    SET    ind_borrado  = TRUE
    WHERE  id_empresa   = wid_empresa AND cta_empresa = wcta_empresa;

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE DELETE LÓGICO DE BANCOS POR PROVEEDORES
-- NOTA: No se permite borrar si la cuenta está siendo usada en un archivo plano
--       que aún no ha sido generado (ind_generado = FALSE).
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_delete_bancoxprov (wid_proveedor     tab_bancoxprov.id_proveedor%TYPE,
                                                   wcta_proveedor    tab_bancoxprov.cta_proveedor%TYPE) RETURNS BOOLEAN AS
$BODY$
BEGIN

-- VALIDAR QUE EL ID DEL PROVEEDOR NO SEA NULO
    IF wid_proveedor IS NULL THEN
        RAISE EXCEPTION 'El ID del proveedor no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL NÚMERO DE CUENTA NO SEA NULO
    IF wcta_proveedor IS NULL THEN
        RAISE EXCEPTION 'El número de cuenta del proveedor no puede ser nulo.';
    END IF;

-- VALIDAR QUE LA CUENTA EXISTA Y NO ESTÉ YA BORRADA
    IF NOT EXISTS (SELECT 1 FROM tab_bancoxprov WHERE id_proveedor = wid_proveedor AND cta_proveedor = wcta_proveedor AND ind_borrado = FALSE) THEN
        RAISE EXCEPTION 'La cuenta % del proveedor % no existe o ya se encuentra inactiva.', wcta_proveedor, wid_proveedor;
    END IF;

-- VALIDAR QUE LA CUENTA NO ESTÉ SIENDO USADA EN UN ARCHIVO PLANO PENDIENTE (NO GENERADO)
    IF EXISTS (SELECT 1 FROM   tab_det_archivo_plano AS a, tab_enc_archivo_plano AS b 
               WHERE  a.id_archivo_plano = b.id_archivo_plano
               AND    a.id_proveedor  = wid_proveedor
               AND    a.cta_proveedor = wcta_proveedor
               AND    b.ind_generado = FALSE) THEN
        RAISE EXCEPTION 'La cuenta % del proveedor % está siendo usada en un archivo plano pendiente y no puede ser borrada.', wcta_proveedor, wid_proveedor;
    END IF;

-- SI TODO VA BIEN, SE BORRA LÓGICAMENTE EN tab_bancoxprov
    UPDATE tab_bancoxprov
    SET    ind_borrado   = TRUE
    WHERE  id_proveedor  = wid_proveedor AND cta_proveedor = wcta_proveedor;

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE DELETE LÓGICO DE ENCABEZADO DE CRONOGRAMA DE PAGOS
-- (01-dic) Antes no se podía eliminar un cronograma que tuviera cuotas, y
--       tampoco se le podía quitar la última cuota: quedaba sin salida. Ahora:
--       - Si ninguna de sus cuotas o nóminas está en un archivo plano, se
--         eliminan sus líneas (las cuotas y las nóminas vuelven a quedar
--         pendientes por programar) y el cronograma se marca como borrado.
--       - Si alguna cuota o nómina ya está en un archivo plano, no se elimina:
--         es un pago en proceso.
--       Los mensajes nombran el cronograma por su nombre y número.
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_delete_enc_cronopagos (wid_cronograma     tab_enc_cronopagos.id_cronograma%TYPE) RETURNS BOOLEAN AS
$BODY$
DECLARE wnom_cronograma  tab_enc_cronopagos.nom_cronograma%TYPE;
        wcant            INTEGER;
        warchivos        TEXT;
BEGIN

    IF wid_cronograma IS NULL THEN
        RAISE EXCEPTION 'Debe indicar el cronograma que desea eliminar.';
    END IF;

    SELECT nom_cronograma INTO wnom_cronograma
      FROM tab_enc_cronopagos
     WHERE id_cronograma = wid_cronograma
       AND ind_borrado   = FALSE
       FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'El cronograma #% no existe o ya fue eliminado.', wid_cronograma;
    END IF;

-- CUOTAS EN ARCHIVOS PLANOS: pago en proceso, no se puede eliminar
    SELECT COUNT(id_archivo_plano), string_agg(DISTINCT '#' || id_archivo_plano::TEXT, ', ')
      INTO wcant, warchivos
      FROM tab_det_archivo_plano
     WHERE id_cronograma = wid_cronograma;

    IF wcant > 0 THEN
        RAISE EXCEPTION 'No es posible eliminar el cronograma «%» (#%) porque % de sus cuotas ya forma% parte del archivo plano %. Un cronograma con pagos en proceso no puede eliminarse.',
            wnom_cronograma, wid_cronograma, wcant, CASE WHEN wcant = 1 THEN '' ELSE 'n' END, warchivos;
    END IF;

-- (cxp-nomina 30-nov) NÓMINAS EN ARCHIVOS PLANOS: pago en proceso, no se puede eliminar
    SELECT COUNT(DISTINCT id_cxp_nomina), string_agg(DISTINCT '#' || id_archivo_plano::TEXT, ', ')
      INTO wcant, warchivos
      FROM tab_det_archivo_nomina
     WHERE id_cronograma = wid_cronograma;

    IF wcant > 0 THEN
        RAISE EXCEPTION 'No es posible eliminar el cronograma «%» (#%) porque % de sus nóminas ya forma% parte del archivo plano %. Un cronograma con pagos en proceso no puede eliminarse.',
            wnom_cronograma, wid_cronograma, wcant, CASE WHEN wcant = 1 THEN '' ELSE 'n' END, warchivos;
    END IF;

-- (01-dic) Sus cuotas y nóminas salen del cronograma y vuelven a quedar
-- pendientes por programar (trg_calcular_total_cronograma y
-- trg_calcular_total_cronograma_nomina recalculan el total).
-- (09-dic) Una cuota que quedó pagada con notas crédito ya no se puede quitar
    IF EXISTS (SELECT 1 FROM tab_det_cronopagos d
                 JOIN tab_cuotasxfactura c ON c.id_factura = d.id_factura AND c.id_cuota = d.id_cuota
                WHERE d.id_cronograma = wid_cronograma AND c.ind_pagada = TRUE) THEN
        RAISE EXCEPTION 'No es posible eliminar el cronograma «%» (#%) porque tiene cuotas que ya quedaron pagadas con notas crédito.', wnom_cronograma, wid_cronograma;
    END IF;
-- (09-dic) Las notas crédito de sus cuotas vuelven a quedar por aplicar
    PERFORM fun_liberar_nc_compro(wid_cronograma, NULL, NULL, COALESCE(fun_usuario_erp(), 'SISTEMA'), 'Se eliminó el cronograma');
    DELETE FROM tab_det_cronopagos        WHERE id_cronograma = wid_cronograma;
    DELETE FROM tab_det_cronopagos_nomina WHERE id_cronograma = wid_cronograma;

    UPDATE tab_enc_cronopagos
    SET    ind_borrado    = TRUE
    WHERE  id_cronograma  = wid_cronograma;

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE DELETE FÍSICO DE UNA LÍNEA DE DETALLE DE CRONOGRAMA DE PAGOS
-- NOTA: tab_det_cronopagos NO tiene ind_borrado, por lo que el borrado es FÍSICO (DELETE).
--       Solo se permite borrar detalle de un cronograma ACTIVO, que esté PENDIENTE (no pagado)
--       y que no tenga archivos planos GENERADOS. La cuota a borrar tampoco puede estar en
--       ningún archivo plano. total_a_pagar lo recalcula trg_calcular_total_cronograma.
--
--       REGLA ADICIONAL: un cronograma debe conservar SIEMPRE al menos una cuota. Por eso
--       no se permite eliminar la última línea de detalle (si tiene 2 puedes borrar 1, pero
--       no las 2). Para dejar el cronograma sin detalle, se debe eliminar el cronograma completo.
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_delete_det_cronopagos (wid_cronograma  tab_det_cronopagos.id_cronograma%TYPE,
                                                      wid_factura     tab_det_cronopagos.id_factura%TYPE,
                                                      wid_cuota       tab_det_cronopagos.id_cuota%TYPE) RETURNS BOOLEAN AS
$BODY$
BEGIN

    IF wid_cronograma IS NULL OR wid_factura IS NULL OR wid_cuota IS NULL THEN
        RAISE EXCEPTION 'El ID del cronograma, la factura y la cuota no pueden ser nulos.';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM tab_enc_cronopagos WHERE id_cronograma = wid_cronograma AND ind_borrado = FALSE) THEN
        RAISE EXCEPTION 'El cronograma % no existe o se encuentra inactivo.', wid_cronograma;
    END IF;

    IF EXISTS (SELECT 1 FROM tab_enc_cronopagos WHERE id_cronograma = wid_cronograma AND ind_estado = TRUE) THEN
        RAISE EXCEPTION 'El cronograma % ya se encuentra pagado y su detalle no puede ser modificado.', wid_cronograma;
    END IF;

-- VALIDAR QUE EL CRONOGRAMA NO TENGA CUOTAS EN ARCHIVOS PLANOS YA GENERADOS
    IF EXISTS (SELECT 1
                 FROM tab_det_archivo_plano d
                 JOIN tab_enc_archivo_plano e ON e.id_archivo_plano = d.id_archivo_plano
                WHERE d.id_cronograma = wid_cronograma
                  AND e.ind_generado  = TRUE) THEN
        RAISE EXCEPTION 'El cronograma % tiene archivos planos generados y su detalle no puede ser modificado.', wid_cronograma;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM tab_det_cronopagos WHERE id_cronograma = wid_cronograma AND id_factura = wid_factura AND id_cuota = wid_cuota) THEN
        RAISE EXCEPTION 'La cuota % de la factura % no existe en el detalle del cronograma %.', wid_cuota, wid_factura, wid_cronograma;
    END IF;

-- VALIDAR QUE ESA CUOTA NO ESTÉ EN NINGÚN ARCHIVO PLANO (aunque no esté generado)
    IF EXISTS (SELECT 1 FROM tab_det_archivo_plano
                WHERE id_cronograma = wid_cronograma
                  AND id_factura    = wid_factura
                  AND id_cuota      = wid_cuota) THEN
        RAISE EXCEPTION 'La cuota % de la factura % está en un archivo plano. Quítela del archivo antes de sacarla del cronograma.', wid_cuota, wid_factura;
    END IF;

-- (cxp-nomina 30-nov) Las nóminas programadas también cuentan como líneas del cronograma
    IF (SELECT COUNT(id_cronograma) FROM tab_det_cronopagos        WHERE id_cronograma = wid_cronograma)
     + (SELECT COUNT(id_cronograma) FROM tab_det_cronopagos_nomina WHERE id_cronograma = wid_cronograma) <= 1 THEN
        RAISE EXCEPTION 'No es posible quitar la única cuota del cronograma #%. Un cronograma debe conservar al menos un pago; si ya no lo necesita, elimínelo completo desde la lista de cronogramas.', wid_cronograma;
    END IF;

-- (09-dic) Una cuota que quedó pagada con notas crédito ya no se puede quitar
    IF EXISTS (SELECT 1 FROM tab_cuotasxfactura
                WHERE id_factura = wid_factura AND id_cuota = wid_cuota AND ind_pagada = TRUE) THEN
        RAISE EXCEPTION 'La cuota % de la factura % ya quedó pagada (con notas crédito) y no se puede quitar del cronograma.', wid_cuota, wid_factura;
    END IF;
-- (09-dic) Sus notas crédito vuelven a quedar por aplicar
    PERFORM fun_liberar_nc_compro(wid_cronograma, wid_factura, wid_cuota, COALESCE(fun_usuario_erp(), 'SISTEMA'), 'Se quitó la cuota del cronograma');
-- SE BORRA LA LÍNEA (trg_calcular_total_cronograma recalcula total_a_pagar)
    DELETE FROM tab_det_cronopagos
    WHERE  id_cronograma = wid_cronograma
    AND    id_factura    = wid_factura
    AND    id_cuota      = wid_cuota;

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE DELETE LÓGICO DE CÓDIGOS DE RESPUESTA DEL BANCO
-- NOTA: Es lógico para no romper los pagos que ya usan el código.
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_delete_codigos_respuesta_banco (wid_codigo      tab_codigos_respuesta_banco.id_codigo%TYPE,
                                                               wid_banco       tab_codigos_respuesta_banco.id_banco%TYPE) RETURNS BOOLEAN AS
$BODY$
BEGIN

-- VALIDAR QUE LOS CAMPOS NO SEAN NULOS
    IF wid_codigo IS NULL OR wid_banco IS NULL THEN
        RAISE EXCEPTION 'El código de respuesta y el banco no pueden ser nulos.';
    END IF;

-- VALIDAR QUE EL CÓDIGO EXISTA Y NO ESTÉ YA BORRADO
    IF NOT EXISTS (SELECT 1 FROM tab_codigos_respuesta_banco
                    WHERE id_codigo = wid_codigo AND id_banco = wid_banco AND ind_borrado = FALSE) THEN
        RAISE EXCEPTION 'El código % del banco % no existe o ya se encuentra inactivo.', wid_codigo, wid_banco;
    END IF;

-- SI TODO VA BIEN, SE BORRA LÓGICAMENTE
    UPDATE tab_codigos_respuesta_banco
    SET    ind_borrado = TRUE
    WHERE  id_codigo   = wid_codigo
      AND  id_banco    = wid_banco;

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE DELETE LÓGICO DE BANCOS
-- NOTA: Esta función cambia ind_borrado de FALSE a TRUE (borrado lógico). No se permite
--       borrar un banco que esté siendo usado en cuentas activas de la empresa o de
--       proveedores.
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_delete_bancos (wid_banco     tab_bancos.id_banco%TYPE) RETURNS BOOLEAN AS
$BODY$
BEGIN

-- VALIDAR QUE EL ID DEL BANCO NO SEA NULO
    IF wid_banco IS NULL THEN
        RAISE EXCEPTION 'El ID del banco no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL BANCO EXISTA Y NO ESTÉ YA BORRADO
    IF NOT EXISTS (SELECT 1 FROM tab_bancos WHERE id_banco = wid_banco AND ind_borrado = FALSE) THEN
        RAISE EXCEPTION 'El banco % no existe o ya se encuentra borrado.', wid_banco;
    END IF;

-- VALIDAR QUE EL BANCO NO ESTÉ SIENDO USADO EN CUENTAS ACTIVAS DE LA EMPRESA
    IF EXISTS (SELECT 1 FROM tab_ctas_empresa WHERE id_banco = wid_banco AND ind_borrado = FALSE) THEN
        RAISE EXCEPTION 'El banco % está asociado a cuentas activas de la empresa y no puede ser borrado.', wid_banco;
    END IF;

-- VALIDAR QUE EL BANCO NO ESTÉ SIENDO USADO EN CUENTAS ACTIVAS DE PROVEEDORES
    IF EXISTS (SELECT 1 FROM tab_bancoxprov WHERE id_banco = wid_banco AND ind_borrado = FALSE) THEN
        RAISE EXCEPTION 'El banco % está asociado a cuentas activas de proveedores y no puede ser borrado.', wid_banco;
    END IF;

-- SI TODO VA BIEN, SE BORRA LÓGICAMENTE EN tab_bancos
    UPDATE tab_bancos
    SET    ind_borrado = TRUE
    WHERE  id_banco    = wid_banco;

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN: DEVOLVER UNA CUENTA POR PAGAR DE NÓMINA A GESTIÓN HUMANA   (cxp-nomina 30-nov)
-- La usa Cuentas por pagar → Nómina → "Devolver a Gestión Humana".
-- Solo mientras la nómina esté PENDIENTE (sin cronograma). Si ya está en un
-- cronograma, primero se quita de él (y si tiene archivo plano sin descargar,
-- primero se anula el archivo).
-- - El motivo es obligatorio: lo verá Gestión Humana.
-- - Los empleados vuelven a quedar como estaban: 0 (sin enviar), o 3 si en un
--   envío anterior el banco los había rechazado. Así Nómina puede volver a
--   liquidar y enviar.
-- - Se borran las líneas (apuntan a tab_nomina y no dejarían volver a
--   liquidar). El encabezado se queda con la foto del envío, quién y cuándo
--   la devolvió y el motivo; la auditoría guarda las líneas borradas.
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_devolver_cxp_nomina (wid_cxp_nomina   tab_enc_cxp_nomina.id_cxp_nomina%TYPE,
                                                    wobs_devolucion  tab_enc_cxp_nomina.obs_devolucion%TYPE) RETURNS BOOLEAN AS
$BODY$
DECLARE wcxp            RECORD;
        wid_cronograma  tab_det_cronopagos_nomina.id_cronograma%TYPE;
        wobs            tab_enc_cxp_nomina.obs_devolucion%TYPE;
BEGIN

    IF wid_cxp_nomina IS NULL THEN
        RAISE EXCEPTION 'El ID de la nómina por pagar no puede ser nulo.';
    END IF;

    wobs := TRIM(COALESCE(wobs_devolucion, ''));

    IF LENGTH(wobs) < 5 THEN
        RAISE EXCEPTION 'Escriba el motivo de la devolución (mínimo 5 caracteres): Gestión Humana lo necesita para corregir.';
    END IF;

    IF LENGTH(wobs) > 200 THEN
        RAISE EXCEPTION 'El motivo de la devolución no puede superar 200 caracteres.';
    END IF;

-- FORMATO: lista blanca de caracteres (mismo patrón 'texto' que erp_lib en PHP y JS)
    IF wobs !~ '^[A-Za-zÁÉÍÓÚáéíóúÑñÜü0-9 \n\r.,;:¿?¡!()"''%/-]+$' THEN
        RAISE EXCEPTION 'El motivo solo admite letras, números, espacios y los signos . , ; : ¿ ? ¡ ! ( ) - " '' %% /';
    END IF;

    SELECT nom_cxp_nomina, ind_devuelta INTO wcxp
      FROM tab_enc_cxp_nomina
     WHERE id_cxp_nomina = wid_cxp_nomina
       FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'La nómina por pagar % no existe.', wid_cxp_nomina;
    END IF;

    IF wcxp.ind_devuelta THEN
        RAISE EXCEPTION 'La nómina % ya fue devuelta a Gestión Humana.', wcxp.nom_cxp_nomina;
    END IF;

-- SOLO SI NO ESTÁ EN UN CRONOGRAMA
    SELECT id_cronograma INTO wid_cronograma
      FROM tab_det_cronopagos_nomina
     WHERE id_cxp_nomina = wid_cxp_nomina;

    IF FOUND THEN
        RAISE EXCEPTION 'La nómina % está programada en el cronograma %. Quítela del cronograma antes de devolverla.',
            wcxp.nom_cxp_nomina, wid_cronograma;
    END IF;

-- EMPLEADOS: vuelven a 0, o a 3 si ya tenían un rechazo del banco
    UPDATE tab_nomina n
       SET estado_pago = CASE WHEN EXISTS (SELECT 1 FROM tab_pagos_nomina p
                                            WHERE p.ano_nomina  = n.ano_nomina
                                              AND p.mes_nomina  = n.mes_nomina
                                              AND p.val_periodo = n.val_periodo
                                              AND p.id_empleado = n.id_empleado
                                              AND p.estado_pago = 3)
                              THEN 3 ELSE 0 END,
           id_archivo_plano = NULL
      FROM tab_enc_cxp_nomina e
      JOIN tab_det_cxp_nomina d ON d.id_cxp_nomina = e.id_cxp_nomina
     WHERE e.id_cxp_nomina = wid_cxp_nomina
       AND n.ano_nomina    = e.ano_nomina
       AND n.mes_nomina    = e.mes_nomina
       AND n.val_periodo   = e.val_periodo
       AND n.id_empleado   = d.id_empleado
       AND n.estado_pago   = 1;

    DELETE FROM tab_det_cxp_nomina WHERE id_cxp_nomina = wid_cxp_nomina;

    UPDATE tab_enc_cxp_nomina
       SET ind_devuelta          = TRUE,
           fec_devolucion        = CURRENT_TIMESTAMP,
           id_usuario_devolucion = fun_usuario_erp(),
           obs_devolucion        = wobs
     WHERE id_cxp_nomina = wid_cxp_nomina;

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE DELETE: QUITAR UNA NÓMINA DE UN CRONOGRAMA (borrado físico)   (cxp-nomina 30-nov)
-- Solo de un cronograma pendiente y si la nómina no tiene archivo plano (si lo
-- tiene y no se ha descargado, primero se anula el archivo). La nómina vuelve
-- a quedar PENDIENTE: se puede programar en otro cronograma o devolver.
-- Igual que con las cuotas, el cronograma debe conservar al menos un pago.
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_delete_det_cronopagos_nomina (wid_cronograma  tab_det_cronopagos_nomina.id_cronograma%TYPE,
                                                             wid_cxp_nomina  tab_det_cronopagos_nomina.id_cxp_nomina%TYPE) RETURNS BOOLEAN AS
$BODY$
DECLARE wcrono          RECORD;
        wid_archivo     tab_det_archivo_nomina.id_archivo_plano%TYPE;
        wind_generado   tab_enc_archivo_plano.ind_generado%TYPE;
BEGIN

    IF wid_cronograma IS NULL OR wid_cxp_nomina IS NULL THEN
        RAISE EXCEPTION 'El ID del cronograma y el de la nómina no pueden ser nulos.';
    END IF;

    SELECT ind_estado, ind_borrado INTO wcrono
      FROM tab_enc_cronopagos
     WHERE id_cronograma = wid_cronograma;

    IF NOT FOUND OR wcrono.ind_borrado THEN
        RAISE EXCEPTION 'El cronograma % no existe o se encuentra inactivo.', wid_cronograma;
    END IF;

    IF wcrono.ind_estado THEN
        RAISE EXCEPTION 'El cronograma % ya se encuentra pagado y su detalle no puede ser modificado.', wid_cronograma;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM tab_det_cronopagos_nomina
                    WHERE id_cronograma = wid_cronograma
                      AND id_cxp_nomina = wid_cxp_nomina) THEN
        RAISE EXCEPTION 'La nómina % no está en el cronograma %.', wid_cxp_nomina, wid_cronograma;
    END IF;

-- NO SI YA TIENE ARCHIVO PLANO
    SELECT d.id_archivo_plano, e.ind_generado INTO wid_archivo, wind_generado
      FROM tab_det_archivo_nomina d
      JOIN tab_enc_archivo_plano  e ON e.id_archivo_plano = d.id_archivo_plano
     WHERE d.id_cronograma = wid_cronograma
       AND d.id_cxp_nomina = wid_cxp_nomina
     LIMIT 1;

    IF FOUND THEN
        IF wind_generado THEN
            RAISE EXCEPTION 'La nómina ya se envió al banco en el archivo plano % y no se puede quitar del cronograma.', wid_archivo;
        END IF;
        RAISE EXCEPTION 'La nómina está en el archivo plano %. Anule el archivo antes de quitarla del cronograma.', wid_archivo;
    END IF;

-- EL CRONOGRAMA DEBE CONSERVAR AL MENOS UN PAGO (cuota o nómina)
    IF (SELECT COUNT(id_cronograma) FROM tab_det_cronopagos        WHERE id_cronograma = wid_cronograma)
     + (SELECT COUNT(id_cronograma) FROM tab_det_cronopagos_nomina WHERE id_cronograma = wid_cronograma) <= 1 THEN
        RAISE EXCEPTION 'No se puede quitar el último pago del cronograma %. Un cronograma debe conservar al menos un pago; si desea dejarlo vacío, elimine el cronograma completo.', wid_cronograma;
    END IF;

-- trg_calcular_total_cronograma_nomina recalcula total_a_pagar
    DELETE FROM tab_det_cronopagos_nomina
     WHERE id_cronograma = wid_cronograma
       AND id_cxp_nomina = wid_cxp_nomina;

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE DELETE: ANULAR UN ARCHIVO PLANO DE NÓMINA (borrado físico del archivo)   (cxp-nomina 30-nov)
-- Reemplaza a fun_devolver_nomina_tesoreria. Solo mientras Tesorería no lo
-- haya descargado (ind_generado = FALSE).
-- - Archivo creado desde un cronograma (el flujo nuevo): se borra y la
--   nómina vuelve a quedar PROGRAMADA en su cronograma, lista para generar
--   otro archivo (otra cuenta de origen, otra fecha...). Los empleados siguen
--   enviados a Tesorería. Devuelve 'CRONOGRAMA'.
-- - Archivo viejo, que Nómina enviaba directo (sin cronograma): se borra y
--   los empleados vuelven a Nómina como antes: 0 (sin enviar), o 3 si ya
--   tenían un rechazo del banco. Devuelve 'NOMINA'.
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_anular_archivo_nomina (wid_archivo_plano  tab_enc_archivo_plano.id_archivo_plano%TYPE) RETURNS VARCHAR AS
$BODY$
DECLARE wind_generado  tab_enc_archivo_plano.ind_generado%TYPE;
        wdestino       VARCHAR(10);
BEGIN

    IF wid_archivo_plano IS NULL THEN
        RAISE EXCEPTION 'El ID del archivo plano no puede ser nulo.';
    END IF;

    SELECT ind_generado INTO wind_generado
      FROM tab_enc_archivo_plano
     WHERE id_archivo_plano = wid_archivo_plano
       FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'El archivo plano % no existe.', wid_archivo_plano;
    END IF;

    IF fun_tipo_archivo_plano(wid_archivo_plano) <> 'NOMINA' THEN
        RAISE EXCEPTION 'El archivo plano % no es de nómina.', wid_archivo_plano;
    END IF;

    IF wind_generado THEN
        RAISE EXCEPTION 'El archivo plano % ya fue descargado para el banco y no se puede anular. Espere la respuesta del banco.', wid_archivo_plano;
    END IF;

    IF EXISTS (SELECT 1 FROM tab_det_archivo_nomina
                WHERE id_archivo_plano = wid_archivo_plano
                  AND id_cxp_nomina IS NOT NULL) THEN
        -- Flujo nuevo: la nómina sigue en Tesorería, programada en su cronograma
        UPDATE tab_nomina n
           SET id_archivo_plano = NULL
          FROM tab_det_archivo_nomina d
         WHERE d.id_archivo_plano = wid_archivo_plano
           AND n.ano_nomina       = d.ano_nomina
           AND n.mes_nomina       = d.mes_nomina
           AND n.val_periodo      = d.val_periodo
           AND n.id_empleado      = d.id_empleado
           AND n.estado_pago      = 1;
        wdestino := 'CRONOGRAMA';
    ELSE
        -- Archivo viejo: los empleados vuelven a Nómina (0, o 3 si ya tenían un rechazo)
        UPDATE tab_nomina n
           SET estado_pago = CASE WHEN EXISTS (SELECT 1 FROM tab_pagos_nomina p
                                                WHERE p.ano_nomina  = n.ano_nomina
                                                  AND p.mes_nomina  = n.mes_nomina
                                                  AND p.val_periodo = n.val_periodo
                                                  AND p.id_empleado = n.id_empleado
                                                  AND p.estado_pago = 3)
                                  THEN 3 ELSE 0 END,
               id_archivo_plano = NULL
          FROM tab_det_archivo_nomina d
         WHERE d.id_archivo_plano = wid_archivo_plano
           AND n.ano_nomina       = d.ano_nomina
           AND n.mes_nomina       = d.mes_nomina
           AND n.val_periodo      = d.val_periodo
           AND n.id_empleado      = d.id_empleado
           AND n.estado_pago      = 1;
        wdestino := 'NOMINA';
    END IF;

    DELETE FROM tab_det_archivo_nomina WHERE id_archivo_plano = wid_archivo_plano;
    DELETE FROM tab_enc_archivo_plano  WHERE id_archivo_plano = wid_archivo_plano;

    RETURN wdestino;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE DELETE: DEVOLVER UN ARCHIVO DE INVERSIONES A FINANCIERO (borrado físico del archivo)
-- Solo mientras Tesorería no lo haya descargado (ind_generado = FALSE).
-- Borra el archivo y deja las cuotas como estaban: 0 (sin enviar), o 3 si en
-- un envío anterior el banco las había rechazado. Siguen aprobadas.
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_devolver_inversion_tesoreria (wid_archivo_plano  tab_enc_archivo_plano.id_archivo_plano%TYPE) RETURNS BOOLEAN AS
$BODY$
DECLARE wind_generado  tab_enc_archivo_plano.ind_generado%TYPE;
BEGIN

    IF wid_archivo_plano IS NULL THEN
        RAISE EXCEPTION 'El ID del archivo plano no puede ser nulo.';
    END IF;

    SELECT ind_generado INTO wind_generado
      FROM tab_enc_archivo_plano
     WHERE id_archivo_plano = wid_archivo_plano
       FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'El archivo plano % no existe.', wid_archivo_plano;
    END IF;

    IF fun_tipo_archivo_plano(wid_archivo_plano) <> 'INVERSION' THEN
        RAISE EXCEPTION 'El archivo plano % no es de inversiones.', wid_archivo_plano;
    END IF;

    IF wind_generado THEN
        RAISE EXCEPTION 'El archivo plano % ya fue descargado para el banco y no se puede devolver. Espere la respuesta del banco.', wid_archivo_plano;
    END IF;

-- Cuotas: vuelven a 0, o a 3 si ya tenían un rechazo del banco
    UPDATE tab_cuotas_inversion c
       SET estado_pago = CASE WHEN EXISTS (SELECT 1 FROM tab_pagos_inversion p
                                            WHERE p.id_proyecto = c.id_proyecto
                                              AND p.id_inversor = c.id_inversor
                                              AND p.id_cuota    = c.id_cuota
                                              AND p.estado_pago = 3)
                              THEN 3 ELSE 0 END,
           id_archivo_plano = NULL
      FROM tab_det_archivo_inversion d
     WHERE d.id_archivo_plano = wid_archivo_plano
       AND c.id_proyecto      = d.id_proyecto
       AND c.id_inversor      = d.id_inversor
       AND c.id_cuota         = d.id_cuota
       AND c.estado_pago      = 1;

    DELETE FROM tab_det_archivo_inversion WHERE id_archivo_plano = wid_archivo_plano;
    DELETE FROM tab_enc_archivo_plano     WHERE id_archivo_plano = wid_archivo_plano;

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;


--------------------------------------------------------------------------------------------------------------------------------------
-- (04-dic) COMPROBANTES CONTABLES DE TESORERÍA: SIN FUNCIONES DE BORRADO, A PROPÓSITO
--   Los comprobantes y sus líneas nunca se borran (lo impiden los triggers de la
--   sección 12 de triggers_tescxp.sql) ni se anulan: si uno está errado, se
--   envía y se REVIERTE en Contabilidad (fun_revertir_comprobante_tescxp, en
--   fun_updates_tescxp.sql); después se genera de nuevo.
--   Para quitar la cuenta propia de una cuenta bancaria se usa
--   fun_update_cta_empresa_contab_tescxp con la cuenta vacía.
--------------------------------------------------------------------------------------------------------------------------------------