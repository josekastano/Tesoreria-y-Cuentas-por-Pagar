--------------------------------------------------------------------------------------------------------------------------------------
-- LIMPIEZA DE VERSIONES ANTERIORES
-- Borra las funciones de este archivo que cambiaron de parámetros o que ya no
-- existen (motivos de rechazo). CREATE OR REPLACE no reemplaza una función
-- cuya firma cambió: crearía una segunda versión al lado de la vieja.
--------------------------------------------------------------------------------------------------------------------------------------
DO $$
DECLARE r RECORD;
BEGIN
    FOR r IN SELECT oid::regprocedure AS fn
               FROM pg_proc
              WHERE proname IN ('fun_insert_pmtros_tescxp',
                                -- (04-dic) comprobantes contables
                                'fun_doc_pago_tescxp',
                                'fun_usuario_contab_tescxp',
                                'fun_area_gasto_tescxp',
                                'fun_tercero_activo_tescxp',
                                'fun_validar_cuenta_contab_tescxp',
                                'fun_cuenta_contab_tescxp',
                                'fun_list_cuentas_contab_tescxp',
                                'fun_cuenta_banco_tescxp',
                                'fun_insert_comprobante_tescxp',
                                'fun_generar_comprobante_pagos_tescxp',
                                'fun_procesar_cola_contab_tescxp',
                                'fun_encolar_pagos_aprobados_tescxp',
                                'fun_regenerar_comprobante_tescxp',

                                'fun_insert_festivos',
                                'fun_insert_enc_caja_menor',
                                'fun_insert_det_caja_menor',
                                'fun_insert_ctas_empresa',
                                'fun_insert_bancoxprov',
                                'fun_insert_cuentasxpagar',
                                'fun_insert_enc_cronopagos',
                                'fun_insert_det_cronopagos',
                                'fun_insert_enc_archivo_plano',
                                'fun_insert_det_archivo_plano',
                                'fun_insert_codigos_respuesta_banco',
                                'fun_insert_bancos',
                                'fun_cerrar_cronograma_procesado',
                                'fun_aplicar_pago_aprobado',
                                'fun_insert_pagos_cxp',
                                'fun_tipo_archivo_plano',
                                'fun_proxima_fecha_pago',
                                'fun_enviar_nomina_tesoreria',
                                'fun_estado_cxp_nomina',
                                'fun_insert_det_cronopagos_nomina',
                                'fun_crear_archivo_nomina',
                                'fun_aplicar_respuesta_nomina',
                                'fun_insert_pagos_nomina',
                                'fun_enviar_inversiones_tesoreria',
                                'fun_aplicar_respuesta_inversion',
                                'fun_insert_pagos_inversion',
                                'fun_usuario_erp',
                                'fun_id_modulo_tesoreria',
                                'fun_es_lider_tesoreria',
                                'fun_registrar_descarga_archivo',
                                'fun_insert_inconsistencia_respuesta',
                                'fun_validar_total_respuesta',
                                'fun_crear_archivo_plano',
                                'fun_crear_cronograma') LOOP
        EXECUTE 'DROP FUNCTION ' || r.fn;
    END LOOP;
END $$;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE INSERT DE PARÁMETROS DE TESORERÍA Y CXP
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_insert_pmtros_tescxp (wid_empresa         tab_pmtros_tescxp.id_empresa%TYPE,
                                                     wfec_diapago1       tab_pmtros_tescxp.fec_diapago1%TYPE,
                                                     wfec_diapago2       tab_pmtros_tescxp.fec_diapago2%TYPE,
                                                     wfec_diapago3       tab_pmtros_tescxp.fec_diapago3%TYPE,
                                                     wval_min_reembolso  tab_pmtros_tescxp.val_min_reembolso%TYPE) RETURNS BOOLEAN AS
$BODY$
BEGIN

-- VALIDAR QUE EL ID DE LA EMPRESA NO SEA NULO
    IF wid_empresa IS NULL THEN
        RAISE EXCEPTION 'El ID de la empresa no puede ser nulo.';
    END IF;

-- VALIDAR QUE LOS DÍAS DE PAGO NO SEAN NULOS
    IF wfec_diapago1 IS NULL THEN
        RAISE EXCEPTION 'El día de pago 1 no puede ser nulo.';
    END IF;

    IF wfec_diapago2 IS NULL THEN
        RAISE EXCEPTION 'El día de pago 2 no puede ser nulo.';
    END IF;

    IF wfec_diapago3 IS NULL THEN
        RAISE EXCEPTION 'El día de pago 3 no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL VALOR MÍNIMO DE REEMBOLSO NO SEA NULO
    IF wval_min_reembolso IS NULL THEN
        RAISE EXCEPTION 'El valor mínimo de reembolso no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL ID DE LA EMPRESA EXISTA EN PARÁMETROS GENERALES
    IF NOT EXISTS (SELECT 1 FROM tab_pmtros_grales WHERE id_empresa = wid_empresa) THEN
        RAISE EXCEPTION 'La empresa % no existe en los parámetros.', wid_empresa;
    END IF;

-- VALIDAR QUE EL ID DE LA EMPRESA ESTÉ ENTRE 6 Y 10 CARACTERES
    IF LENGTH(wid_empresa) < 6 OR LENGTH(wid_empresa) > 10 THEN
        RAISE EXCEPTION 'El ID de la empresa debe tener entre 6 y 10 caracteres.';
    END IF;

-- VALIDAR QUE LOS DÍAS DE PAGO NO SEAN IGUALES
    IF wfec_diapago1 = wfec_diapago2 OR wfec_diapago1 = wfec_diapago3 OR wfec_diapago2 = wfec_diapago3 THEN
        RAISE EXCEPTION 'Los días de pago no pueden ser iguales entre sí.';
    END IF;

-- VALIDAR QUE LOS DÍAS DE PAGO ESTÉN ENTRE 1 Y 6 (lunes a sábado)
    IF wfec_diapago1 < 1 OR wfec_diapago1 > 6 THEN
        RAISE EXCEPTION 'El día de pago 1 debe estar entre 1 y 6.';
    END IF;

    IF wfec_diapago2 < 1 OR wfec_diapago2 > 6 THEN
        RAISE EXCEPTION 'El día de pago 2 debe estar entre 1 y 6.';
    END IF;

    IF wfec_diapago3 < 1 OR wfec_diapago3 > 6 THEN
        RAISE EXCEPTION 'El día de pago 3 debe estar entre 1 y 6.';
    END IF;

-- VALIDAR QUE EL VALOR MÍNIMO DE REEMBOLSO ESTÉ ENTRE 0 Y 99999999
    IF wval_min_reembolso < 0 OR wval_min_reembolso > 99999999 THEN
        RAISE EXCEPTION 'El valor mínimo de reembolso debe estar entre 0 y 99.999.999.';
    END IF;

-- SI TODO VA BIEN, SE INSERTA EN tab_pmtros_tescxp
    INSERT INTO tab_pmtros_tescxp (id_empresa, fec_diapago1, fec_diapago2, fec_diapago3, val_min_reembolso)
    VALUES (wid_empresa, wfec_diapago1, wfec_diapago2, wfec_diapago3, wval_min_reembolso);

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE INSERT DE FESTIVOS
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_insert_festivos (wfecha          tab_festivos.fecha%TYPE,
                                                wnom_festivo    tab_festivos.nom_festivo%TYPE) RETURNS BOOLEAN AS
$BODY$

DECLARE wid_festivo tab_festivos.id_festivo%TYPE;

BEGIN

-- FORMATO: lista blanca de caracteres (mismo patrón que erp_lib en PHP y JS).
-- Un valor vacío o nulo pasa aquí; lo obligatorio lo validan las reglas de abajo.
    IF wnom_festivo IS NOT NULL AND wnom_festivo <> '' AND wnom_festivo !~ '^[A-Za-zÁÉÍÓÚáéíóúÑñÜü0-9 .,&()/''-]+$' THEN
        RAISE EXCEPTION 'El nombre del festivo solo admite letras, números, espacios y los signos . , - & ( ) / ''';
    END IF;

-- VALIDAR QUE LA FECHA NO SEA NULA
    IF wfecha IS NULL THEN
        RAISE EXCEPTION 'La fecha del festivo no puede ser nula.';
    END IF;

-- VALIDAR QUE EL NOMBRE DEL FESTIVO NO SEA NULO
    IF wnom_festivo IS NULL THEN
        RAISE EXCEPTION 'El nombre del festivo no puede ser nulo.';
    END IF;

-- VALIDAR QUE LA FECHA NO SEA MENOR A LA ACTUAL
    IF wfecha < CURRENT_DATE THEN
        RAISE EXCEPTION 'La fecha del festivo no puede ser anterior a la fecha actual.';
    END IF;

-- VALIDAR QUE EL NOMBRE NO SEA VACÍO
    IF wnom_festivo = '' THEN
        RAISE EXCEPTION 'El nombre del festivo no puede estar vacío.';
    END IF;

-- VALIDAR QUE EL NOMBRE ESTÉ ENTRE 3 Y 50 CARACTERES
    IF LENGTH(wnom_festivo) < 3 OR LENGTH(wnom_festivo) > 50 THEN
        RAISE EXCEPTION 'El nombre del festivo debe tener entre 3 y 50 caracteres.';
    END IF;

-- SI TODO VA BIEN, SE INSERTA EN tab_festivos

    SELECT COALESCE(MAX(id_festivo), 0) + 1 INTO wid_festivo
    FROM tab_festivos;

    INSERT INTO tab_festivos (id_festivo, fecha, nom_festivo)
    VALUES                   (wid_festivo,wfecha,wnom_festivo);

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE INSERT DE CAJA MENOR
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_insert_enc_caja_menor (wnom_caja_menor         tab_enc_caja_menor.nom_caja_menor%TYPE,
                                                      wmonto_asignado         tab_enc_caja_menor.monto_asignado%TYPE) RETURNS BOOLEAN AS
$BODY$

DECLARE wid_caja_menor tab_enc_caja_menor.id_caja_menor%TYPE;

BEGIN

-- FORMATO: lista blanca de caracteres (mismo patrón que erp_lib en PHP y JS).
-- Un valor vacío o nulo pasa aquí; lo obligatorio lo validan las reglas de abajo.
    IF wnom_caja_menor IS NOT NULL AND wnom_caja_menor <> '' AND wnom_caja_menor !~ '^[A-Za-zÁÉÍÓÚáéíóúÑñÜü0-9 .,&()/''-]+$' THEN
        RAISE EXCEPTION 'El nombre de la caja solo admite letras, números, espacios y los signos . , - & ( ) / ''';
    END IF;

-- VALIDAR QUE EL NOMBRE DE LA CAJA MENOR NO SEA NULO
    IF wnom_caja_menor IS NULL THEN
        RAISE EXCEPTION 'El nombre de la caja menor no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL MONTO ASIGNADO NO SEA NULO
    IF wmonto_asignado IS NULL THEN
        RAISE EXCEPTION 'El monto asignado no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL NOMBRE NO SEA VACÍO
    IF wnom_caja_menor = '' THEN
        RAISE EXCEPTION 'El nombre de la caja menor no puede estar vacío.';
    END IF;

-- VALIDAR QUE EL NOMBRE ESTÉ ENTRE 3 Y 50 CARACTERES
    IF LENGTH(wnom_caja_menor) < 3 OR LENGTH(wnom_caja_menor) > 50 THEN
        RAISE EXCEPTION 'El nombre de la caja menor debe tener entre 3 y 50 caracteres.';
    END IF;

-- VALIDAR QUE EL MONTO ASIGNADO ESTÉ ENTRE 0 Y 99999999
    IF wmonto_asignado < 0 OR wmonto_asignado > 99999999 THEN
        RAISE EXCEPTION 'El monto asignado debe estar entre 0 y 99.999.999.';
    END IF;

-- SI TODO VA BIEN, SE INSERTA EN tab_enc_caja_menor

    SELECT COALESCE(MAX(id_caja_menor), 0) + 1 INTO wid_caja_menor
    FROM tab_enc_caja_menor;

    INSERT INTO tab_enc_caja_menor (id_caja_menor, nom_caja_menor, monto_asignado)
    VALUES                         (wid_caja_menor, wnom_caja_menor, wmonto_asignado);

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE INSERT DE DETALLE DE CAJA MENOR
-- CORRECCIONES:
--   * Valida que la caja exista y que esté ACTIVA (antes permitía registrar en cajas cerradas).
--   * Bloquea la fila de la caja (FOR UPDATE) para que dos movimientos simultáneos
--     no pasen la validación de saldo con el mismo disponible.
--   * Si la caja no existía, wdisponible quedaba NULL y la validación de saldo se saltaba.
--   * La validación de largo del concepto decía "entre 1 y 200" pero exigía mínimo 3.
--   * La fecha no puede ser anterior al día de hoy (sí se permiten fechas futuras).
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_insert_det_caja_menor (wid_caja_menor        tab_det_caja_menor.id_caja_menor%TYPE,
                                                      wconcepto             tab_det_caja_menor.concepto%TYPE,
                                                      wval_movimiento       tab_det_caja_menor.val_movimiento%TYPE,
                                                      wfecha_movimiento     tab_det_caja_menor.fecha_movimiento%TYPE) RETURNS BOOLEAN AS
$BODY$

DECLARE
    wdisponible       tab_enc_caja_menor.monto_disponible%TYPE;
    wcaja_activa      tab_enc_caja_menor.ind_estado_caja_m%TYPE;
    wid_movimiento    tab_det_caja_menor.id_movimiento%TYPE;

BEGIN

-- FORMATO: lista blanca de caracteres (mismo patrón que erp_lib en PHP y JS).
-- Un valor vacío o nulo pasa aquí; lo obligatorio lo validan las reglas de abajo.
    IF wconcepto IS NOT NULL AND wconcepto <> '' AND wconcepto !~ '^[A-Za-zÁÉÍÓÚáéíóúÑñÜü0-9 \n\r.,;:¿?¡!()"''%/-]+$' THEN
        RAISE EXCEPTION 'El concepto solo admite letras, números, espacios y los signos . , ; : ¿ ? ¡ ! ( ) - " '' %% /';
    END IF;

-- VALIDAR QUE EL ID DE LA CAJA MENOR NO SEA NULO
    IF wid_caja_menor IS NULL THEN
        RAISE EXCEPTION 'El ID de la caja menor no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL CONCEPTO NO SEA NULO
    IF wconcepto IS NULL THEN
        RAISE EXCEPTION 'El concepto no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL VALOR DEL MOVIMIENTO NO SEA NULO
    IF wval_movimiento IS NULL THEN
        RAISE EXCEPTION 'El valor del movimiento no puede ser nulo.';
    END IF;

-- VALIDAR QUE LA FECHA DEL MOVIMIENTO NO SEA NULA
    IF wfecha_movimiento IS NULL THEN
        RAISE EXCEPTION 'La fecha del movimiento no puede ser nula.';
    END IF;

-- VALIDAR QUE LA CAJA EXISTA Y ESTÉ ACTIVA (SE BLOQUEA LA FILA HASTA TERMINAR LA TRANSACCIÓN)
    SELECT monto_disponible, ind_estado_caja_m
    INTO   wdisponible, wcaja_activa
    FROM   tab_enc_caja_menor
    WHERE  id_caja_menor = wid_caja_menor
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'La caja menor % no existe.', wid_caja_menor;
    END IF;

    IF wcaja_activa IS NOT TRUE THEN
        RAISE EXCEPTION 'La caja menor % está cerrada y no admite nuevos movimientos.', wid_caja_menor;
    END IF;

-- VALIDAR QUE EL CONCEPTO NO SEA VACÍO
    IF TRIM(wconcepto) = '' THEN
        RAISE EXCEPTION 'El concepto no puede estar vacío.';
    END IF;

-- VALIDAR QUE EL CONCEPTO TENGA ENTRE 1 Y 200 CARACTERES
    IF LENGTH(wconcepto) < 1 OR LENGTH(wconcepto) > 200 THEN
        RAISE EXCEPTION 'El concepto debe tener entre 1 y 200 caracteres.';
    END IF;

-- VALIDAR QUE EL VALOR DEL MOVIMIENTO SEA MAYOR A 0 Y MENOR O IGUAL A 99999999
    IF wval_movimiento <= 0 OR wval_movimiento > 99999999 THEN
        RAISE EXCEPTION 'El valor del movimiento debe estar entre 1 y 99.999.999.';
    END IF;

-- VALIDAR QUE LA FECHA NO SEA ANTERIOR AL DÍA DE HOY (SE PERMITEN FECHAS FUTURAS)
    IF wfecha_movimiento < CURRENT_DATE THEN
        RAISE EXCEPTION 'La fecha del movimiento no puede ser anterior al día de hoy.';
    END IF;

-- VALIDAR QUE HAY SALDO SUFICIENTE EN LA CAJA MENOR
    IF wval_movimiento > COALESCE(wdisponible, 0) THEN
        RAISE EXCEPTION 'El valor del movimiento (%) supera el monto disponible en la caja menor (%).', wval_movimiento, COALESCE(wdisponible, 0);
    END IF;

-- SI TODO VA BIEN, SE INSERTA EN tab_det_caja_menor
    SELECT COALESCE(MAX(id_movimiento), 0) + 1 INTO wid_movimiento
    FROM tab_det_caja_menor;

    INSERT INTO tab_det_caja_menor (id_caja_menor, id_movimiento, concepto, val_movimiento, fecha_movimiento)
    VALUES                         (wid_caja_menor, wid_movimiento, wconcepto, wval_movimiento, wfecha_movimiento);

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE INSERT DE CUENTAS DE LA EMPRESA
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_insert_ctas_empresa (wid_empresa         tab_ctas_empresa.id_empresa%TYPE,
                                                    wcta_empresa        tab_ctas_empresa.cta_empresa%TYPE,
                                                    wid_banco           tab_ctas_empresa.id_banco%TYPE,
                                                    wind_tipocuenta     tab_ctas_empresa.ind_tipocuenta%TYPE) RETURNS BOOLEAN AS
$BODY$
BEGIN

-- FORMATO: lista blanca de caracteres (mismo patrón que erp_lib en PHP y JS).
-- Un valor vacío o nulo pasa aquí; lo obligatorio lo validan las reglas de abajo.
    IF wcta_empresa IS NOT NULL AND wcta_empresa <> '' AND wcta_empresa !~ '^[0-9]+$' THEN
        RAISE EXCEPTION 'El número de cuenta solo admite números';
    END IF;

-- VALIDAR QUE EL ID DE LA EMPRESA NO SEA NULO
    IF wid_empresa IS NULL THEN
        RAISE EXCEPTION 'El ID de la empresa no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL NÚMERO DE CUENTA NO SEA NULO
    IF wcta_empresa IS NULL THEN
        RAISE EXCEPTION 'El número de cuenta de la empresa no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL ID DEL BANCO NO SEA NULO
    IF wid_banco IS NULL THEN
        RAISE EXCEPTION 'El ID del banco no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL INDICADOR DE TIPO DE CUENTA NO SEA NULO
    IF wind_tipocuenta IS NULL THEN
        RAISE EXCEPTION 'El indicador de tipo de cuenta no puede ser nulo.';
    END IF;

-- VALIDAR QUE LA EMPRESA EXISTA EN tab_pmtros_tescxp (FK)
    IF NOT EXISTS (SELECT 1 FROM tab_pmtros_tescxp WHERE id_empresa = wid_empresa) THEN
        RAISE EXCEPTION 'La empresa % no existe en los parámetros de tesorería.', wid_empresa;
    END IF;

-- VALIDAR QUE NO EXISTA YA ESA COMBINACIÓN EMPRESA + CUENTA (PK COMPUESTA)
    IF EXISTS (SELECT 1 FROM tab_ctas_empresa WHERE id_empresa = wid_empresa AND cta_empresa = wcta_empresa) THEN
        RAISE EXCEPTION 'La cuenta % ya está registrada para la empresa %.', wcta_empresa, wid_empresa;
    END IF;

-- VALIDAR QUE EL BANCO EXISTA
    IF NOT EXISTS (SELECT 1 FROM tab_bancos WHERE id_banco = wid_banco) THEN
        RAISE EXCEPTION 'El banco % no existe.', wid_banco;
    END IF;

-- VALIDAR QUE EL ID DE LA EMPRESA TENGA ENTRE 6 Y 10 CARACTERES
    IF LENGTH(wid_empresa) < 6 OR LENGTH(wid_empresa) > 10 THEN
        RAISE EXCEPTION 'El ID de la empresa debe tener entre 6 y 10 caracteres.';
    END IF;

-- VALIDAR QUE EL NÚMERO DE CUENTA TENGA ENTRE 10 Y 16 CARACTERES
    IF LENGTH(wcta_empresa) < 10 OR LENGTH(wcta_empresa) > 16 THEN
        RAISE EXCEPTION 'El número de cuenta de la empresa debe tener entre 10 y 16 caracteres.';
    END IF;

-- VALIDAR QUE EL ID DEL BANCO TENGA ENTRE 6 Y 10 CARACTERES
    IF LENGTH(wid_banco) < 6 OR LENGTH(wid_banco) > 10 THEN
        RAISE EXCEPTION 'El ID del banco debe tener entre 6 y 10 caracteres.';
    END IF;

-- SI TODO VA BIEN, SE INSERTA EN tab_ctas_empresa
    INSERT INTO tab_ctas_empresa (id_empresa, cta_empresa, id_banco, ind_tipocuenta)
    VALUES (wid_empresa, wcta_empresa, wid_banco, wind_tipocuenta);

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE INSERT DE BANCOS POR PROVEEDORES
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_insert_bancoxprov (wid_proveedor       tab_bancoxprov.id_proveedor%TYPE,
                                                  wcta_proveedor      tab_bancoxprov.cta_proveedor%TYPE,
                                                  wid_banco           tab_bancoxprov.id_banco%TYPE,
                                                  wind_tipocuenta     tab_bancoxprov.ind_tipocuenta%TYPE) RETURNS BOOLEAN AS
$BODY$
BEGIN

-- FORMATO: lista blanca de caracteres (mismo patrón que erp_lib en PHP y JS).
-- Un valor vacío o nulo pasa aquí; lo obligatorio lo validan las reglas de abajo.
    IF wcta_proveedor IS NOT NULL AND wcta_proveedor <> '' AND wcta_proveedor !~ '^[0-9]+$' THEN
        RAISE EXCEPTION 'El número de cuenta solo admite números';
    END IF;

-- VALIDAR QUE EL ID DEL PROVEEDOR NO SEA NULO
    IF wid_proveedor IS NULL THEN
        RAISE EXCEPTION 'El ID del proveedor no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL NÚMERO DE CUENTA NO SEA NULO
    IF wcta_proveedor IS NULL THEN
        RAISE EXCEPTION 'El número de cuenta del proveedor no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL ID DEL BANCO NO SEA NULO
    IF wid_banco IS NULL THEN
        RAISE EXCEPTION 'El ID del banco no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL INDICADOR DE TIPO DE CUENTA NO SEA NULO
    IF wind_tipocuenta IS NULL THEN
        RAISE EXCEPTION 'El indicador de tipo de cuenta no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL PROVEEDOR EXISTA
    IF NOT EXISTS (SELECT 1 FROM tab_proveedores WHERE id_proveedor = wid_proveedor) THEN
        RAISE EXCEPTION 'El proveedor % no existe.', wid_proveedor;
    END IF;

-- VALIDAR QUE EL BANCO EXISTA
    IF NOT EXISTS (SELECT 1 FROM tab_bancos WHERE id_banco = wid_banco) THEN
        RAISE EXCEPTION 'El banco % no existe.', wid_banco;
    END IF;

-- VALIDAR QUE NO EXISTA YA ESA COMBINACIÓN PROVEEDOR + CUENTA (PK COMPUESTA)
    IF EXISTS (SELECT 1 FROM tab_bancoxprov WHERE id_proveedor = wid_proveedor AND cta_proveedor = wcta_proveedor) THEN
        RAISE EXCEPTION 'La cuenta % ya está registrada para el proveedor %.', wcta_proveedor, wid_proveedor;
    END IF;

-- VALIDAR QUE EL ID DEL PROVEEDOR TENGA ENTRE 6 Y 10 CARACTERES
    IF LENGTH(wid_proveedor) < 6 OR LENGTH(wid_proveedor) > 10 THEN
        RAISE EXCEPTION 'El ID del proveedor debe tener entre 6 y 10 caracteres.';
    END IF;

-- VALIDAR QUE EL NÚMERO DE CUENTA TENGA ENTRE 10 Y 16 CARACTERES
    IF LENGTH(wcta_proveedor) < 10 OR LENGTH(wcta_proveedor) > 16 THEN
        RAISE EXCEPTION 'El número de cuenta del proveedor debe tener entre 10 y 16 caracteres.';
    END IF;

-- VALIDAR QUE EL ID DEL BANCO TENGA ENTRE 6 Y 10 CARACTERES
    IF LENGTH(wid_banco) < 6 OR LENGTH(wid_banco) > 10 THEN
        RAISE EXCEPTION 'El ID del banco debe tener entre 6 y 10 caracteres.';
    END IF;

-- SI TODO VA BIEN, SE INSERTA EN tab_bancoxprov
    INSERT INTO tab_bancoxprov (id_proveedor, cta_proveedor, id_banco, ind_tipocuenta)
    VALUES (wid_proveedor, wcta_proveedor, wid_banco, wind_tipocuenta);

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE INSERT DE FACTURAS
-- (04-dic-2026) La orden de compra es OBLIGATORIA: toda factura viene de una
-- orden de compra aprobada, del mismo proveedor y con saldo por facturar.
-- La orden se bloquea (FOR UPDATE) mientras se valida su saldo: si dos
-- personas facturan la misma orden al tiempo, la segunda espera y ve el
-- saldo ya descontado (no se puede facturar más que el valor de la orden).
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_insert_cuentasxpagar (wid_factura         tab_cuentasxpagar.id_factura%TYPE,
                                                     wid_proveedor       tab_cuentasxpagar.id_proveedor%TYPE,
                                                     wid_ordencompra     tab_cuentasxpagar.id_ordencompra%TYPE,
                                                     wfec_emision        tab_cuentasxpagar.fec_emision%TYPE,
                                                     wfec_vencimiento    tab_cuentasxpagar.fec_vencimiento%TYPE,
                                                     wval_factura        tab_cuentasxpagar.val_factura%TYPE,
                                                     wnum_cuotas         tab_cuentasxpagar.num_cuotas%TYPE) RETURNS BOOLEAN AS
$BODY$

DECLARE wordencompra_id_proveedor   tab_enc_ordcomp.id_proveedor%TYPE;
        wordencompra_ind_estado     tab_enc_ordcomp.ind_estado%TYPE;
        wordencompra_val_total      tab_enc_ordcomp.val_total%TYPE;
        wtotal_facturado            tab_cuentasxpagar.val_factura%TYPE;

BEGIN

-- VALIDAR QUE EL ID DE LA FACTURA NO SEA NULO
    IF wid_factura IS NULL THEN
        RAISE EXCEPTION 'El ID de la factura no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL ID DEL PROVEEDOR NO SEA NULO
    IF wid_proveedor IS NULL THEN
        RAISE EXCEPTION 'El ID del proveedor no puede ser nulo.';
    END IF;

-- VALIDAR QUE LA FECHA DE EMISIÓN NO SEA NULA
    IF wfec_emision IS NULL THEN
        RAISE EXCEPTION 'La fecha de emisión no puede ser nula.';
    END IF;

-- VALIDAR QUE LA FECHA DE VENCIMIENTO NO SEA NULA
    IF wfec_vencimiento IS NULL THEN
        RAISE EXCEPTION 'La fecha de vencimiento no puede ser nula.';
    END IF;

-- VALIDAR QUE EL VALOR DE LA FACTURA NO SEA NULO
    IF wval_factura IS NULL THEN
        RAISE EXCEPTION 'El valor de la factura no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL NÚMERO DE CUOTAS NO SEA NULO
    IF wnum_cuotas IS NULL THEN
        RAISE EXCEPTION 'El número de cuotas no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL ID DE LA FACTURA NO EXISTA
    IF EXISTS (SELECT 1 FROM tab_cuentasxpagar WHERE id_factura = wid_factura) THEN
        RAISE EXCEPTION 'El ID de la factura % ya existe.', wid_factura;
    END IF;

-- VALIDAR QUE EL ID DE LA FACTURA ESTÉ ENTRE 1 Y 99999999
    IF wid_factura < 1 OR wid_factura > 99999999 THEN
        RAISE EXCEPTION 'El ID de la factura debe estar entre 1 y 99.999.999.';
    END IF;

-- VALIDAR QUE EL PROVEEDOR EXISTA
    IF NOT EXISTS (SELECT 1 FROM tab_proveedores WHERE id_proveedor = wid_proveedor) THEN
        RAISE EXCEPTION 'El proveedor % no existe.', wid_proveedor;
    END IF;

-- VALIDAR LA ORDEN DE COMPRA (OBLIGATORIA)
    IF wid_ordencompra IS NULL THEN
        RAISE EXCEPTION 'La factura % debe estar ligada a una orden de compra: no se registran facturas sin orden de compra.', wid_factura;
    END IF;

-- VALIDAR QUE EL ID DE LA ORDEN DE COMPRA SEA MAYOR A 0
    IF wid_ordencompra <= 0 THEN
        RAISE EXCEPTION 'El ID de la orden de compra debe ser mayor a 0.';
    END IF;

-- VALIDAR QUE LA ORDEN EXISTA Y TRAER SUS DATOS PARA LAS VALIDACIONES CRUZADAS
-- (FOR UPDATE: nadie más factura esta orden hasta que termine esta transacción)
    SELECT id_proveedor, ind_estado, val_total
    INTO   wordencompra_id_proveedor, wordencompra_ind_estado, wordencompra_val_total
    FROM   tab_enc_ordcomp
    WHERE  id_ordencompra = wid_ordencompra
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'La orden de compra % no existe.', wid_ordencompra;
    END IF;

-- VALIDAR QUE LA ORDEN PERTENEZCA AL MISMO PROVEEDOR DE LA FACTURA
    IF wordencompra_id_proveedor <> wid_proveedor THEN
        RAISE EXCEPTION 'La orden de compra % no pertenece al proveedor % (pertenece a %).', wid_ordencompra, wid_proveedor, wordencompra_id_proveedor;
    END IF;

-- VALIDAR QUE LA ORDEN ESTÉ APROBADA (1=Aprobado, 2=Pendiente, 3=Anulado)
    IF wordencompra_ind_estado = 2 THEN
        RAISE EXCEPTION 'La orden de compra % está pendiente de aprobación y no puede facturarse.', wid_ordencompra;
    ELSIF wordencompra_ind_estado = 3 THEN
        RAISE EXCEPTION 'La orden de compra % está anulada y no puede facturarse.', wid_ordencompra;
    END IF;

-- VALIDAR QUE LO YA FACTURADO CONTRA ESTA ORDEN + LA FACTURA NUEVA NO SUPERE EL VALOR TOTAL DE LA ORDEN
    SELECT COALESCE(SUM(val_factura), 0)
    INTO   wtotal_facturado
    FROM   tab_cuentasxpagar
    WHERE  id_ordencompra = wid_ordencompra;

    IF wtotal_facturado >= wordencompra_val_total THEN
        RAISE EXCEPTION 'La orden de compra % ya está facturada por completo (valor de la orden: %).', wid_ordencompra, wordencompra_val_total;
    END IF;

    IF (wtotal_facturado + wval_factura) > wordencompra_val_total THEN
        RAISE EXCEPTION 'El valor de la factura supera el saldo disponible de la orden de compra % (disponible: %, valor total de la orden: %).',
            wid_ordencompra, (wordencompra_val_total - wtotal_facturado), wordencompra_val_total;
    END IF;

-- VALIDAR QUE LA FECHA DE EMISIÓN NO SEA FUTURA
    IF wfec_emision > CURRENT_DATE THEN
        RAISE EXCEPTION 'La fecha de emisión no puede ser mayor a la fecha actual.';
    END IF;

-- VALIDAR QUE LA FECHA DE VENCIMIENTO SEA MAYOR A LA FECHA DE EMISIÓN
    IF wfec_vencimiento < wfec_emision THEN
        RAISE EXCEPTION 'La fecha de vencimiento debe ser mayor a la fecha de emisión.';
    END IF;

-- VALIDAR QUE EL VALOR DE LA FACTURA ESTÉ ENTRE 0 Y 9999999999
    IF wval_factura < 0 OR wval_factura > 9999999999 THEN
        RAISE EXCEPTION 'El valor de la factura debe estar entre 0 y 9.999.999.999.';
    END IF;

-- VALIDAR QUE EL NÚMERO DE CUOTAS ESTÉ ENTRE 1 Y 99
    IF wnum_cuotas < 1 OR wnum_cuotas > 99 THEN
        RAISE EXCEPTION 'El número de cuotas debe estar entre 1 y 99.';
    END IF;

-- SI TODO VA BIEN, SE INSERTA EN tab_cuentasxpagar
-- (val_saldo lo asigna el trigger aparte, por eso no se incluye acá)
    INSERT INTO tab_cuentasxpagar (id_factura, id_proveedor, id_ordencompra, fec_emision, fec_vencimiento, val_factura, num_cuotas)
    VALUES                        (wid_factura, wid_proveedor, wid_ordencompra, wfec_emision, wfec_vencimiento, wval_factura, wnum_cuotas);

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE INSERT DE ENCABEZADO DE CRONOGRAMA DE PAGOS
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_insert_enc_cronopagos (wnom_cronograma     tab_enc_cronopagos.nom_cronograma%TYPE,
                                                      wfec_programacion   tab_enc_cronopagos.fec_programacion%TYPE) RETURNS BOOLEAN AS
$BODY$

DECLARE wid_cronograma      tab_enc_cronopagos.id_cronograma%TYPE;
        wtotal_a_pagar      tab_enc_cronopagos.total_a_pagar%TYPE := 0;

BEGIN

-- FORMATO: lista blanca de caracteres (mismo patrón que erp_lib en PHP y JS).
-- Un valor vacío o nulo pasa aquí; lo obligatorio lo validan las reglas de abajo.
    IF wnom_cronograma IS NOT NULL AND wnom_cronograma <> '' AND wnom_cronograma !~ '^[A-Za-zÁÉÍÓÚáéíóúÑñÜü0-9 .,&()/''-]+$' THEN
        RAISE EXCEPTION 'El nombre del cronograma solo admite letras, números, espacios y los signos . , - & ( ) / ''';
    END IF;

-- VALIDAR QUE LA FECHA DE PROGRAMACIÓN NO SEA NULA
    IF wfec_programacion IS NULL THEN
        RAISE EXCEPTION 'La fecha de programación no puede ser nula.';
    END IF;

-- VALIDAR QUE LA FECHA DE PROGRAMACIÓN SEA MAYOR O IGUAL A LA FECHA ACTUAL
    IF wfec_programacion < CURRENT_DATE THEN
        RAISE EXCEPTION 'La fecha de programación no puede ser anterior a la fecha actual.';
    END IF;

-- VALIDAR QUE LA FECHA DE PROGRAMACIÓN NO SEA NULA
    IF wnom_cronograma IS NULL THEN
        RAISE EXCEPTION 'El nombre del cronograma no puede ser nulo.';
    END IF;

-- VALIDAR QUE LA FECHA DE PROGRAMACIÓN SEA MAYOR O IGUAL A LA FECHA ACTUAL
    IF wnom_cronograma = '' THEN
        RAISE EXCEPTION 'El nombre del cronograma no puede estar vacío.';
    END IF;

-- SI TODO VA BIEN, SE INSERTA EN tab_enc_cronopagos

    SELECT COALESCE(MAX(id_cronograma), 0) + 1 INTO wid_cronograma
    FROM tab_enc_cronopagos;

    INSERT INTO tab_enc_cronopagos (id_cronograma, nom_cronograma , fec_programacion, total_a_pagar)
    VALUES (wid_cronograma, wnom_cronograma, wfec_programacion, wtotal_a_pagar);

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE INSERT DE DETALLE DE CRONOGRAMA DE PAGOS
--------------------------------------------------------------------------------------------------------------------------------------
-- (09-dic) Dos parámetros nuevos, con valor por defecto: wmodo y wnotas (notas
-- crédito del proveedor, de Compras). CREATE OR REPLACE no reemplaza si cambian
-- los parámetros: se borra la firma anterior de 3.
DROP FUNCTION IF EXISTS fun_insert_det_cronopagos(DECIMAL, DECIMAL, DECIMAL);
CREATE OR REPLACE FUNCTION fun_insert_det_cronopagos (wid_cronograma      tab_det_cronopagos.id_cronograma%TYPE,
                                                      wid_factura         tab_det_cronopagos.id_factura%TYPE,
                                                      wid_cuota           tab_det_cronopagos.id_cuota%TYPE,
                                                      wmodo               CHAR(1) DEFAULT 'A',
                                                      wnotas              JSONB   DEFAULT NULL) RETURNS BOOLEAN AS
$BODY$
BEGIN

-- VALIDAR QUE EL ID DEL CRONOGRAMA NO SEA NULO
    IF wid_cronograma IS NULL THEN
        RAISE EXCEPTION 'El ID del cronograma no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL ID DE LA FACTURA NO SEA NULO
    IF wid_factura IS NULL THEN
        RAISE EXCEPTION 'El ID de la factura no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL ID DE LA CUOTA NO SEA NULO
    IF wid_cuota IS NULL THEN
        RAISE EXCEPTION 'El ID de la cuota no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL CRONOGRAMA EXISTA Y ESTÉ PENDIENTE
    IF NOT EXISTS (SELECT 1 FROM tab_enc_cronopagos WHERE id_cronograma = wid_cronograma AND ind_estado = FALSE) THEN
        RAISE EXCEPTION 'El cronograma % no existe o ya fue pagado.', wid_cronograma;
    END IF;

-- VALIDAR QUE LA CUOTA DE LA FACTURA EXISTA EN tab_cuotasxfactura (FK)
    IF NOT EXISTS (SELECT 1 FROM tab_cuotasxfactura WHERE id_factura = wid_factura AND id_cuota = wid_cuota) THEN
        RAISE EXCEPTION 'La cuota % de la factura % no existe.', wid_cuota, wid_factura;
    END IF;

-- VALIDAR QUE LA CUOTA NO ESTÉ YA PAGADA
    IF EXISTS (SELECT 1 FROM tab_cuotasxfactura WHERE id_factura = wid_factura AND id_cuota = wid_cuota AND ind_pagada = TRUE) THEN
        RAISE EXCEPTION 'La cuota % de la factura % ya fue pagada.', wid_cuota, wid_factura;
    END IF;

-- VALIDAR QUE NO EXISTA YA ESA COMBINACIÓN EN EL DETALLE DEL CRONOGRAMA (PK COMPUESTA)
    IF EXISTS (SELECT 1 FROM tab_det_cronopagos WHERE id_cronograma = wid_cronograma AND id_factura = wid_factura AND id_cuota = wid_cuota) THEN
        RAISE EXCEPTION 'La cuota % de la factura % ya está en el cronograma %.', wid_cuota, wid_factura, wid_cronograma;
    END IF;

-- VALIDAR QUE LA CUOTA NO ESTÉ PROGRAMADA EN OTRO CRONOGRAMA
-- Solo se permite si el banco la RECHAZÓ (estado_pago = 3) en cada cronograma
-- anterior donde estuvo: es el reintento de un pago rechazado.
    IF EXISTS (SELECT 1
                 FROM tab_det_cronopagos d
                WHERE d.id_factura    = wid_factura
                  AND d.id_cuota      = wid_cuota
                  AND d.id_cronograma <> wid_cronograma
                  AND NOT EXISTS (SELECT 1
                                    FROM tab_pagos_cxp p
                                   WHERE p.id_cronograma = d.id_cronograma
                                     AND p.id_factura    = d.id_factura
                                     AND p.id_cuota      = d.id_cuota
                                     AND p.estado_pago   = 3)) THEN
        RAISE EXCEPTION 'La cuota % de la factura % ya está programada en otro cronograma que el banco no ha rechazado.', wid_cuota, wid_factura;
    END IF;

-- SI TODO VA BIEN, SE INSERTA EN tab_det_cronopagos
    INSERT INTO tab_det_cronopagos (id_cronograma, id_factura, id_cuota)
    VALUES (wid_cronograma, wid_factura, wid_cuota);

-- (09-dic) NOTAS CRÉDITO DEL PROVEEDOR: se descuentan de la cuota
    PERFORM fun_aplicar_nc_cuota_tescxp(wid_cronograma, wid_factura, wid_cuota, wmodo, wnotas);

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE INSERT DE ENCABEZADO DE ARCHIVO PLANO
--    El encabezado ya no lleva id_cronograma: lleva la cuenta de origen de la
--    empresa y la fecha de aplicación. Un archivo puede tener cuotas de varios
--    cronogramas (van en el detalle). El encabezado es el mismo para todos los
--    archivos planos: si es de proveedores, nómina o inversiones se sabe por su
--    tabla de detalle (fun_tipo_archivo_plano).
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_insert_enc_archivo_plano (wnom_archivo        tab_enc_archivo_plano.nom_archivo%TYPE,
                                                         wid_empresa         tab_enc_archivo_plano.id_empresa%TYPE,
                                                         wnom_empresa        tab_enc_archivo_plano.nom_empresa%TYPE,
                                                         wid_banco           tab_enc_archivo_plano.id_banco%TYPE,
                                                         wind_tipocuenta     tab_enc_archivo_plano.ind_tipocuenta%TYPE,
                                                         wcta_empresa        tab_enc_archivo_plano.cta_empresa%TYPE,
                                                         wfecha_aplicacion   tab_enc_archivo_plano.fecha_aplicacion%TYPE) RETURNS BOOLEAN AS
$BODY$

DECLARE wid_archivo_plano   tab_enc_archivo_plano.id_archivo_plano%TYPE;
        wbanco_cuenta       tab_ctas_empresa.id_banco%TYPE;
        wtipocuenta_cuenta  tab_ctas_empresa.ind_tipocuenta%TYPE;
        wdia1               tab_pmtros_tescxp.fec_diapago1%TYPE;
        wdia2               tab_pmtros_tescxp.fec_diapago2%TYPE;
        wdia3               tab_pmtros_tescxp.fec_diapago3%TYPE;
        wnom_festivo        tab_festivos.nom_festivo%TYPE;
        wtabla_err          TEXT;
        wcolumna_err        TEXT;

BEGIN

-- FORMATO: lista blanca de caracteres (mismo patrón que erp_lib en PHP y JS).
-- Un valor vacío o nulo pasa aquí; lo obligatorio lo validan las reglas de abajo.
    IF wnom_archivo IS NOT NULL AND wnom_archivo <> '' AND wnom_archivo !~ '^[A-Za-zÁÉÍÓÚáéíóúÑñÜü0-9 .,&()/''-]+$' THEN
        RAISE EXCEPTION 'El nombre del archivo solo admite letras, números, espacios y los signos . , - & ( ) / ''';
    END IF;

-- VALIDAR QUE LOS CAMPOS NO SEAN NULOS
    IF wnom_archivo IS NULL THEN
        RAISE EXCEPTION 'El nombre del archivo plano no puede ser nulo.';
    END IF;

    IF wid_empresa IS NULL THEN
        RAISE EXCEPTION 'El ID de la empresa no puede ser nulo.';
    END IF;

    IF wnom_empresa IS NULL THEN
        RAISE EXCEPTION 'El nombre de la empresa no puede ser nulo.';
    END IF;

    IF wid_banco IS NULL THEN
        RAISE EXCEPTION 'El ID del banco no puede ser nulo.';
    END IF;

    IF wind_tipocuenta IS NULL THEN
        RAISE EXCEPTION 'El indicador de tipo de cuenta no puede ser nulo.';
    END IF;

    IF wcta_empresa IS NULL THEN
        RAISE EXCEPTION 'La cuenta de la empresa no puede ser nula.';
    END IF;

    IF wfecha_aplicacion IS NULL THEN
        RAISE EXCEPTION 'La fecha de aplicación no puede ser nula.';
    END IF;

-- VALIDAR LONGITUDES (mismos CHECK de la tabla)
    IF LENGTH(TRIM(wnom_archivo)) < 3 OR LENGTH(wnom_archivo) > 30 THEN
        RAISE EXCEPTION 'El nombre del archivo plano debe tener entre 3 y 30 caracteres.';
    END IF;

    IF LENGTH(TRIM(wnom_empresa)) < 5 OR LENGTH(wnom_empresa) > 60 THEN
        RAISE EXCEPTION 'El nombre de la empresa debe tener entre 5 y 60 caracteres.';
    END IF;

-- VALIDAR QUE LA FECHA DE APLICACIÓN NO SEA PASADA
    IF wfecha_aplicacion < CURRENT_DATE THEN
        RAISE EXCEPTION 'La fecha de aplicación no puede ser anterior a la fecha actual.';
    END IF;

-- VALIDAR QUE LA FECHA DE APLICACIÓN SEA UN DÍA DE PAGO (tab_pmtros_tescxp)
-- EXTRACT(ISODOW) devuelve 1 = lunes ... 7 = domingo, igual que fec_diapago1..3
    SELECT fec_diapago1, fec_diapago2, fec_diapago3
      INTO wdia1, wdia2, wdia3
      FROM tab_pmtros_tescxp
     WHERE id_empresa  = wid_empresa
       AND ind_borrado = FALSE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'No hay días de pago configurados en Parámetros de Tesorería para la empresa %.', wid_empresa;
    END IF;

    IF EXTRACT(ISODOW FROM wfecha_aplicacion) NOT IN (wdia1, wdia2, wdia3) THEN
        RAISE EXCEPTION 'La fecha de aplicación % no es un día de pago configurado en Parámetros de Tesorería.', TO_CHAR(wfecha_aplicacion, 'DD/MM/YYYY');
    END IF;

-- VALIDAR QUE LA FECHA DE APLICACIÓN NO SEA FESTIVO
    SELECT nom_festivo INTO wnom_festivo
      FROM tab_festivos
     WHERE fecha       = wfecha_aplicacion
       AND ind_borrado = FALSE
     LIMIT 1;

    IF FOUND THEN
        RAISE EXCEPTION 'La fecha de aplicación % es festivo (%).', TO_CHAR(wfecha_aplicacion, 'DD/MM/YYYY'), wnom_festivo;
    END IF;

-- VALIDAR QUE LA CUENTA DE LA EMPRESA EXISTA Y ESTÉ ACTIVA (FK)
    SELECT id_banco, ind_tipocuenta
      INTO wbanco_cuenta, wtipocuenta_cuenta
      FROM tab_ctas_empresa
     WHERE id_empresa  = wid_empresa
       AND cta_empresa = wcta_empresa
       AND ind_borrado = FALSE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'La cuenta % no está registrada o está inactiva para la empresa %.', wcta_empresa, wid_empresa;
    END IF;

-- VALIDAR QUE EL BANCO Y EL TIPO DE CUENTA SEAN LOS DE ESA CUENTA
    IF wbanco_cuenta <> wid_banco THEN
        RAISE EXCEPTION 'La cuenta % de la empresa pertenece al banco %, no al banco %.', wcta_empresa, wbanco_cuenta, wid_banco;
    END IF;

    IF wtipocuenta_cuenta <> wind_tipocuenta THEN
        RAISE EXCEPTION 'El tipo de cuenta enviado no coincide con el registrado para la cuenta % de la empresa.', wcta_empresa;
    END IF;

-- VALIDAR QUE EL BANCO ESTÉ ACTIVO
    IF NOT EXISTS (SELECT 1 FROM tab_bancos WHERE id_banco = wid_banco AND ind_borrado = FALSE AND ind_estado = TRUE) THEN
        RAISE EXCEPTION 'El banco % no existe o está inactivo.', wid_banco;
    END IF;

-- SI TODO VA BIEN, SE INSERTA (fec_generacion queda NULL e ind_generado en FALSE)
    SELECT COALESCE(MAX(id_archivo_plano), 0) + 1 INTO wid_archivo_plano
      FROM tab_enc_archivo_plano;

    INSERT INTO tab_enc_archivo_plano (id_archivo_plano, nom_archivo, id_empresa, nom_empresa, id_banco,
                                       ind_tipocuenta, cta_empresa, fecha_aplicacion)
    VALUES                            (wid_archivo_plano, TRIM(wnom_archivo), wid_empresa, TRIM(wnom_empresa), wid_banco,
                                       wind_tipocuenta, wcta_empresa, wfecha_aplicacion);

    RETURN TRUE;

EXCEPTION
    -- Campo obligatorio en NULL: se agrega qué tabla y columna, porque el
    -- mensaje general ("Un campo obligatorio está vacío") no lo dice.
    WHEN not_null_violation THEN
        GET STACKED DIAGNOSTICS wtabla_err = TABLE_NAME, wcolumna_err = COLUMN_NAME;
        RAISE EXCEPTION 'ERROR: % (%.%)', fun_mensaje_error(SQLSTATE, SQLERRM), wtabla_err, wcolumna_err;
    -- Registro duplicado: se agrega la tabla y la restricción que lo impidió.
    WHEN unique_violation THEN
        GET STACKED DIAGNOSTICS wtabla_err = TABLE_NAME, wcolumna_err = CONSTRAINT_NAME;
        RAISE EXCEPTION 'ERROR: % (tabla %, restricción %)', fun_mensaje_error(SQLSTATE, SQLERRM), wtabla_err, wcolumna_err;
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE INSERT DE DETALLE DE ARCHIVO PLANO
-- NOTA: Solo cronogramas pendientes. Una cuota va una sola vez al banco desde
--       cada cronograma; si el banco la rechaza, se reprograma en un
--       cronograma nuevo y desde ahí vuelve a un archivo plano.
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_insert_det_archivo_plano (wid_archivo_plano   tab_det_archivo_plano.id_archivo_plano%TYPE,
                                                         wid_cronograma      tab_det_archivo_plano.id_cronograma%TYPE,
                                                         wid_factura         tab_det_archivo_plano.id_factura%TYPE,
                                                         wid_cuota           tab_det_archivo_plano.id_cuota%TYPE,
                                                         wid_tipo            tab_det_archivo_plano.id_tipo%TYPE,
                                                         wid_proveedor       tab_det_archivo_plano.id_proveedor%TYPE,
                                                         wnom_tercero        tab_det_archivo_plano.nom_tercero%TYPE,
                                                         wid_banco           tab_det_archivo_plano.id_banco%TYPE,
                                                         wind_tipocuenta     tab_det_archivo_plano.ind_tipocuenta%TYPE,
                                                         wcta_proveedor      tab_det_archivo_plano.cta_proveedor%TYPE,
                                                         wconcepto           tab_det_archivo_plano.concepto%TYPE) RETURNS BOOLEAN AS
$BODY$

DECLARE wbanco_cuenta       tab_bancoxprov.id_banco%TYPE;
        wtipocuenta_cuenta  tab_bancoxprov.ind_tipocuenta%TYPE;
        wproveedor_factura  tab_cuentasxpagar.id_proveedor%TYPE;
        wval_a_pagar        tab_det_archivo_plano.val_a_pagar%TYPE;
        wcrono_cerrado      tab_enc_cronopagos.ind_estado%TYPE;
        wtabla_err          TEXT;
        wcolumna_err        TEXT;

BEGIN

-- FORMATO: lista blanca de caracteres (mismo patrón que erp_lib en PHP y JS).
-- Un valor vacío o nulo pasa aquí; lo obligatorio lo validan las reglas de abajo.
    IF wconcepto IS NOT NULL AND wconcepto <> '' AND wconcepto !~ '^[A-Za-zÁÉÍÓÚáéíóúÑñÜü0-9 \n\r.,;:¿?¡!()"''%/-]+$' THEN
        RAISE EXCEPTION 'El concepto solo admite letras, números, espacios y los signos . , ; : ¿ ? ¡ ! ( ) - " '' %% /';
    END IF;

-- VALIDAR QUE LOS CAMPOS OBLIGATORIOS NO SEAN NULOS (concepto es opcional)
    IF wid_archivo_plano IS NULL THEN
        RAISE EXCEPTION 'El ID del archivo plano no puede ser nulo.';
    END IF;

    IF wid_cronograma IS NULL THEN
        RAISE EXCEPTION 'El ID del cronograma no puede ser nulo.';
    END IF;

    IF wid_factura IS NULL THEN
        RAISE EXCEPTION 'El ID de la factura no puede ser nulo.';
    END IF;

    IF wid_cuota IS NULL THEN
        RAISE EXCEPTION 'El ID de la cuota no puede ser nulo.';
    END IF;

    IF wid_tipo IS NULL THEN
        RAISE EXCEPTION 'El tipo de documento del proveedor no puede ser nulo.';
    END IF;

    IF wid_proveedor IS NULL THEN
        RAISE EXCEPTION 'El ID del proveedor no puede ser nulo.';
    END IF;

    IF wnom_tercero IS NULL THEN
        RAISE EXCEPTION 'El nombre del proveedor no puede ser nulo.';
    END IF;

    IF wid_banco IS NULL THEN
        RAISE EXCEPTION 'El ID del banco no puede ser nulo.';
    END IF;

    IF wind_tipocuenta IS NULL THEN
        RAISE EXCEPTION 'El indicador de tipo de cuenta no puede ser nulo.';
    END IF;

    IF wcta_proveedor IS NULL THEN
        RAISE EXCEPTION 'La cuenta del proveedor no puede ser nula.';
    END IF;

-- VALIDAR FORMATOS Y LONGITUDES (mismos CHECK de la tabla, con mensaje claro)
    IF wid_tipo !~ '^[A-Z]{2,5}$' THEN
        RAISE EXCEPTION 'El tipo de documento debe tener entre 2 y 5 letras mayúsculas (ej. NIT, CC).';
    END IF;

    IF wid_proveedor !~ '^[A-Z0-9]{7,10}$' THEN
        RAISE EXCEPTION 'El ID del proveedor debe tener entre 7 y 10 caracteres alfanuméricos.';
    END IF;

    IF LENGTH(TRIM(wnom_tercero)) < 4 OR LENGTH(wnom_tercero) > 50 THEN
        RAISE EXCEPTION 'El nombre del proveedor debe tener entre 4 y 50 caracteres.';
    END IF;

    IF LENGTH(wid_banco) < 6 OR LENGTH(wid_banco) > 10 THEN
        RAISE EXCEPTION 'El ID del banco debe tener entre 6 y 10 caracteres.';
    END IF;

    IF LENGTH(wcta_proveedor) < 10 OR LENGTH(wcta_proveedor) > 16 THEN
        RAISE EXCEPTION 'La cuenta del proveedor debe tener entre 10 y 16 caracteres.';
    END IF;

    IF wconcepto IS NOT NULL AND LENGTH(wconcepto) > 80 THEN
        RAISE EXCEPTION 'El concepto no puede superar 80 caracteres.';
    END IF;

-- VALIDAR QUE EL ARCHIVO PLANO EXISTA Y NO ESTÉ GENERADO
    IF NOT EXISTS (SELECT 1 FROM tab_enc_archivo_plano
                    WHERE id_archivo_plano = wid_archivo_plano
                      AND ind_generado     = FALSE) THEN
        RAISE EXCEPTION 'El archivo plano % no existe o ya fue generado.', wid_archivo_plano;
    END IF;

-- LOS ARCHIVOS QUE ENVIARON NÓMINA O FINANCIERO NO ADMITEN CUOTAS DE PROVEEDORES
    IF fun_tipo_archivo_plano(wid_archivo_plano) <> 'PROVEEDORES' THEN
        RAISE EXCEPTION 'El archivo plano % es de %: no se le pueden agregar cuotas de proveedores.', wid_archivo_plano,
            CASE fun_tipo_archivo_plano(wid_archivo_plano) WHEN 'NOMINA' THEN 'nómina' ELSE 'inversiones' END;
    END IF;

-- VALIDAR QUE EL CRONOGRAMA EXISTA Y ESTÉ ACTIVO
    SELECT ind_estado INTO wcrono_cerrado
      FROM tab_enc_cronopagos
     WHERE id_cronograma = wid_cronograma
       AND ind_borrado   = FALSE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'El cronograma % no existe o está inactivo.', wid_cronograma;
    END IF;

-- UN CRONOGRAMA CERRADO (el banco ya respondió todas sus cuotas) NO ADMITE
-- NADA MÁS. Las cuotas rechazadas se reprograman en un cronograma nuevo.
    IF wcrono_cerrado = TRUE THEN
        RAISE EXCEPTION 'El cronograma % ya fue pagado. Si el banco rechazó cuotas, inclúyalas en un cronograma nuevo.', wid_cronograma;
    END IF;

-- UNA CUOTA SOLO VA UNA VEZ AL BANCO DESDE EL MISMO CRONOGRAMA
    IF EXISTS (SELECT 1 FROM tab_det_archivo_plano
                WHERE id_cronograma = wid_cronograma
                  AND id_factura    = wid_factura
                  AND id_cuota      = wid_cuota) THEN
        RAISE EXCEPTION 'La cuota % de la factura % ya se envió al banco desde el cronograma %. Si fue rechazada, inclúyala en un cronograma nuevo.', wid_cuota, wid_factura, wid_cronograma;
    END IF;

-- VALIDAR QUE LA CUOTA ESTÉ PROGRAMADA EN ESE CRONOGRAMA (FK a tab_det_cronopagos)
    IF NOT EXISTS (SELECT 1 FROM tab_det_cronopagos
                    WHERE id_cronograma = wid_cronograma
                      AND id_factura    = wid_factura
                      AND id_cuota      = wid_cuota) THEN
        RAISE EXCEPTION 'La cuota % de la factura % no está programada en el cronograma %.', wid_cuota, wid_factura, wid_cronograma;
    END IF;

-- VALOR A PAGAR: (09-dic) el de la línea del cronograma = cuota menos las notas
-- crédito descontadas. Queda guardado en la línea como historial de lo que se
-- envió al banco, aunque después cambie la factura.
    SELECT val_a_pagar INTO wval_a_pagar
      FROM tab_det_cronopagos
     WHERE id_cronograma = wid_cronograma
       AND id_factura    = wid_factura
       AND id_cuota      = wid_cuota;

    IF wval_a_pagar IS NULL OR wval_a_pagar <= 0 THEN
        RAISE EXCEPTION 'La cuota % de la factura % no tiene valor a pagar (las notas crédito cubrieron toda la cuota).', wid_cuota, wid_factura;
    END IF;

-- VALIDAR QUE LA CUOTA NO ESTÉ YA PAGADA
    IF EXISTS (SELECT 1 FROM tab_cuotasxfactura
                WHERE id_factura = wid_factura
                  AND id_cuota   = wid_cuota
                  AND ind_pagada = TRUE) THEN
        RAISE EXCEPTION 'La cuota % de la factura % ya fue pagada.', wid_cuota, wid_factura;
    END IF;

-- VALIDAR QUE EL PROVEEDOR SEA EL DUEÑO DE LA FACTURA
    SELECT id_proveedor INTO wproveedor_factura
      FROM tab_cuentasxpagar
     WHERE id_factura = wid_factura;

    IF wproveedor_factura IS DISTINCT FROM wid_proveedor THEN
        RAISE EXCEPTION 'La factura % pertenece al proveedor %, no al proveedor %.', wid_factura, wproveedor_factura, wid_proveedor;
    END IF;

-- VALIDAR QUE LA CUOTA NO ESTÉ YA EN ESTE MISMO ARCHIVO (PK)
    IF EXISTS (SELECT 1 FROM tab_det_archivo_plano
                WHERE id_archivo_plano = wid_archivo_plano
                  AND id_factura       = wid_factura
                  AND id_cuota         = wid_cuota) THEN
        RAISE EXCEPTION 'La cuota % de la factura % ya está en el archivo plano %.', wid_cuota, wid_factura, wid_archivo_plano;
    END IF;

-- VALIDAR QUE LA CUOTA NO ESTÉ EN OTRO ARCHIVO PLANO VIGENTE
-- Solo se permite si todas las líneas anteriores de la cuota tienen un pago
-- RECHAZADO (estado_pago = 3) (reintento). Bloquea si está en un archivo sin respuesta del
-- banco, o con un pago PENDIENTE o APROBADO.
    IF EXISTS (SELECT 1
                 FROM tab_det_archivo_plano d
                WHERE d.id_factura = wid_factura
                  AND d.id_cuota   = wid_cuota
                  AND NOT EXISTS (SELECT 1
                                    FROM tab_pagos_cxp p
                                   WHERE p.id_archivo_plano = d.id_archivo_plano
                                     AND p.id_cronograma    = d.id_cronograma
                                     AND p.id_factura       = d.id_factura
                                     AND p.id_cuota         = d.id_cuota
                                     AND p.estado_pago      = 3)) THEN
        RAISE EXCEPTION 'La cuota % de la factura % ya está en otro archivo plano que no ha sido rechazado.', wid_cuota, wid_factura;
    END IF;

-- VALIDAR QUE LA CUENTA DEL PROVEEDOR EXISTA Y ESTÉ ACTIVA (FK a tab_bancoxprov)
    SELECT id_banco, ind_tipocuenta
      INTO wbanco_cuenta, wtipocuenta_cuenta
      FROM tab_bancoxprov
     WHERE id_proveedor  = wid_proveedor
       AND cta_proveedor = wcta_proveedor
       AND ind_borrado   = FALSE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'La cuenta % no está registrada o está inactiva para el proveedor %.', wcta_proveedor, wid_proveedor;
    END IF;

-- VALIDAR QUE EL BANCO Y EL TIPO DE CUENTA COINCIDAN CON LOS DE LA CUENTA
-- (son una copia; si no coinciden, el banco recibiría datos inconsistentes)
    IF wbanco_cuenta <> wid_banco THEN
        RAISE EXCEPTION 'La cuenta % del proveedor % pertenece al banco %, no al banco %.', wcta_proveedor, wid_proveedor, wbanco_cuenta, wid_banco;
    END IF;

    IF wtipocuenta_cuenta <> wind_tipocuenta THEN
        RAISE EXCEPTION 'El tipo de cuenta enviado no coincide con el registrado para la cuenta % del proveedor %.', wcta_proveedor, wid_proveedor;
    END IF;

-- VALIDAR QUE EL BANCO EXISTA Y ESTÉ ACTIVO
    IF NOT EXISTS (SELECT 1 FROM tab_bancos
                    WHERE id_banco    = wid_banco
                      AND ind_borrado = FALSE
                      AND ind_estado  = TRUE) THEN
        RAISE EXCEPTION 'El banco % no existe o está inactivo.', wid_banco;
    END IF;

-- SI TODO VA BIEN, SE INSERTA EN tab_det_archivo_plano
    INSERT INTO tab_det_archivo_plano (id_archivo_plano, id_cronograma, id_factura, id_cuota,
                                       id_tipo, id_proveedor, nom_tercero, id_banco,
                                       ind_tipocuenta, cta_proveedor, val_a_pagar, concepto)
    VALUES                            (wid_archivo_plano, wid_cronograma, wid_factura, wid_cuota,
                                       wid_tipo, wid_proveedor, TRIM(wnom_tercero), wid_banco,
                                       wind_tipocuenta, wcta_proveedor, wval_a_pagar, NULLIF(TRIM(wconcepto), ''));

    RETURN TRUE;

EXCEPTION
    -- Campo obligatorio en NULL: se agrega qué tabla y columna, porque el
    -- mensaje general ("Un campo obligatorio está vacío") no lo dice.
    WHEN not_null_violation THEN
        GET STACKED DIAGNOSTICS wtabla_err = TABLE_NAME, wcolumna_err = COLUMN_NAME;
        RAISE EXCEPTION 'ERROR: % (%.%)', fun_mensaje_error(SQLSTATE, SQLERRM), wtabla_err, wcolumna_err;
    -- Registro duplicado: se agrega la tabla y la restricción que lo impidió.
    WHEN unique_violation THEN
        GET STACKED DIAGNOSTICS wtabla_err = TABLE_NAME, wcolumna_err = CONSTRAINT_NAME;
        RAISE EXCEPTION 'ERROR: % (tabla %, restricción %)', fun_mensaje_error(SQLSTATE, SQLERRM), wtabla_err, wcolumna_err;
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE INSERT DE CÓDIGOS DE RESPUESTA DEL BANCO
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_insert_codigos_respuesta_banco (wid_codigo      tab_codigos_respuesta_banco.id_codigo%TYPE,
                                                               wid_banco       tab_codigos_respuesta_banco.id_banco%TYPE,
                                                               wdes_motivo     tab_codigos_respuesta_banco.des_motivo%TYPE) RETURNS BOOLEAN AS
$BODY$
BEGIN

-- FORMATO: lista blanca de caracteres (mismo patrón que erp_lib en PHP y JS).
-- Un valor vacío o nulo pasa aquí; lo obligatorio lo validan las reglas de abajo.
    IF wid_codigo IS NOT NULL AND wid_codigo <> '' AND wid_codigo !~ '^[A-Za-zÁÉÍÓÚáéíóúÑñÜü0-9.&-]+$' THEN
        RAISE EXCEPTION 'El código solo admite letras, números y los signos . - &';
    END IF;
    IF wdes_motivo IS NOT NULL AND wdes_motivo <> '' AND wdes_motivo !~ '^[A-Za-zÁÉÍÓÚáéíóúÑñÜü0-9 \n\r.,;:¿?¡!()"''%/-]+$' THEN
        RAISE EXCEPTION 'La descripción solo admite letras, números, espacios y los signos . , ; : ¿ ? ¡ ! ( ) - " '' %% /';
    END IF;

-- VALIDAR QUE LOS CAMPOS NO SEAN NULOS
    IF wid_codigo IS NULL THEN
        RAISE EXCEPTION 'El código de respuesta no puede ser nulo.';
    END IF;

    IF wid_banco IS NULL THEN
        RAISE EXCEPTION 'El ID del banco no puede ser nulo.';
    END IF;

    IF wdes_motivo IS NULL THEN
        RAISE EXCEPTION 'La descripción del código no puede ser nula.';
    END IF;

-- VALIDAR LONGITUDES (mismos CHECK de la tabla)
    IF LENGTH(TRIM(wid_codigo)) < 1 OR LENGTH(wid_codigo) > 10 THEN
        RAISE EXCEPTION 'El código de respuesta debe tener entre 1 y 10 caracteres.';
    END IF;

    IF LENGTH(TRIM(wdes_motivo)) < 3 OR LENGTH(wdes_motivo) > 100 THEN
        RAISE EXCEPTION 'La descripción del código debe tener entre 3 y 100 caracteres.';
    END IF;

-- VALIDAR QUE EL BANCO EXISTA Y NO ESTÉ BORRADO
    IF NOT EXISTS (SELECT 1 FROM tab_bancos WHERE id_banco = wid_banco AND ind_borrado = FALSE) THEN
        RAISE EXCEPTION 'El banco % no existe o se encuentra borrado.', wid_banco;
    END IF;

-- VALIDAR QUE EL CÓDIGO NO EXISTA YA PARA ESE BANCO (PK)
    IF EXISTS (SELECT 1 FROM tab_codigos_respuesta_banco WHERE id_codigo = wid_codigo AND id_banco = wid_banco) THEN
        RAISE EXCEPTION 'El código % ya está registrado para el banco %.', wid_codigo, wid_banco;
    END IF;

-- SI TODO VA BIEN, SE INSERTA (ind_borrado QUEDA EN FALSE POR EL DEFAULT)
    INSERT INTO tab_codigos_respuesta_banco (id_codigo, id_banco, des_motivo)
    VALUES                                  (TRIM(wid_codigo), wid_banco, TRIM(wdes_motivo));

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE INSERT DE BANCOS
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_insert_bancos (wid_banco     tab_bancos.id_banco%TYPE,
                                              wnom_banco     tab_bancos.nom_banco%TYPE,
                                              wind_estado    tab_bancos.ind_estado%TYPE) RETURNS BOOLEAN AS
$BODY$
BEGIN

-- FORMATO: lista blanca de caracteres (mismo patrón que erp_lib en PHP y JS).
-- Un valor vacío o nulo pasa aquí; lo obligatorio lo validan las reglas de abajo.
    IF wid_banco IS NOT NULL AND wid_banco <> '' AND wid_banco !~ '^[A-Za-zÁÉÍÓÚáéíóúÑñÜü0-9.&-]+$' THEN
        RAISE EXCEPTION 'El código del banco solo admite letras, números y los signos . - &';
    END IF;
    IF wnom_banco IS NOT NULL AND wnom_banco <> '' AND wnom_banco !~ '^[A-Za-zÁÉÍÓÚáéíóúÑñÜü0-9 .,&()/''-]+$' THEN
        RAISE EXCEPTION 'El nombre del banco solo admite letras, números, espacios y los signos . , - & ( ) / ''';
    END IF;

-- VALIDAR QUE EL ID DEL BANCO NO SEA NULO
    IF wid_banco IS NULL THEN
        RAISE EXCEPTION 'El ID del banco no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL NOMBRE DEL BANCO NO SEA NULO
    IF wnom_banco IS NULL THEN
        RAISE EXCEPTION 'El nombre del banco no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL INDICADOR DE ESTADO NO SEA NULO
    IF wind_estado IS NULL THEN
        RAISE EXCEPTION 'El indicador de estado no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL NOMBRE DEL BANCO NO SEA VACÍO
    IF wnom_banco = '' THEN
        RAISE EXCEPTION 'El nombre del banco no puede estar vacío.';
    END IF;

-- VALIDAR QUE EL BANCO NO EXISTA YA (PK)
    IF EXISTS (SELECT 1 FROM tab_bancos WHERE id_banco = wid_banco) THEN
        RAISE EXCEPTION 'El banco % ya existe.', wid_banco;
    END IF;

-- VALIDAR QUE EL ID DEL BANCO TENGA ENTRE 6 Y 10 CARACTERES
    IF LENGTH(wid_banco) < 6 OR LENGTH(wid_banco) > 10 THEN
        RAISE EXCEPTION 'El ID del banco debe tener entre 6 y 10 caracteres.';
    END IF;

-- VALIDAR QUE EL NOMBRE DEL BANCO TENGA ENTRE 4 Y 50 CARACTERES
    IF LENGTH(wnom_banco) < 4 OR LENGTH(wnom_banco) > 50 THEN
        RAISE EXCEPTION 'El nombre del banco debe tener entre 4 y 50 caracteres.';
    END IF;

-- SI TODO VA BIEN, SE INSERTA EN tab_bancos (ind_borrado QUEDA EN FALSE POR EL DEFAULT DE LA TABLA)
    INSERT INTO tab_bancos (id_banco, nom_banco, ind_estado)
    VALUES                 (wid_banco, wnom_banco, wind_estado);

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN AUXILIAR: CERRAR EL CRONOGRAMA CUANDO EL BANCO YA LO PROCESÓ
-- El cronograma pasa a "pagado" (ind_estado = TRUE) cuando TODAS sus cuotas
-- tienen respuesta definitiva del banco: pagada (pago APROBADO) o con un pago
-- RECHAZADO. No importa que algunas hayan sido rechazadas: el cronograma ya se
-- pagó y queda cerrado (no se edita ni se borra). Las cuotas rechazadas siguen
-- sin pagar y se pueden reintentar en un archivo plano nuevo.
-- Una cuota sin enviar, en un archivo sin respuesta o con pago PENDIENTE (1)
-- deja el cronograma abierto.
-- (cxp-nomina 30-nov) Las NÓMINAS del cronograma cuentan igual: cada empleado
-- de cada nómina programada debe tener respuesta definitiva del banco
-- (APROBADO o RECHAZADO) en el archivo plano que salió de este cronograma.
-- La usan fun_insert_pagos_cxp, fun_update_pagos_cxp, fun_insert_pagos_nomina
-- y fun_update_pagos_nomina. No se llama desde PHP.
-- Devuelve TRUE si cerró el cronograma en esta llamada.
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_cerrar_cronograma_procesado (wid_cronograma  tab_enc_cronopagos.id_cronograma%TYPE) RETURNS BOOLEAN AS
$BODY$
BEGIN

    UPDATE tab_enc_cronopagos e
    SET    ind_estado = TRUE
    WHERE  e.id_cronograma = wid_cronograma
      AND  e.ind_estado    = FALSE
      AND  (EXISTS (SELECT 1 FROM tab_det_cronopagos        d WHERE d.id_cronograma = e.id_cronograma)
         OR EXISTS (SELECT 1 FROM tab_det_cronopagos_nomina n WHERE n.id_cronograma = e.id_cronograma))
      -- Cuotas de facturas: pagadas o rechazadas
      AND  NOT EXISTS (SELECT 1
                         FROM tab_det_cronopagos d
                         JOIN tab_cuotasxfactura c ON c.id_factura = d.id_factura
                                                  AND c.id_cuota   = d.id_cuota
                        WHERE d.id_cronograma = e.id_cronograma
                          AND c.ind_pagada    = FALSE
                          AND NOT EXISTS (SELECT 1
                                            FROM tab_pagos_cxp p
                                           WHERE p.id_cronograma = d.id_cronograma
                                             AND p.id_factura    = d.id_factura
                                             AND p.id_cuota      = d.id_cuota
                                             AND p.estado_pago   = 3))
      -- Empleados de las nóminas: con respuesta definitiva del banco
      AND  NOT EXISTS (SELECT 1
                         FROM tab_det_cronopagos_nomina n
                         JOIN tab_det_cxp_nomina        dc ON dc.id_cxp_nomina = n.id_cxp_nomina
                        WHERE n.id_cronograma = e.id_cronograma
                          AND NOT EXISTS (SELECT 1
                                            FROM tab_det_archivo_nomina da
                                            JOIN tab_pagos_nomina       p  ON p.id_archivo_plano = da.id_archivo_plano
                                                                          AND p.ano_nomina       = da.ano_nomina
                                                                          AND p.mes_nomina       = da.mes_nomina
                                                                          AND p.val_periodo      = da.val_periodo
                                                                          AND p.id_empleado      = da.id_empleado
                                           WHERE da.id_cronograma = n.id_cronograma
                                             AND da.id_cxp_nomina = n.id_cxp_nomina
                                             AND da.id_empleado   = dc.id_empleado
                                             AND p.estado_pago   IN (2, 3)));

    RETURN FOUND;
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN AUXILIAR: EFECTOS DE UN PAGO APROBADO
-- La usan fun_insert_pagos_cxp y fun_update_pagos_cxp cuando el pago queda
-- en 2 (APROBADO). No se llama desde PHP.
--   1) Marca la cuota como pagada (trg_actualizar_saldo_factura descuenta el
--      saldo de la factura y trg_actualizar_saldo_proveedor la deuda).
--   2) Cierra el cronograma si ya todas sus cuotas tienen respuesta definitiva.
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_aplicar_pago_aprobado (wid_factura      tab_pagos_cxp.id_factura%TYPE,
                                                      wid_cuota        tab_pagos_cxp.id_cuota%TYPE,
                                                      wid_cronograma   tab_pagos_cxp.id_cronograma%TYPE) RETURNS VOID AS
$BODY$
BEGIN

    UPDATE tab_cuotasxfactura
    SET    ind_pagada = TRUE
    WHERE  id_factura = wid_factura
      AND  id_cuota   = wid_cuota
      AND  ind_pagada = FALSE;
    PERFORM fun_pagar_nc_compro(wid_cronograma, wid_factura, wid_cuota);   -- (09-dic) sus notas crédito quedan pagadas
    PERFORM fun_cerrar_cronograma_procesado(wid_cronograma);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE INSERT DE PAGOS DE CUENTAS POR PAGAR
-- NOTA: Registra la respuesta del banco para UNA línea de un archivo plano.
--       Toma de la línea id_cronograma y val_a_pagar, y del encabezado el
--       banco; por eso PHP solo manda archivo, factura, cuota, fecha, estado
--       y código.
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_insert_pagos_cxp (wid_archivo_plano  tab_pagos_cxp.id_archivo_plano%TYPE,
                                                 wid_factura        tab_pagos_cxp.id_factura%TYPE,
                                                 wid_cuota          tab_pagos_cxp.id_cuota%TYPE,
                                                 wfec_pago          tab_pagos_cxp.fec_pago%TYPE,
                                                 westado_pago       tab_pagos_cxp.estado_pago%TYPE,
                                                 wid_codigo         tab_pagos_cxp.id_codigo%TYPE) RETURNS BOOLEAN AS
$BODY$

DECLARE wid_pago        tab_pagos_cxp.id_pago%TYPE;
        wid_cronograma  tab_det_archivo_plano.id_cronograma%TYPE;
        wval_pago       tab_det_archivo_plano.val_a_pagar%TYPE;
        wid_banco       tab_enc_archivo_plano.id_banco%TYPE;
        wind_generado   tab_enc_archivo_plano.ind_generado%TYPE;
        wfec_generacion tab_enc_archivo_plano.fec_generacion%TYPE;

BEGIN

-- VALIDAR QUE LOS CAMPOS NO SEAN NULOS
    IF wid_archivo_plano IS NULL THEN
        RAISE EXCEPTION 'El ID del archivo plano no puede ser nulo.';
    END IF;

    IF wid_factura IS NULL THEN
        RAISE EXCEPTION 'El ID de la factura no puede ser nulo.';
    END IF;

    IF wid_cuota IS NULL THEN
        RAISE EXCEPTION 'El ID de la cuota no puede ser nulo.';
    END IF;

    IF wfec_pago IS NULL THEN
        RAISE EXCEPTION 'La fecha de pago no puede ser nula.';
    END IF;

    IF westado_pago IS NULL THEN
        RAISE EXCEPTION 'El estado del pago no puede ser nulo.';
    END IF;

    IF wid_codigo IS NULL THEN
        RAISE EXCEPTION 'El código de respuesta del banco no puede ser nulo.';
    END IF;

-- VALIDAR EL ESTADO (1 = PENDIENTE, 2 = APROBADO, 3 = RECHAZADO)
    IF westado_pago NOT IN (1, 2, 3) THEN
        RAISE EXCEPTION 'El estado % no es válido: debe ser 1 (Pendiente), 2 (Aprobado) o 3 (Rechazado).', westado_pago;
    END IF;

-- VALIDAR QUE EL ARCHIVO PLANO EXISTA Y YA ESTÉ GENERADO (ENVIADO AL BANCO)
    SELECT id_banco, ind_generado, fec_generacion
      INTO wid_banco, wind_generado, wfec_generacion
      FROM tab_enc_archivo_plano
     WHERE id_archivo_plano = wid_archivo_plano;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'El archivo plano % no existe.', wid_archivo_plano;
    END IF;

    IF wind_generado = FALSE THEN
        RAISE EXCEPTION 'El archivo plano % todavía no ha sido generado; no puede tener respuesta del banco.', wid_archivo_plano;
    END IF;

-- VALIDAR QUE LA CUOTA ESTÉ EN ESE ARCHIVO Y TRAER CRONOGRAMA Y VALOR
    SELECT id_cronograma, val_a_pagar
      INTO wid_cronograma, wval_pago
      FROM tab_det_archivo_plano
     WHERE id_archivo_plano = wid_archivo_plano
       AND id_factura       = wid_factura
       AND id_cuota         = wid_cuota;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'La cuota % de la factura % no está en el archivo plano %.', wid_cuota, wid_factura, wid_archivo_plano;
    END IF;

-- VALIDAR QUE ESA LÍNEA NO TENGA YA UNA RESPUESTA REGISTRADA
    IF EXISTS (SELECT 1 FROM tab_pagos_cxp
                WHERE id_archivo_plano = wid_archivo_plano
                  AND id_factura       = wid_factura
                  AND id_cuota         = wid_cuota) THEN
        RAISE EXCEPTION 'La cuota % de la factura % ya tiene una respuesta registrada en el archivo plano %. Si está pendiente, actualícela.', wid_cuota, wid_factura, wid_archivo_plano;
    END IF;

-- VALIDAR QUE LA CUOTA NO ESTÉ YA PAGADA
    IF EXISTS (SELECT 1 FROM tab_cuotasxfactura
                WHERE id_factura = wid_factura
                  AND id_cuota   = wid_cuota
                  AND ind_pagada = TRUE) THEN
        RAISE EXCEPTION 'La cuota % de la factura % ya fue pagada.', wid_cuota, wid_factura;
    END IF;

-- VALIDAR QUE EL CÓDIGO EXISTA Y ESTÉ ACTIVO PARA EL BANCO DEL ARCHIVO
    IF NOT EXISTS (SELECT 1 FROM tab_codigos_respuesta_banco
                    WHERE id_codigo   = wid_codigo
                      AND id_banco    = wid_banco
                      AND ind_borrado = FALSE) THEN
        RAISE EXCEPTION 'El código % no existe o está inactivo para el banco % del archivo plano.', wid_codigo, wid_banco;
    END IF;

-- VALIDAR LA FECHA DE PAGO: NO FUTURA NI ANTERIOR A LA GENERACIÓN DEL ARCHIVO
    IF wfec_pago > CURRENT_DATE THEN
        RAISE EXCEPTION 'La fecha de pago no puede ser futura.';
    END IF;

    IF wfec_generacion IS NOT NULL AND wfec_pago < wfec_generacion THEN
        RAISE EXCEPTION 'La fecha de pago no puede ser anterior a la generación del archivo plano (%).', TO_CHAR(wfec_generacion, 'DD/MM/YYYY');
    END IF;

-- SI TODO VA BIEN, SE INSERTA EN tab_pagos_cxp
    SELECT COALESCE(MAX(id_pago), 0) + 1 INTO wid_pago
      FROM tab_pagos_cxp;

    INSERT INTO tab_pagos_cxp (id_pago, id_factura, id_cuota, id_archivo_plano, id_cronograma,
                               fec_pago, val_pago, estado_pago, id_codigo, id_banco)
    VALUES                    (wid_pago, wid_factura, wid_cuota, wid_archivo_plano, wid_cronograma,
                               wfec_pago, wval_pago, westado_pago, wid_codigo, wid_banco);

-- APROBADO: cuota pagada y, si ya no queda nada por responder, cronograma cerrado.
-- RECHAZADO: la cuota sigue sin pagar, pero también puede cerrar el cronograma.
    IF westado_pago = 2 THEN
        PERFORM fun_aplicar_pago_aprobado(wid_factura, wid_cuota, wid_cronograma);
    ELSIF westado_pago = 3 THEN
        -- (09-dic) Las notas crédito de la cuota vuelven a quedar por aplicar
        PERFORM fun_liberar_nc_compro(wid_cronograma, wid_factura, wid_cuota, COALESCE(fun_usuario_erp(), 'SISTEMA'), 'El banco rechazó el pago');
        PERFORM fun_cerrar_cronograma_procesado(wid_cronograma);
    END IF;
    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN AUXILIAR: ¿DE QUÉ ES UN ARCHIVO PLANO?
-- El encabezado (tab_enc_archivo_plano) es el mismo para todos los archivos:
-- no guarda el tipo. Se sabe por la tabla de detalle que tiene sus líneas:
--     tab_det_archivo_nomina     → 'NOMINA'       (lo envió Gestión Humana)
--     tab_det_archivo_inversion  → 'INVERSION'    (lo envió el área Financiera)
--     tab_det_archivo_plano      → 'PROVEEDORES'  (lo armó Tesorería; también
--                                                   un encabezado aún sin líneas)
-- NULL si el archivo no existe.
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_tipo_archivo_plano (wid_archivo_plano  tab_enc_archivo_plano.id_archivo_plano%TYPE) RETURNS VARCHAR AS
$BODY$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM tab_enc_archivo_plano WHERE id_archivo_plano = wid_archivo_plano) THEN
        RETURN NULL;
    END IF;

    IF EXISTS (SELECT 1 FROM tab_det_archivo_nomina WHERE id_archivo_plano = wid_archivo_plano) THEN
        RETURN 'NOMINA';
    END IF;

    IF EXISTS (SELECT 1 FROM tab_det_archivo_inversion WHERE id_archivo_plano = wid_archivo_plano) THEN
        RETURN 'INVERSION';
    END IF;

    RETURN 'PROVEEDORES';
END;
$BODY$
LANGUAGE PLPGSQL STABLE;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN AUXILIAR: PRÓXIMA FECHA DE APLICACIÓN VÁLIDA DESDE UNA FECHA
-- Misma regla que fun_insert_enc_archivo_plano: no pasada, día de pago de
-- Parámetros de Tesorería y no festivo. NULL si no hay días de pago
-- configurados o no se encuentra una en 120 días.
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_proxima_fecha_pago (wid_empresa  tab_pmtros_tescxp.id_empresa%TYPE,
                                                   wdesde       DATE) RETURNS DATE AS
$BODY$
DECLARE wdia1   tab_pmtros_tescxp.fec_diapago1%TYPE;
        wdia2   tab_pmtros_tescxp.fec_diapago2%TYPE;
        wdia3   tab_pmtros_tescxp.fec_diapago3%TYPE;
        wfecha  DATE;
BEGIN
    SELECT fec_diapago1, fec_diapago2, fec_diapago3
      INTO wdia1, wdia2, wdia3
      FROM tab_pmtros_tescxp
     WHERE id_empresa  = wid_empresa
       AND ind_borrado = FALSE;

    IF NOT FOUND THEN
        RETURN NULL;
    END IF;

    wfecha := GREATEST(COALESCE(wdesde, CURRENT_DATE), CURRENT_DATE);
    FOR i IN 0..120 LOOP
        IF EXTRACT(ISODOW FROM wfecha) IN (wdia1, wdia2, wdia3)
           AND NOT EXISTS (SELECT 1 FROM tab_festivos WHERE fecha = wfecha AND ind_borrado = FALSE) THEN
            RETURN wfecha;
        END IF;
        wfecha := wfecha + 1;
    END LOOP;

    RETURN NULL;
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN: ENVIAR NÓMINA A TESORERÍA
-- La llama el botón "Enviar a Tesorería" del módulo de Nómina.
--
--   SELECT fun_enviar_nomina_tesoreria(2026, 11, 2);   -- devuelve el id de la cuenta por pagar de nómina
--
-- (cxp-nomina 30-nov) Ya NO crea el archivo plano. Crea una CUENTA POR PAGAR
-- DE NÓMINA (tab_enc_cxp_nomina + tab_det_cxp_nomina) que Tesorería revisa en
-- Cuentas por pagar → Nómina, programa en un cronograma de pagos y desde ahí
-- genera el archivo plano. La cuenta de origen y la fecha de pago las elige
-- Tesorería al generar el archivo, por eso aquí ya no se piden.
--
-- - Toma los empleados del periodo con estado_pago 0 (sin enviar) o 3
--   (rechazados por el banco: se reenvían con la cuenta corregida), que no
--   estén marcados como pagados (ind_pagado) y con neto mayor a cero.
-- - Desde el envío, la nómina ya no se puede volver a liquidar
--   (trg_bloquear_nomina_enviada) hasta que Tesorería la devuelva.
-- - Valida banco y cuenta de cada empleado; si alguno falla no se envía nada
--   y el mensaje dice quiénes.
-- - Guarda una copia de los datos bancarios y del neto de cada empleado.
-- - Deja los empleados enviados en estado_pago = 1 (y sin archivo plano).
-- - Nombre: NOMINA_2026_11_P2, y _R2, _R3... en los reenvíos del periodo.
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_enviar_nomina_tesoreria (wano_nomina   tab_nomina.ano_nomina%TYPE,
                                                        wmes_nomina   tab_nomina.mes_nomina%TYPE,
                                                        wval_periodo  tab_nomina.val_periodo%TYPE) RETURNS DECIMAL AS
$BODY$

DECLARE wid_cxp_nomina      tab_enc_cxp_nomina.id_cxp_nomina%TYPE;
        wnum_envio          tab_enc_cxp_nomina.num_envio%TYPE;
        wnom_cxp_nomina     tab_enc_cxp_nomina.nom_cxp_nomina%TYPE;
        wcantidad           INTEGER;
        wtotal              NUMERIC;
        werrores            TEXT;
        wcant_errores       INTEGER;

BEGIN

-- VALIDAR PARÁMETROS
    IF wano_nomina IS NULL OR wmes_nomina IS NULL OR wval_periodo IS NULL THEN
        RAISE EXCEPTION 'Indique año, mes y periodo de la nómina a enviar.';
    END IF;

    IF wmes_nomina NOT BETWEEN 1 AND 12 THEN
        RAISE EXCEPTION 'El mes % no es válido.', wmes_nomina;
    END IF;

    IF wval_periodo NOT IN (1, 2) THEN
        RAISE EXCEPTION 'El periodo % no es válido: debe ser 1 o 2.', wval_periodo;
    END IF;

-- VALIDAR QUE LA NÓMINA DEL PERIODO EXISTA
    IF NOT EXISTS (SELECT 1 FROM tab_nomina
                    WHERE ano_nomina  = wano_nomina
                      AND mes_nomina  = wmes_nomina
                      AND val_periodo = wval_periodo
                      AND ind_borrado IS NOT TRUE) THEN
        RAISE EXCEPTION 'No hay nómina liquidada para %-%, periodo %.', wano_nomina, LPAD(wmes_nomina::TEXT, 2, '0'), wval_periodo;
    END IF;

-- BLOQUEAR LOS REGISTROS DEL PERIODO: si alguien da doble clic, la segunda
-- llamada espera aquí y después ya no encuentra empleados pendientes.
    PERFORM 1
       FROM tab_nomina
      WHERE ano_nomina  = wano_nomina
        AND mes_nomina  = wmes_nomina
        AND val_periodo = wval_periodo
        AND ind_borrado = FALSE
      FOR UPDATE;

-- ¿HAY EMPLEADOS PARA ENVIAR? (sin enviar o rechazados, con neto mayor a cero)
    SELECT COUNT(id_empleado), COALESCE(SUM(val_neto), 0)
      INTO wcantidad, wtotal
      FROM tab_nomina
     WHERE ano_nomina  = wano_nomina
       AND mes_nomina  = wmes_nomina
       AND val_periodo = wval_periodo
       AND ind_borrado = FALSE
       AND estado_pago IN (0, 3)
       AND ind_pagado  IS NOT TRUE
       AND val_neto    > 0;

    IF wcantidad = 0 THEN
        RAISE EXCEPTION 'No hay empleados pendientes de enviar en %-%, periodo %: ya fueron enviados a Tesorería o pagados.',
            wano_nomina, LPAD(wmes_nomina::TEXT, 2, '0'), wval_periodo;
    END IF;

    IF wtotal > 9999999999 THEN
        RAISE EXCEPTION 'El total de la nómina (%) supera el máximo que admite una cuenta por pagar (9.999.999.999).', wtotal;
    END IF;

-- VALIDAR DATOS BANCARIOS DE CADA EMPLEADO (se listan todos los que fallan)
    SELECT COUNT(x.motivo),
           STRING_AGG(x.motivo, '; ' ORDER BY x.motivo)
      INTO wcant_errores, werrores
      FROM (SELECT TRIM(e.nom_empleado || ' ' || e.ape_empleado) || ' (' || n.id_empleado || '): ' ||
                   CASE
                       WHEN e.id_empleado IS NULL                                 THEN 'no existe en Empleados'
                       WHEN COALESCE(TRIM(e.id_banco), '') = ''                   THEN 'sin banco'
                       WHEN b.id_banco IS NULL                                    THEN 'el banco ' || e.id_banco || ' no existe'
                       WHEN b.ind_borrado OR NOT b.ind_estado                     THEN 'el banco ' || b.nom_banco || ' está inactivo'
                       WHEN COALESCE(e.num_cuenta, '') !~ '^[0-9]{6,20}$'         THEN 'número de cuenta no válido (solo dígitos, 6 a 20)'
                       WHEN COALESCE(e.id_tipo, '') !~ '^[A-Z]{2,5}$'             THEN 'tipo de documento no válido'
                   END AS motivo
              FROM tab_nomina          n
              LEFT JOIN tab_empleados  e ON e.id_empleado = n.id_empleado
              LEFT JOIN tab_bancos     b ON b.id_banco    = e.id_banco
             WHERE n.ano_nomina  = wano_nomina
               AND n.mes_nomina  = wmes_nomina
               AND n.val_periodo = wval_periodo
               AND n.ind_borrado = FALSE
               AND n.estado_pago IN (0, 3)
               AND n.ind_pagado  IS NOT TRUE
               AND n.val_neto    > 0) x
     WHERE x.motivo IS NOT NULL;

    IF wcant_errores > 0 THEN
        RAISE EXCEPTION 'No se envió la nómina: % empleado(s) con datos bancarios incompletos. %', wcant_errores, werrores;
    END IF;

-- NÚMERO DE ENVÍO Y NOMBRE: NOMINA_2026_11_P2, y _R2, _R3... si el periodo
-- ya se había enviado antes (aunque Tesorería lo haya devuelto)
    LOCK TABLE tab_enc_cxp_nomina IN SHARE ROW EXCLUSIVE MODE;   -- el MAX + 1 no se cruza con otro envío

    SELECT COALESCE(MAX(num_envio), 0) + 1 INTO wnum_envio
      FROM tab_enc_cxp_nomina
     WHERE ano_nomina  = wano_nomina
       AND mes_nomina  = wmes_nomina
       AND val_periodo = wval_periodo;

    wnom_cxp_nomina := 'NOMINA_' || wano_nomina || '_' || LPAD(wmes_nomina::TEXT, 2, '0') || '_P' || wval_periodo
                    || CASE WHEN wnum_envio > 1 THEN '_R' || wnum_envio ELSE '' END;

    SELECT COALESCE(MAX(id_cxp_nomina), 0) + 1 INTO wid_cxp_nomina
      FROM tab_enc_cxp_nomina;

-- ENCABEZADO: la "foto" del envío (empleados y total)
    INSERT INTO tab_enc_cxp_nomina (id_cxp_nomina, nom_cxp_nomina, ano_nomina, mes_nomina, val_periodo,
                                    num_envio, cant_empleados, val_total, id_usuario_envio)
    VALUES                         (wid_cxp_nomina, wnom_cxp_nomina, wano_nomina, wmes_nomina, wval_periodo,
                                    wnum_envio, wcantidad, wtotal, fun_usuario_erp());

-- DETALLE: copia de los datos bancarios del empleado y el neto a pagar
    INSERT INTO tab_det_cxp_nomina (id_cxp_nomina, id_empleado,
                                    id_tipo, nom_empleado, id_banco, ind_tipocuenta, num_cuenta, val_a_pagar)
    SELECT wid_cxp_nomina, n.id_empleado,
           e.id_tipo,
           LEFT(TRIM(e.nom_empleado || ' ' || e.ape_empleado), 100),
           e.id_banco,
           COALESCE(e.ind_tipocuenta, FALSE),
           e.num_cuenta,
           n.val_neto
      FROM tab_nomina    n
      JOIN tab_empleados e ON e.id_empleado = n.id_empleado
     WHERE n.ano_nomina  = wano_nomina
       AND n.mes_nomina  = wmes_nomina
       AND n.val_periodo = wval_periodo
       AND n.ind_borrado = FALSE
       AND n.estado_pago IN (0, 3)
       AND n.ind_pagado  IS NOT TRUE
       AND n.val_neto    > 0;

-- MARCAR LOS EMPLEADOS COMO ENVIADOS A TESORERÍA (todavía sin archivo plano)
    UPDATE tab_nomina n
       SET estado_pago      = 1,
           fec_pago         = NULL,
           id_archivo_plano = NULL
      FROM tab_enc_cxp_nomina e
      JOIN tab_det_cxp_nomina d ON d.id_cxp_nomina = e.id_cxp_nomina
     WHERE e.id_cxp_nomina = wid_cxp_nomina
       AND n.ano_nomina    = e.ano_nomina
       AND n.mes_nomina    = e.mes_nomina
       AND n.val_periodo   = e.val_periodo
       AND n.id_empleado   = d.id_empleado;

    RETURN wid_cxp_nomina;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN AUXILIAR: ESTADO DE UNA CUENTA POR PAGAR DE NÓMINA
-- El estado no se guarda: sale de dónde está la nómina en el flujo.
--     DEVUELTA      Tesorería la devolvió a Gestión Humana
--     PENDIENTE     recibida, falta incluirla en un cronograma
--     PROGRAMADA    está en un cronograma, sin archivo plano
--     EN_ARCHIVO    tiene archivo plano, todavía sin descargar
--     EN_BANCO      archivo descargado; faltan respuestas del banco
--     PAGADA        el banco aprobó a todos los empleados
--     CON_RECHAZOS  el banco ya respondió todo y rechazó a alguno
--                   (Gestión Humana corrige y los reenvía: cuenta por pagar nueva)
-- NULL si no existe.
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_estado_cxp_nomina (wid_cxp_nomina  tab_enc_cxp_nomina.id_cxp_nomina%TYPE) RETURNS VARCHAR AS
$BODY$
DECLARE wind_devuelta   tab_enc_cxp_nomina.ind_devuelta%TYPE;
        wid_archivo     tab_det_archivo_nomina.id_archivo_plano%TYPE;
        wind_generado   tab_enc_archivo_plano.ind_generado%TYPE;
        wsin_respuesta  INTEGER;
        wrechazados     INTEGER;
BEGIN
    SELECT ind_devuelta INTO wind_devuelta
      FROM tab_enc_cxp_nomina
     WHERE id_cxp_nomina = wid_cxp_nomina;

    IF NOT FOUND THEN
        RETURN NULL;
    END IF;

    IF wind_devuelta THEN
        RETURN 'DEVUELTA';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM tab_det_cronopagos_nomina WHERE id_cxp_nomina = wid_cxp_nomina) THEN
        RETURN 'PENDIENTE';
    END IF;

    SELECT da.id_archivo_plano INTO wid_archivo
      FROM tab_det_archivo_nomina da
     WHERE da.id_cxp_nomina = wid_cxp_nomina
     LIMIT 1;

    IF NOT FOUND THEN
        RETURN 'PROGRAMADA';
    END IF;

    SELECT ind_generado INTO wind_generado
      FROM tab_enc_archivo_plano
     WHERE id_archivo_plano = wid_archivo;

    IF NOT wind_generado THEN
        RETURN 'EN_ARCHIVO';
    END IF;

    -- Cada línea del archivo tiene a lo sumo una respuesta (fun_insert_pagos_nomina)
    SELECT COUNT(da.id_empleado) FILTER (WHERE p.estado_pago IS NULL OR p.estado_pago = 1),
           COUNT(da.id_empleado) FILTER (WHERE p.estado_pago = 3)
      INTO wsin_respuesta, wrechazados
      FROM tab_det_archivo_nomina da
      LEFT JOIN tab_pagos_nomina  p ON p.id_archivo_plano = da.id_archivo_plano
                                   AND p.ano_nomina       = da.ano_nomina
                                   AND p.mes_nomina       = da.mes_nomina
                                   AND p.val_periodo      = da.val_periodo
                                   AND p.id_empleado      = da.id_empleado
     WHERE da.id_archivo_plano = wid_archivo
       AND da.id_cxp_nomina    = wid_cxp_nomina;

    IF wsin_respuesta > 0 THEN
        RETURN 'EN_BANCO';
    END IF;

    RETURN CASE WHEN wrechazados > 0 THEN 'CON_RECHAZOS' ELSE 'PAGADA' END;
END;
$BODY$
LANGUAGE PLPGSQL STABLE;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE INSERT: PROGRAMAR UNA NÓMINA EN UN CRONOGRAMA DE PAGOS
-- La nómina entra completa (todos sus empleados) y a un solo cronograma.
-- Solo cronogramas pendientes y nóminas PENDIENTES (recibidas, sin programar).
-- val_a_pagar es el total de la nómina; trg_calcular_total_cronograma_nomina
-- lo suma al total del cronograma.
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_insert_det_cronopagos_nomina (wid_cronograma  tab_det_cronopagos_nomina.id_cronograma%TYPE,
                                                             wid_cxp_nomina  tab_det_cronopagos_nomina.id_cxp_nomina%TYPE) RETURNS BOOLEAN AS
$BODY$
DECLARE wcxp            RECORD;
        wcrono_cerrado  tab_enc_cronopagos.ind_estado%TYPE;
        wid_crono_prev  tab_det_cronopagos_nomina.id_cronograma%TYPE;
        wtotal          NUMERIC;
BEGIN

    IF wid_cronograma IS NULL THEN
        RAISE EXCEPTION 'El ID del cronograma no puede ser nulo.';
    END IF;

    IF wid_cxp_nomina IS NULL THEN
        RAISE EXCEPTION 'El ID de la nómina por pagar no puede ser nulo.';
    END IF;

-- EL CRONOGRAMA EXISTE, ESTÁ ACTIVO Y PENDIENTE
    SELECT ind_estado INTO wcrono_cerrado
      FROM tab_enc_cronopagos
     WHERE id_cronograma = wid_cronograma
       AND ind_borrado   = FALSE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'El cronograma % no existe o está inactivo.', wid_cronograma;
    END IF;

    IF wcrono_cerrado THEN
        RAISE EXCEPTION 'El cronograma % ya fue pagado: no admite más pagos.', wid_cronograma;
    END IF;

-- LA NÓMINA EXISTE Y NO FUE DEVUELTA (FOR UPDATE: dos programaciones a la vez no la duplican)
    SELECT nom_cxp_nomina, ind_devuelta INTO wcxp
      FROM tab_enc_cxp_nomina
     WHERE id_cxp_nomina = wid_cxp_nomina
       FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'La nómina por pagar % no existe.', wid_cxp_nomina;
    END IF;

    IF wcxp.ind_devuelta THEN
        RAISE EXCEPTION 'La nómina % fue devuelta a Gestión Humana y no se puede programar.', wcxp.nom_cxp_nomina;
    END IF;

-- UNA NÓMINA VA A UN SOLO CRONOGRAMA
    SELECT id_cronograma INTO wid_crono_prev
      FROM tab_det_cronopagos_nomina
     WHERE id_cxp_nomina = wid_cxp_nomina;

    IF FOUND THEN
        RAISE EXCEPTION 'La nómina % ya está programada en el cronograma %.', wcxp.nom_cxp_nomina, wid_crono_prev;
    END IF;

-- VALOR: la suma de sus empleados
    SELECT COALESCE(SUM(val_a_pagar), 0) INTO wtotal
      FROM tab_det_cxp_nomina
     WHERE id_cxp_nomina = wid_cxp_nomina;

    IF wtotal <= 0 THEN
        RAISE EXCEPTION 'La nómina % no tiene empleados por pagar.', wcxp.nom_cxp_nomina;
    END IF;

    INSERT INTO tab_det_cronopagos_nomina (id_cronograma, id_cxp_nomina, val_a_pagar)
    VALUES                                (wid_cronograma, wid_cxp_nomina, wtotal);

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN: CREAR EL ARCHIVO PLANO DE UNA NÓMINA PROGRAMADA
-- La llama Archivo plano → Nuevo archivo plano, eligiendo un cronograma y una
-- de sus nóminas. Encabezado + líneas en UNA sola llamada: si algo falla,
-- PostgreSQL deshace todo. Devuelve el id del archivo plano.
--
-- - El encabezado lo valida fun_insert_enc_archivo_plano (cuenta de origen
--   activa, día de pago, no festivo...), igual que los de proveedores.
-- - Las líneas son la copia de tab_det_cxp_nomina (lo que envió Gestión
--   Humana), con id_cronograma e id_cxp_nomina.
-- - Una nómina va en un solo archivo. Si hay que corregir el archivo antes de
--   descargarlo, se anula (fun_anular_archivo_nomina) y se crea otro.
-- - Deja en tab_nomina el archivo de cada empleado (id_archivo_plano).
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_crear_archivo_nomina (wnom_archivo        tab_enc_archivo_plano.nom_archivo%TYPE,
                                                     wid_empresa         tab_enc_archivo_plano.id_empresa%TYPE,
                                                     wnom_empresa        tab_enc_archivo_plano.nom_empresa%TYPE,
                                                     wid_banco           tab_enc_archivo_plano.id_banco%TYPE,
                                                     wind_tipocuenta     tab_enc_archivo_plano.ind_tipocuenta%TYPE,
                                                     wcta_empresa        tab_enc_archivo_plano.cta_empresa%TYPE,
                                                     wfecha_aplicacion   tab_enc_archivo_plano.fecha_aplicacion%TYPE,
                                                     wid_cronograma      tab_det_cronopagos_nomina.id_cronograma%TYPE,
                                                     wid_cxp_nomina      tab_det_cronopagos_nomina.id_cxp_nomina%TYPE,
                                                     wconcepto           tab_det_archivo_nomina.concepto%TYPE) RETURNS DECIMAL AS
$BODY$
DECLARE wid_archivo_plano   tab_enc_archivo_plano.id_archivo_plano%TYPE;
        wcxp                RECORD;
        wcrono              RECORD;
        wid_archivo_prev    tab_det_archivo_nomina.id_archivo_plano%TYPE;
        wconcepto_final     tab_det_archivo_nomina.concepto%TYPE;
        wcant_errores       INTEGER;
        werrores            TEXT;
BEGIN

-- FORMATO: lista blanca de caracteres (mismo patrón que erp_lib en PHP y JS).
-- El nombre lo valida fun_insert_enc_archivo_plano; el concepto va directo al detalle.
    IF wconcepto IS NOT NULL AND wconcepto <> '' AND wconcepto !~ '^[A-Za-zÁÉÍÓÚáéíóúÑñÜü0-9 \n\r.,;:¿?¡!()"''%/-]+$' THEN
        RAISE EXCEPTION 'El concepto solo admite letras, números, espacios y los signos . , ; : ¿ ? ¡ ! ( ) - " '' %% /';
    END IF;

    IF wid_cronograma IS NULL OR wid_cxp_nomina IS NULL THEN
        RAISE EXCEPTION 'Indique el cronograma y la nómina del archivo plano.';
    END IF;

-- FORMATO DEL CONCEPTO (mismo patrón que fun_insert_det_archivo_plano)
    IF wconcepto IS NOT NULL AND wconcepto <> '' AND wconcepto !~ '^[A-Za-zÁÉÍÓÚáéíóúÑñÜü0-9 \n\r.,;:¿?¡!()"''%/-]+$' THEN
        RAISE EXCEPTION 'El concepto solo admite letras, números, espacios y los signos . , ; : ¿ ? ¡ ! ( ) - " '' %% /';
    END IF;

    IF wconcepto IS NOT NULL AND LENGTH(wconcepto) > 80 THEN
        RAISE EXCEPTION 'El concepto no puede superar 80 caracteres.';
    END IF;

-- LA NÓMINA ESTÁ PROGRAMADA EN ESE CRONOGRAMA (FOR UPDATE: dos archivos a la vez no la duplican)
    PERFORM 1
       FROM tab_det_cronopagos_nomina
      WHERE id_cronograma = wid_cronograma
        AND id_cxp_nomina = wid_cxp_nomina
        FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'La nómina % no está programada en el cronograma %.', wid_cxp_nomina, wid_cronograma;
    END IF;

    SELECT nom_cxp_nomina, ano_nomina, mes_nomina, val_periodo, ind_devuelta INTO wcxp
      FROM tab_enc_cxp_nomina
     WHERE id_cxp_nomina = wid_cxp_nomina;

    IF wcxp.ind_devuelta THEN
        RAISE EXCEPTION 'La nómina % fue devuelta a Gestión Humana.', wcxp.nom_cxp_nomina;
    END IF;

-- EL CRONOGRAMA SIGUE PENDIENTE
    SELECT ind_estado, ind_borrado INTO wcrono
      FROM tab_enc_cronopagos
     WHERE id_cronograma = wid_cronograma;

    IF wcrono.ind_borrado THEN
        RAISE EXCEPTION 'El cronograma % está inactivo.', wid_cronograma;
    END IF;

    IF wcrono.ind_estado THEN
        RAISE EXCEPTION 'El cronograma % ya fue pagado.', wid_cronograma;
    END IF;

-- UNA NÓMINA VA EN UN SOLO ARCHIVO PLANO
    SELECT id_archivo_plano INTO wid_archivo_prev
      FROM tab_det_archivo_nomina
     WHERE id_cxp_nomina = wid_cxp_nomina
     LIMIT 1;

    IF FOUND THEN
        RAISE EXCEPTION 'La nómina % ya está en el archivo plano %. Si hay que corregirlo y no se ha descargado, anúlelo y cree uno nuevo.',
            wcxp.nom_cxp_nomina, wid_archivo_prev;
    END IF;

-- LOS EMPLEADOS SIGUEN ENVIADOS A TESORERÍA (estado_pago = 1)
    IF EXISTS (SELECT 1
                 FROM tab_enc_cxp_nomina e
                 JOIN tab_det_cxp_nomina d ON d.id_cxp_nomina = e.id_cxp_nomina
                 JOIN tab_nomina         n ON n.ano_nomina  = e.ano_nomina
                                          AND n.mes_nomina  = e.mes_nomina
                                          AND n.val_periodo = e.val_periodo
                                          AND n.id_empleado = d.id_empleado
                WHERE e.id_cxp_nomina = wid_cxp_nomina
                  AND n.estado_pago  <> 1) THEN
        RAISE EXCEPTION 'La nómina % tiene empleados que ya no están pendientes de pago en Gestión Humana. Revise con Nómina antes de generar el archivo.',
            wcxp.nom_cxp_nomina;
    END IF;

-- LOS BANCOS DE DESTINO SIGUEN ACTIVOS
    SELECT COUNT(d.id_cxp_nomina), STRING_AGG(d.nom_empleado || ' (' || b.nom_banco || ')', ', ' ORDER BY d.nom_empleado)
      INTO wcant_errores, werrores
      FROM tab_det_cxp_nomina d
      JOIN tab_bancos         b ON b.id_banco = d.id_banco
     WHERE d.id_cxp_nomina = wid_cxp_nomina
       AND (b.ind_borrado OR NOT b.ind_estado);

    IF wcant_errores > 0 THEN
        RAISE EXCEPTION 'No se puede generar el archivo: % empleado(s) tienen la cuenta en un banco inactivo: %. Quite la nómina del cronograma y devuélvala a Gestión Humana para que corrija las cuentas.',
            wcant_errores, werrores;
    END IF;

-- ENCABEZADO (las mismas validaciones de todos los archivos planos)
    LOCK TABLE tab_enc_archivo_plano IN SHARE ROW EXCLUSIVE MODE;   -- el MAX + 1 no se cruza con otro archivo

    PERFORM fun_insert_enc_archivo_plano(wnom_archivo, wid_empresa, wnom_empresa, wid_banco,
                                         wind_tipocuenta, wcta_empresa, wfecha_aplicacion);

    SELECT MAX(id_archivo_plano) INTO wid_archivo_plano
      FROM tab_enc_archivo_plano;

-- DETALLE: la copia que envió Gestión Humana
    wconcepto_final := COALESCE(NULLIF(TRIM(wconcepto), ''),
                                'Nomina ' || wcxp.ano_nomina || '-' || LPAD(wcxp.mes_nomina::TEXT, 2, '0') || ' periodo ' || wcxp.val_periodo);

    INSERT INTO tab_det_archivo_nomina (id_archivo_plano, ano_nomina, mes_nomina, val_periodo, id_empleado,
                                        id_tipo, nom_empleado, id_banco, ind_tipocuenta, num_cuenta,
                                        val_a_pagar, concepto, id_cronograma, id_cxp_nomina)
    SELECT wid_archivo_plano, wcxp.ano_nomina, wcxp.mes_nomina, wcxp.val_periodo, d.id_empleado,
           d.id_tipo, d.nom_empleado, d.id_banco, d.ind_tipocuenta, d.num_cuenta,
           d.val_a_pagar, wconcepto_final, wid_cronograma, wid_cxp_nomina
      FROM tab_det_cxp_nomina d
     WHERE d.id_cxp_nomina = wid_cxp_nomina;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'La nómina % no tiene empleados por pagar.', wcxp.nom_cxp_nomina;
    END IF;

-- Gestión Humana ve en qué archivo va cada empleado
    UPDATE tab_nomina n
       SET id_archivo_plano = wid_archivo_plano
      FROM tab_enc_cxp_nomina e
      JOIN tab_det_cxp_nomina d ON d.id_cxp_nomina = e.id_cxp_nomina
     WHERE e.id_cxp_nomina = wid_cxp_nomina
       AND n.ano_nomina    = e.ano_nomina
       AND n.mes_nomina    = e.mes_nomina
       AND n.val_periodo   = e.val_periodo
       AND n.id_empleado   = d.id_empleado
       AND n.estado_pago   = 1;

    RETURN wid_archivo_plano;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN AUXILIAR: REFLEJAR LA RESPUESTA DEL BANCO EN tab_nomina
-- 2 = APROBADO → empleado PAGADO (con la fecha del banco)
-- 3 = RECHAZADO → empleado RECHAZADO (Nómina corrige la cuenta y lo reenvía)
-- 1 = PENDIENTE → sigue enviado
-- Si con este pago ya no queda ningún empleado del periodo por pagar (neto
-- mayor a cero), se marca el PERIODO como pagado con fun_marcar_nomina_pagada
-- (la función de Nómina: ind_pagado y bloqueo de novedades). Si esa función
-- no existe o falla, se pone ind_pagado = TRUE directamente y se deja un
-- WARNING en el log: el pago del banco ya ocurrió y no se puede perder.
-- No se llama desde PHP.
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_aplicar_respuesta_nomina (wano_nomina   tab_nomina.ano_nomina%TYPE,
                                                         wmes_nomina   tab_nomina.mes_nomina%TYPE,
                                                         wval_periodo  tab_nomina.val_periodo%TYPE,
                                                         wid_empleado  tab_nomina.id_empleado%TYPE,
                                                         westado_pago  tab_pagos_nomina.estado_pago%TYPE,
                                                         wfec_pago     tab_pagos_nomina.fec_pago%TYPE) RETURNS VOID AS
$BODY$
BEGIN
    IF westado_pago = 2 THEN
        UPDATE tab_nomina
           SET estado_pago = 2,
               fec_pago    = wfec_pago
         WHERE ano_nomina  = wano_nomina
           AND mes_nomina  = wmes_nomina
           AND val_periodo = wval_periodo
           AND id_empleado = wid_empleado;

        -- ¿Quedó todo el periodo pagado?
        IF NOT EXISTS (SELECT 1 FROM tab_nomina
                        WHERE ano_nomina  = wano_nomina
                          AND mes_nomina  = wmes_nomina
                          AND val_periodo = wval_periodo
                          AND ind_borrado IS NOT TRUE
                          AND val_neto    > 0
                          AND estado_pago <> 2)
           AND EXISTS (SELECT 1 FROM tab_nomina
                        WHERE ano_nomina  = wano_nomina
                          AND mes_nomina  = wmes_nomina
                          AND val_periodo = wval_periodo
                          AND ind_borrado IS NOT TRUE
                          AND ind_pagado  IS NOT TRUE) THEN
            BEGIN
                IF EXISTS (SELECT 1 FROM pg_proc WHERE proname = 'fun_marcar_nomina_pagada') THEN
                    -- Literales enteros: sirven si la función recibe INTEGER o DECIMAL
                    EXECUTE format('SELECT fun_marcar_nomina_pagada(%s, %s, %s)',
                                   wano_nomina::INTEGER, wmes_nomina::INTEGER, wval_periodo::INTEGER);
                ELSE
                    RAISE EXCEPTION 'fun_marcar_nomina_pagada no existe';
                END IF;
            EXCEPTION WHEN OTHERS THEN
                RAISE WARNING 'Nómina %-%-% pagada por el banco, pero fun_marcar_nomina_pagada falló (%). Se marca ind_pagado directamente.',
                    wano_nomina, wmes_nomina, wval_periodo, SQLERRM;
                UPDATE tab_nomina
                   SET ind_pagado = TRUE
                 WHERE ano_nomina  = wano_nomina
                   AND mes_nomina  = wmes_nomina
                   AND val_periodo = wval_periodo
                   AND ind_borrado IS NOT TRUE;
            END;
        END IF;
    ELSIF westado_pago = 3 THEN
        UPDATE tab_nomina
           SET estado_pago = 3,
               fec_pago    = NULL
         WHERE ano_nomina  = wano_nomina
           AND mes_nomina  = wmes_nomina
           AND val_periodo = wval_periodo
           AND id_empleado = wid_empleado
           AND estado_pago = 1;
    END IF;
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE INSERT DE PAGOS DE NÓMINA
-- Registra la respuesta del banco para UNA línea de un archivo de nómina.
-- El valor sale de la línea del archivo y el banco del encabezado.
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_insert_pagos_nomina (wid_archivo_plano  tab_pagos_nomina.id_archivo_plano%TYPE,
                                                    wano_nomina        tab_pagos_nomina.ano_nomina%TYPE,
                                                    wmes_nomina        tab_pagos_nomina.mes_nomina%TYPE,
                                                    wval_periodo       tab_pagos_nomina.val_periodo%TYPE,
                                                    wid_empleado       tab_pagos_nomina.id_empleado%TYPE,
                                                    wfec_pago          tab_pagos_nomina.fec_pago%TYPE,
                                                    westado_pago       tab_pagos_nomina.estado_pago%TYPE,
                                                    wid_codigo         tab_pagos_nomina.id_codigo%TYPE) RETURNS BOOLEAN AS
$BODY$
DECLARE wid_pago        tab_pagos_nomina.id_pago_nomina%TYPE;
        wval_pago       tab_det_archivo_nomina.val_a_pagar%TYPE;
        wid_cronograma  tab_det_archivo_nomina.id_cronograma%TYPE;
        wid_banco       tab_enc_archivo_plano.id_banco%TYPE;
        wind_generado   tab_enc_archivo_plano.ind_generado%TYPE;
        wfec_generacion tab_enc_archivo_plano.fec_generacion%TYPE;
BEGIN

    IF wid_archivo_plano IS NULL OR wano_nomina IS NULL OR wmes_nomina IS NULL
       OR wval_periodo IS NULL OR wid_empleado IS NULL THEN
        RAISE EXCEPTION 'Archivo plano, periodo y empleado son obligatorios.';
    END IF;

    IF wfec_pago IS NULL THEN
        RAISE EXCEPTION 'La fecha de pago no puede ser nula.';
    END IF;

    IF westado_pago IS NULL OR westado_pago NOT IN (1, 2, 3) THEN
        RAISE EXCEPTION 'El estado % no es válido: debe ser 1 (Pendiente), 2 (Aprobado) o 3 (Rechazado).', westado_pago;
    END IF;

    IF wid_codigo IS NULL THEN
        RAISE EXCEPTION 'El código de respuesta del banco no puede ser nulo.';
    END IF;

-- EL ARCHIVO EXISTE, ES DE NÓMINA Y YA SE GENERÓ
    SELECT id_banco, ind_generado, fec_generacion
      INTO wid_banco, wind_generado, wfec_generacion
      FROM tab_enc_archivo_plano
     WHERE id_archivo_plano = wid_archivo_plano;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'El archivo plano % no existe.', wid_archivo_plano;
    END IF;

    IF fun_tipo_archivo_plano(wid_archivo_plano) <> 'NOMINA' THEN
        RAISE EXCEPTION 'El archivo plano % no es de nómina.', wid_archivo_plano;
    END IF;

    IF NOT wind_generado THEN
        RAISE EXCEPTION 'El archivo plano % todavía no ha sido generado; no puede tener respuesta del banco.', wid_archivo_plano;
    END IF;

-- EL EMPLEADO ESTÁ EN ESE ARCHIVO (y de qué cronograma salió)
    SELECT val_a_pagar, id_cronograma INTO wval_pago, wid_cronograma
      FROM tab_det_archivo_nomina
     WHERE id_archivo_plano = wid_archivo_plano
       AND ano_nomina       = wano_nomina
       AND mes_nomina       = wmes_nomina
       AND val_periodo      = wval_periodo
       AND id_empleado      = wid_empleado;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'El empleado % no está en el archivo plano %.', wid_empleado, wid_archivo_plano;
    END IF;

-- ESA LÍNEA NO TIENE YA UNA RESPUESTA
    IF EXISTS (SELECT 1 FROM tab_pagos_nomina
                WHERE id_archivo_plano = wid_archivo_plano
                  AND ano_nomina       = wano_nomina
                  AND mes_nomina       = wmes_nomina
                  AND val_periodo      = wval_periodo
                  AND id_empleado      = wid_empleado) THEN
        RAISE EXCEPTION 'El empleado % ya tiene una respuesta registrada en el archivo plano %. Si está pendiente, actualícela.', wid_empleado, wid_archivo_plano;
    END IF;

-- NO ESTÁ YA PAGADO EN ESE PERIODO
    IF westado_pago = 2 AND EXISTS (SELECT 1 FROM tab_pagos_nomina
                                     WHERE ano_nomina  = wano_nomina
                                       AND mes_nomina  = wmes_nomina
                                       AND val_periodo = wval_periodo
                                       AND id_empleado = wid_empleado
                                       AND estado_pago = 2) THEN
        RAISE EXCEPTION 'La nómina del empleado % de %-%, periodo % ya fue pagada.', wid_empleado, wano_nomina, wmes_nomina, wval_periodo;
    END IF;

-- CÓDIGO ACTIVO PARA EL BANCO DEL ARCHIVO
    IF NOT EXISTS (SELECT 1 FROM tab_codigos_respuesta_banco
                    WHERE id_codigo   = wid_codigo
                      AND id_banco    = wid_banco
                      AND ind_borrado = FALSE) THEN
        RAISE EXCEPTION 'El código % no existe o está inactivo para el banco % del archivo plano.', wid_codigo, wid_banco;
    END IF;

-- FECHA: NO FUTURA NI ANTERIOR A LA GENERACIÓN
    IF wfec_pago > CURRENT_DATE THEN
        RAISE EXCEPTION 'La fecha de pago no puede ser futura.';
    END IF;

    IF wfec_generacion IS NOT NULL AND wfec_pago < wfec_generacion THEN
        RAISE EXCEPTION 'La fecha de pago no puede ser anterior a la generación del archivo plano (%).', TO_CHAR(wfec_generacion, 'DD/MM/YYYY');
    END IF;

    SELECT COALESCE(MAX(id_pago_nomina), 0) + 1 INTO wid_pago FROM tab_pagos_nomina;

    INSERT INTO tab_pagos_nomina (id_pago_nomina, id_archivo_plano, ano_nomina, mes_nomina, val_periodo, id_empleado,
                                  fec_pago, val_pago, estado_pago, id_codigo, id_banco)
    VALUES                       (wid_pago, wid_archivo_plano, wano_nomina, wmes_nomina, wval_periodo, wid_empleado,
                                  wfec_pago, wval_pago, westado_pago, wid_codigo, wid_banco);

    PERFORM fun_aplicar_respuesta_nomina(wano_nomina, wmes_nomina, wval_periodo, wid_empleado, westado_pago, wfec_pago);

-- (cxp-nomina 30-nov) Si con esta respuesta el banco ya respondió todo el
-- cronograma (cuotas y empleados), se cierra. Los archivos viejos, que Nómina
-- enviaba directo, no tienen cronograma.
    IF wid_cronograma IS NOT NULL AND westado_pago IN (2, 3) THEN
        PERFORM fun_cerrar_cronograma_procesado(wid_cronograma);
    END IF;

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- INTEGRACIÓN CON EL ÁREA FINANCIERA: PAGO DE INVERSIONES
-- Mismo modelo que Nómina: Financiero envía sus cuotas aprobadas, Tesorería
-- las saca en un archivo plano y la respuesta del banco deja cada cuota
-- PAGADA o RECHAZADA en tab_cuotas_inversion (tabla del módulo Financiero).
--
-- El encabezado del archivo es el normal (tab_enc_archivo_plano, sin
-- columnas extra); las líneas van en tab_det_archivo_inversion y las
-- respuestas del banco en tab_pagos_inversion.
--
-- tab_cuotas_inversion.estado_pago
--     0 = SIN ENVIAR     1 = ENVIADA A TESORERÍA (pendiente del banco)
--     2 = PAGADA         3 = RECHAZADA POR EL BANCO (se puede reenviar)
--------------------------------------------------------------------------------------------------------------------------------------

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN: ENVIAR CUOTAS DE INVERSIONES A TESORERÍA
-- La llama el botón "Enviar cuotas a Tesorería" del módulo Financiero.
--
--   SELECT fun_enviar_inversiones_tesoreria(CURRENT_DATE);   -- devuelve el id del archivo plano
--
-- - Toma las cuotas APROBADAS, con valor mayor a cero, vencidas hasta la
--   fecha de corte, con estado_pago 0 (sin enviar) o 3 (rechazadas por el
--   banco: se reenvían con la cuenta corregida), de inversiones VIGENTES,
--   RENOVADAS o VENCIDAS.
-- - Desde el envío, la cuota y su inversión no se pueden modificar (triggers
--   del módulo Financiero) hasta que Tesorería devuelva el archivo.
-- - Valida inversor, banco y cuenta de cada cuota; si alguna falla no se
--   envía nada y el mensaje dice cuáles.
-- - Encabezado normal: la primera cuenta activa de la empresa y la próxima
--   fecha de pago válida. Tesorería puede cambiar cuenta, fecha y nombre
--   antes de descargarlo.
-- - Nombre: INVERSION_2026_11_14 (fecha de corte), y _R2, _R3... si ese
--   corte ya se había enviado antes.
-- - Deja las cuotas enviadas en estado_pago = 1.
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_enviar_inversiones_tesoreria (wfec_corte  DATE) RETURNS DECIMAL AS
$BODY$

DECLARE wid_archivo_plano   tab_enc_archivo_plano.id_archivo_plano%TYPE;
        wid_empresa         tab_pmtros_grales.id_empresa%TYPE;
        wnom_empresa        tab_pmtros_grales.nom_empresa%TYPE;
        wcta                RECORD;
        wfecha_aplicacion   DATE;
        wnom_base           VARCHAR(30);
        wnom_archivo        tab_enc_archivo_plano.nom_archivo%TYPE;
        wenvios_previos     INTEGER;
        wcantidad           INTEGER;
        werrores            TEXT;
        wcant_errores       INTEGER;

BEGIN

-- VALIDAR PARÁMETROS
    IF wfec_corte IS NULL THEN
        RAISE EXCEPTION 'Indique la fecha de corte: se envían las cuotas aprobadas que vencen hasta ese día.';
    END IF;

-- BLOQUEAR LAS CUOTAS CANDIDATAS: si alguien da doble clic, la segunda
-- llamada espera aquí y después ya no encuentra cuotas pendientes.
    PERFORM 1
       FROM tab_cuotas_inversion
      WHERE ind_aprobada    = TRUE
        AND estado_pago     IN (0, 3)
        AND fec_vencimiento <= wfec_corte
      FOR UPDATE;

-- ¿HAY CUOTAS PARA ENVIAR?
    SELECT COUNT(c.id_cuota) INTO wcantidad
      FROM tab_cuotas_inversion c
      JOIN tab_inversiones      n ON n.id_proyecto = c.id_proyecto AND n.id_inversor = c.id_inversor
     WHERE c.ind_aprobada     = TRUE
       AND c.estado_pago      IN (0, 3)
       AND c.fec_vencimiento  <= wfec_corte
       AND c.val_neto         > 0
       AND n.ind_borrado      = FALSE
       AND n.estado_inversion IN ('VIGENTE', 'RENOVADA', 'VENCIDA');

    IF wcantidad = 0 THEN
        RAISE EXCEPTION 'No hay cuotas de inversiones aprobadas y pendientes de enviar con vencimiento hasta el %.', TO_CHAR(wfec_corte, 'DD/MM/YYYY');
    END IF;

-- VALIDAR LOS DATOS BANCARIOS DE CADA CUOTA (se listan todas las que fallan)
    SELECT COUNT(x.motivo),
           STRING_AGG(x.motivo, '; ' ORDER BY x.motivo)
      INTO wcant_errores, werrores
      FROM (SELECT COALESCE(TRIM(i.nom_inversor), '') || ' (' || c.id_inversor || ', proyecto ' || c.id_proyecto || ', cuota ' || c.id_cuota || '): ' ||
                   CASE
                       WHEN i.id_inversor IS NULL                                 THEN 'no existe en Inversores'
                       WHEN i.ind_borrado OR i.estado_inversor <> 'ACTIVO'        THEN 'el inversor no está activo'
                       WHEN COALESCE(TRIM(i.id_banco), '') = ''                   THEN 'sin banco'
                       WHEN b.id_banco IS NULL                                    THEN 'el banco ' || i.id_banco || ' no existe'
                       WHEN b.ind_borrado OR NOT b.ind_estado                     THEN 'el banco ' || b.nom_banco || ' está inactivo'
                       WHEN COALESCE(i.num_cuenta, '') !~ '^[0-9]{6,20}$'         THEN 'número de cuenta no válido (solo dígitos, 6 a 20)'
                       WHEN COALESCE(i.id_tipo, '') !~ '^[A-Z]{2,5}$'             THEN 'tipo de documento no válido'
                       WHEN LENGTH(TRIM(COALESCE(i.nom_inversor, ''))) < 3        THEN 'nombre del inversor no válido'
                       WHEN c.val_neto > 9999999999                               THEN 'el valor supera el máximo de un pago por archivo plano (9.999.999.999)'
                   END AS motivo
              FROM tab_cuotas_inversion c
              JOIN tab_inversiones      n ON n.id_proyecto = c.id_proyecto AND n.id_inversor = c.id_inversor
              LEFT JOIN tab_inversores  i ON i.id_inversor = c.id_inversor
              LEFT JOIN tab_bancos      b ON b.id_banco    = i.id_banco
             WHERE c.ind_aprobada     = TRUE
               AND c.estado_pago      IN (0, 3)
               AND c.fec_vencimiento  <= wfec_corte
               AND c.val_neto         > 0
               AND n.ind_borrado      = FALSE
               AND n.estado_inversion IN ('VIGENTE', 'RENOVADA', 'VENCIDA')) x
     WHERE x.motivo IS NOT NULL;

    IF wcant_errores > 0 THEN
        RAISE EXCEPTION 'No se enviaron las inversiones: % cuota(s) con datos incompletos. %', wcant_errores, werrores;
    END IF;

-- EMPRESA (Parámetros Generales)
    SELECT id_empresa, nom_empresa
      INTO wid_empresa, wnom_empresa
      FROM tab_pmtros_grales
     WHERE ind_borrado = FALSE
     ORDER BY id_empresa
     LIMIT 1;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'No hay empresa configurada en Parámetros Generales.';
    END IF;

-- CUENTA DE ORIGEN: la primera cuenta activa de la empresa con banco activo
-- (mismo orden que el select de Archivo Plano). Tesorería la puede cambiar.
    SELECT c.cta_empresa, c.id_banco, c.ind_tipocuenta
      INTO wcta
      FROM tab_ctas_empresa c
      JOIN tab_bancos       b ON b.id_banco = c.id_banco
     WHERE c.id_empresa  = wid_empresa
       AND c.ind_borrado = FALSE
       AND b.ind_borrado = FALSE
       AND b.ind_estado  = TRUE
     ORDER BY b.nom_banco, c.cta_empresa
     LIMIT 1;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Tesorería no tiene cuentas bancarias activas para pagar las inversiones. Avise a Tesorería.';
    END IF;

-- FECHA DE APLICACIÓN: próximo día de pago que no sea festivo
    IF NOT EXISTS (SELECT 1 FROM tab_pmtros_tescxp WHERE id_empresa = wid_empresa AND ind_borrado = FALSE) THEN
        RAISE EXCEPTION 'Tesorería no tiene configurados los días de pago (Parámetros de Tesorería). Avise a Tesorería.';
    END IF;

    wfecha_aplicacion := fun_proxima_fecha_pago(wid_empresa, CURRENT_DATE);
    IF wfecha_aplicacion IS NULL THEN
        RAISE EXCEPTION 'No se encontró una fecha de pago válida en los próximos 120 días. Revise Parámetros de Tesorería y Festivos.';
    END IF;

-- NOMBRE: INVERSION_2026_11_14, y _R2, _R3... si ese corte ya se envió antes.
-- El encabezado no guarda la fecha de corte: se cuentan los archivos de
-- inversiones (los que tienen líneas en tab_det_archivo_inversion) con ese nombre.
    wnom_base := 'INVERSION_' || TO_CHAR(wfec_corte, 'YYYY_MM_DD');

    SELECT COUNT(a.id_archivo_plano) INTO wenvios_previos
      FROM tab_enc_archivo_plano a
     WHERE (a.nom_archivo = wnom_base OR a.nom_archivo LIKE wnom_base || '\_R%')
       AND EXISTS (SELECT 1 FROM tab_det_archivo_inversion d WHERE d.id_archivo_plano = a.id_archivo_plano);

    wnom_archivo := wnom_base || CASE WHEN wenvios_previos > 0 THEN '_R' || (wenvios_previos + 1) ELSE '' END;

-- ENCABEZADO (el mismo de todos los archivos planos)
    LOCK TABLE tab_enc_archivo_plano IN SHARE ROW EXCLUSIVE MODE;   -- el MAX + 1 no se cruza con otro envío

    SELECT COALESCE(MAX(id_archivo_plano), 0) + 1 INTO wid_archivo_plano
      FROM tab_enc_archivo_plano;

    INSERT INTO tab_enc_archivo_plano (id_archivo_plano, nom_archivo, id_empresa, nom_empresa, id_banco,
                                       ind_tipocuenta, cta_empresa, fecha_aplicacion)
    VALUES                            (wid_archivo_plano, wnom_archivo, wid_empresa, TRIM(wnom_empresa), wcta.id_banco,
                                       wcta.ind_tipocuenta, wcta.cta_empresa, wfecha_aplicacion);

-- DETALLE: copia de los datos bancarios del inversor y el neto a pagar
    INSERT INTO tab_det_archivo_inversion (id_archivo_plano, id_proyecto, id_inversor, id_cuota,
                                           id_tipo, nom_inversor, id_banco, ind_tipocuenta, num_cuenta,
                                           val_a_pagar, concepto)
    SELECT wid_archivo_plano, c.id_proyecto, c.id_inversor, c.id_cuota,
           i.id_tipo,
           LEFT(TRIM(i.nom_inversor), 100),
           i.id_banco,
           COALESCE(i.ind_tipocuenta, FALSE),
           i.num_cuenta,
           c.val_neto,
           LEFT('Inversion ' || c.id_proyecto || ' cuota ' || c.id_cuota, 80)
      FROM tab_cuotas_inversion c
      JOIN tab_inversiones      n ON n.id_proyecto = c.id_proyecto AND n.id_inversor = c.id_inversor
      JOIN tab_inversores       i ON i.id_inversor = c.id_inversor
     WHERE c.ind_aprobada     = TRUE
       AND c.estado_pago      IN (0, 3)
       AND c.fec_vencimiento  <= wfec_corte
       AND c.val_neto         > 0
       AND n.ind_borrado      = FALSE
       AND n.estado_inversion IN ('VIGENTE', 'RENOVADA', 'VENCIDA');

-- MARCAR LAS CUOTAS COMO ENVIADAS
    UPDATE tab_cuotas_inversion c
       SET estado_pago      = 1,
           fec_pago         = NULL,
           id_archivo_plano = wid_archivo_plano
      FROM tab_det_archivo_inversion d
     WHERE d.id_archivo_plano = wid_archivo_plano
       AND c.id_proyecto      = d.id_proyecto
       AND c.id_inversor      = d.id_inversor
       AND c.id_cuota         = d.id_cuota;

    RETURN wid_archivo_plano;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN AUXILIAR: REFLEJAR LA RESPUESTA DEL BANCO EN tab_cuotas_inversion
-- 2 = APROBADO  → cuota PAGADA (con la fecha del banco). Si era la última
--                 por pagar, el trigger de Financiero deja la inversión LIQUIDADA.
-- 3 = RECHAZADO → cuota RECHAZADA (Financiero corrige la cuenta y la reenvía)
-- 1 = PENDIENTE → sigue enviada
-- No se llama desde PHP.
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_aplicar_respuesta_inversion (wid_proyecto  tab_cuotas_inversion.id_proyecto%TYPE,
                                                            wid_inversor  tab_cuotas_inversion.id_inversor%TYPE,
                                                            wid_cuota     tab_cuotas_inversion.id_cuota%TYPE,
                                                            westado_pago  tab_pagos_inversion.estado_pago%TYPE,
                                                            wfec_pago     tab_pagos_inversion.fec_pago%TYPE) RETURNS VOID AS
$BODY$
BEGIN
    IF westado_pago = 2 THEN
        UPDATE tab_cuotas_inversion
           SET estado_pago = 2,
               fec_pago    = wfec_pago
         WHERE id_proyecto = wid_proyecto
           AND id_inversor = wid_inversor
           AND id_cuota    = wid_cuota;
    ELSIF westado_pago = 3 THEN
        UPDATE tab_cuotas_inversion
           SET estado_pago = 3,
               fec_pago    = NULL
         WHERE id_proyecto = wid_proyecto
           AND id_inversor = wid_inversor
           AND id_cuota    = wid_cuota
           AND estado_pago = 1;
    END IF;
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE INSERT DE PAGOS DE INVERSIONES
-- Registra la respuesta del banco para UNA línea de un archivo de inversiones.
-- El valor sale de la línea del archivo y el banco del encabezado.
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_insert_pagos_inversion (wid_archivo_plano  tab_pagos_inversion.id_archivo_plano%TYPE,
                                                       wid_proyecto       tab_pagos_inversion.id_proyecto%TYPE,
                                                       wid_inversor       tab_pagos_inversion.id_inversor%TYPE,
                                                       wid_cuota          tab_pagos_inversion.id_cuota%TYPE,
                                                       wfec_pago          tab_pagos_inversion.fec_pago%TYPE,
                                                       westado_pago       tab_pagos_inversion.estado_pago%TYPE,
                                                       wid_codigo         tab_pagos_inversion.id_codigo%TYPE) RETURNS BOOLEAN AS
$BODY$
DECLARE wid_pago        tab_pagos_inversion.id_pago_inversion%TYPE;
        wval_pago       tab_det_archivo_inversion.val_a_pagar%TYPE;
        wid_banco       tab_enc_archivo_plano.id_banco%TYPE;
        wind_generado   tab_enc_archivo_plano.ind_generado%TYPE;
        wfec_generacion tab_enc_archivo_plano.fec_generacion%TYPE;
BEGIN

    IF wid_archivo_plano IS NULL OR wid_proyecto IS NULL OR wid_inversor IS NULL OR wid_cuota IS NULL THEN
        RAISE EXCEPTION 'Archivo plano, proyecto, inversor y cuota son obligatorios.';
    END IF;

    IF wfec_pago IS NULL THEN
        RAISE EXCEPTION 'La fecha de pago no puede ser nula.';
    END IF;

    IF westado_pago IS NULL OR westado_pago NOT IN (1, 2, 3) THEN
        RAISE EXCEPTION 'El estado % no es válido: debe ser 1 (Pendiente), 2 (Aprobado) o 3 (Rechazado).', westado_pago;
    END IF;

    IF wid_codigo IS NULL THEN
        RAISE EXCEPTION 'El código de respuesta del banco no puede ser nulo.';
    END IF;

-- EL ARCHIVO EXISTE, ES DE INVERSIONES Y YA SE GENERÓ
    SELECT id_banco, ind_generado, fec_generacion
      INTO wid_banco, wind_generado, wfec_generacion
      FROM tab_enc_archivo_plano
     WHERE id_archivo_plano = wid_archivo_plano;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'El archivo plano % no existe.', wid_archivo_plano;
    END IF;

    IF fun_tipo_archivo_plano(wid_archivo_plano) <> 'INVERSION' THEN
        RAISE EXCEPTION 'El archivo plano % no es de inversiones.', wid_archivo_plano;
    END IF;

    IF NOT wind_generado THEN
        RAISE EXCEPTION 'El archivo plano % todavía no ha sido generado; no puede tener respuesta del banco.', wid_archivo_plano;
    END IF;

-- LA CUOTA ESTÁ EN ESE ARCHIVO
    SELECT val_a_pagar INTO wval_pago
      FROM tab_det_archivo_inversion
     WHERE id_archivo_plano = wid_archivo_plano
       AND id_proyecto      = wid_proyecto
       AND id_inversor      = wid_inversor
       AND id_cuota         = wid_cuota;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'La cuota % del inversor % (proyecto %) no está en el archivo plano %.', wid_cuota, wid_inversor, wid_proyecto, wid_archivo_plano;
    END IF;

-- ESA LÍNEA NO TIENE YA UNA RESPUESTA
    IF EXISTS (SELECT 1 FROM tab_pagos_inversion
                WHERE id_archivo_plano = wid_archivo_plano
                  AND id_proyecto      = wid_proyecto
                  AND id_inversor      = wid_inversor
                  AND id_cuota         = wid_cuota) THEN
        RAISE EXCEPTION 'La cuota % del inversor % ya tiene una respuesta registrada en el archivo plano %. Si está pendiente, actualícela.', wid_cuota, wid_inversor, wid_archivo_plano;
    END IF;

-- NO ESTÁ YA PAGADA
    IF westado_pago = 2 AND EXISTS (SELECT 1 FROM tab_pagos_inversion
                                     WHERE id_proyecto = wid_proyecto
                                       AND id_inversor = wid_inversor
                                       AND id_cuota    = wid_cuota
                                       AND estado_pago = 2) THEN
        RAISE EXCEPTION 'La cuota % del inversor % (proyecto %) ya fue pagada.', wid_cuota, wid_inversor, wid_proyecto;
    END IF;

-- CÓDIGO ACTIVO PARA EL BANCO DEL ARCHIVO
    IF NOT EXISTS (SELECT 1 FROM tab_codigos_respuesta_banco
                    WHERE id_codigo   = wid_codigo
                      AND id_banco    = wid_banco
                      AND ind_borrado = FALSE) THEN
        RAISE EXCEPTION 'El código % no existe o está inactivo para el banco % del archivo plano.', wid_codigo, wid_banco;
    END IF;

-- FECHA: NO FUTURA NI ANTERIOR A LA GENERACIÓN
    IF wfec_pago > CURRENT_DATE THEN
        RAISE EXCEPTION 'La fecha de pago no puede ser futura.';
    END IF;

    IF wfec_generacion IS NOT NULL AND wfec_pago < wfec_generacion THEN
        RAISE EXCEPTION 'La fecha de pago no puede ser anterior a la generación del archivo plano (%).', TO_CHAR(wfec_generacion, 'DD/MM/YYYY');
    END IF;

    SELECT COALESCE(MAX(id_pago_inversion), 0) + 1 INTO wid_pago FROM tab_pagos_inversion;

    INSERT INTO tab_pagos_inversion (id_pago_inversion, id_archivo_plano, id_proyecto, id_inversor, id_cuota,
                                     fec_pago, val_pago, estado_pago, id_codigo, id_banco)
    VALUES                          (wid_pago, wid_archivo_plano, wid_proyecto, wid_inversor, wid_cuota,
                                     wfec_pago, wval_pago, westado_pago, wid_codigo, wid_banco);

    PERFORM fun_aplicar_respuesta_inversion(wid_proyecto, wid_inversor, wid_cuota, westado_pago, wfec_pago);

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;


--------------------------------------------------------------------------------------------------------------------------------------
-- SEGURIDAD DE PAGOS
--------------------------------------------------------------------------------------------------------------------------------------
-- Usuario del ERP que hace la operación: el mismo que usa fun_audit_trail
-- (src/config.php lo pone en myapp.user_id con $_SESSION['id_usuario']).
-- NULL si la conexión no trae usuario (por ejemplo, un script ejecutado a mano).
CREATE OR REPLACE FUNCTION fun_usuario_erp() RETURNS VARCHAR AS
$BODY$
DECLARE wid_usuario VARCHAR;
BEGIN
    wid_usuario := NULLIF(TRIM(COALESCE(current_setting('myapp.user_id', TRUE), '')), '');
    IF wid_usuario = '0' THEN
        RETURN NULL;
    END IF;
    RETURN wid_usuario;
END;
$BODY$
LANGUAGE PLPGSQL STABLE;


-- Módulo de Tesorería en tab_menus (menú de primer nivel "Tesorería y Cuentas por Pagar")
CREATE OR REPLACE FUNCTION fun_id_modulo_tesoreria() RETURNS VARCHAR AS
$BODY$
BEGIN
    RETURN CAST('4' AS VARCHAR);
END;
$BODY$
LANGUAGE PLPGSQL IMMUTABLE;


-- ¿El usuario es el líder del área de Tesorería (o administrador)?
-- Igual que Gestión Humana: responsable (tab_areas.id_responsable) del área
-- que dirige el módulo (tab_area_modulo). Usa fun_es_jefe_modulo de
-- fun_generales.sql. Solo el líder entra a Archivo plano, Historial de pagos
-- y Bancos por proveedor (acceso_tesoreria.php).
CREATE OR REPLACE FUNCTION fun_es_lider_tesoreria(wid_usuario VARCHAR) RETURNS BOOLEAN AS
$BODY$
BEGIN
    RETURN COALESCE(fun_es_jefe_modulo(CAST(wid_usuario AS VARCHAR), fun_id_modulo_tesoreria()), FALSE);
END;
$BODY$
LANGUAGE PLPGSQL STABLE;


-- Registra una descarga del archivo plano en tab_descargas_archivo_plano.
-- La PRIMERA guarda la "foto" en el encabezado (cant_lineas_gen, val_total_gen):
-- es lo que se compara con el resumen del lote del portal del banco. Las
-- siguientes se comparan contra esa foto. Devuelve el número de descarga, si
-- coincide con la foto y la foto guardada.
CREATE OR REPLACE FUNCTION fun_registrar_descarga_archivo (wid_archivo_plano  tab_enc_archivo_plano.id_archivo_plano%TYPE,
                                                           wcant_lineas       DECIMAL,
                                                           wval_total         DECIMAL,
                                                           wip_conexion       VARCHAR)
RETURNS TABLE (num_descarga DECIMAL, ind_coincide BOOLEAN, cant_lineas_gen DECIMAL, val_total_gen DECIMAL) AS
$BODY$
DECLARE wenc        RECORD;
        wnum        DECIMAL;
        wcoincide   BOOLEAN;
BEGIN
    IF wid_archivo_plano IS NULL OR wcant_lineas IS NULL OR wval_total IS NULL THEN
        RAISE EXCEPTION 'Faltan datos para registrar la descarga del archivo plano.';
    END IF;

    -- FOR UPDATE: dos descargas al mismo tiempo no pueden quedar con el mismo número
    SELECT e.cant_lineas_gen, e.val_total_gen
      INTO wenc
      FROM tab_enc_archivo_plano e
     WHERE e.id_archivo_plano = wid_archivo_plano
       FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'El archivo plano % no existe.', wid_archivo_plano;
    END IF;

    IF wenc.cant_lineas_gen IS NULL THEN
        -- Primera descarga: se toma la foto
        UPDATE tab_enc_archivo_plano e
           SET cant_lineas_gen = wcant_lineas,
               val_total_gen   = wval_total
         WHERE e.id_archivo_plano = wid_archivo_plano;
        wcoincide := TRUE;
        wenc.cant_lineas_gen := wcant_lineas;
        wenc.val_total_gen   := wval_total;
    ELSE
        wcoincide := (wenc.cant_lineas_gen = wcant_lineas
                      AND wenc.val_total_gen = wval_total);
    END IF;

    SELECT COALESCE(MAX(d.num_descarga), 0) + 1
      INTO wnum
      FROM tab_descargas_archivo_plano d
     WHERE d.id_archivo_plano = wid_archivo_plano;

    INSERT INTO tab_descargas_archivo_plano (id_archivo_plano, num_descarga, id_usuario, ip_conexion,
                                             cant_lineas, val_total, ind_coincide)
    VALUES (wid_archivo_plano, wnum, fun_usuario_erp(), LEFT(wip_conexion, 45),
            wcant_lineas, wval_total, wcoincide);

    RETURN QUERY SELECT wnum, wcoincide, wenc.cant_lineas_gen, wenc.val_total_gen;
END;
$BODY$
LANGUAGE PLPGSQL;


-- Registra una INCONSISTENCIA de la respuesta del banco ("alerta roja"):
-- una línea cuya cuenta, valor o documento no coincide con lo que tenía el
-- ERP. Esa línea NO se da por pagada. El usuario y la fecha los pone
-- trg_usuario_inconsistencia (triggers_tescxp.sql).
CREATE OR REPLACE FUNCTION fun_insert_inconsistencia_respuesta (wid_archivo_plano   tab_inconsistencias_respuesta.id_archivo_plano%TYPE,
                                                                wnum_linea          tab_inconsistencias_respuesta.num_linea%TYPE,
                                                                wnom_beneficiario   VARCHAR,
                                                                wnom_campo          tab_inconsistencias_respuesta.nom_campo%TYPE,
                                                                wval_banco          VARCHAR,
                                                                wval_erp            VARCHAR,
                                                                westado_respuesta   VARCHAR) RETURNS BOOLEAN AS
$BODY$
BEGIN

-- FORMATO: lista blanca de caracteres (mismo patrón que erp_lib en PHP y JS).
-- PHP manda 'FORMATO NO VÁLIDO' cuando la celda del banco trae caracteres no permitidos.
    IF wval_banco IS NOT NULL AND wval_banco <> '' AND wval_banco !~ '^[A-Za-zÁÉÍÓÚáéíóúÑñÜü0-9 .,&()/''-]+$' THEN
        RAISE EXCEPTION 'El dato del banco solo admite letras, números, espacios y los signos . , - & ( ) / ''';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM tab_enc_archivo_plano WHERE id_archivo_plano = wid_archivo_plano) THEN
        RAISE EXCEPTION 'El archivo plano % no existe.', wid_archivo_plano;
    END IF;

    IF wnom_campo NOT IN ('CUENTA', 'VALOR', 'DOCUMENTO', 'TOTAL') THEN
        RAISE EXCEPTION 'Dato de inconsistencia no válido: %.', wnom_campo;
    END IF;

    INSERT INTO tab_inconsistencias_respuesta (id_archivo_plano, num_linea, nom_beneficiario, nom_campo,
                                               val_banco, val_erp, estado_respuesta)
    VALUES (wid_archivo_plano, COALESCE(wnum_linea, 0), LEFT(wnom_beneficiario, 80), wnom_campo,
            LEFT(wval_banco, 40), LEFT(wval_erp, 40), LEFT(westado_respuesta, 10));

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;


-- Compara la suma que respondió el banco para un archivo con la "foto" de la
-- primera descarga. Si el banco respondió por MÁS dinero (alguien agregó
-- pagos o subió valores), registra una inconsistencia TOTAL y devuelve TRUE.
-- Si no hay foto (el archivo se descargó antes de existir este control) no
-- compara y devuelve FALSE.
CREATE OR REPLACE FUNCTION fun_validar_total_respuesta (wid_archivo_plano  tab_enc_archivo_plano.id_archivo_plano%TYPE,
                                                        wsuma_banco        DECIMAL) RETURNS BOOLEAN AS
$BODY$
DECLARE wtotal_foto tab_enc_archivo_plano.val_total_gen%TYPE;
BEGIN
    SELECT val_total_gen INTO wtotal_foto
      FROM tab_enc_archivo_plano
     WHERE id_archivo_plano = wid_archivo_plano;

    IF wtotal_foto IS NULL OR wsuma_banco IS NULL OR wsuma_banco <= wtotal_foto + 0.5 THEN
        RETURN FALSE;
    END IF;

    PERFORM fun_insert_inconsistencia_respuesta(wid_archivo_plano, 0, '(todo el archivo)', 'TOTAL',
                                                TO_CHAR(wsuma_banco, 'FM99999999999999'),
                                                TO_CHAR(wtotal_foto, 'FM99999999999999'), '');
    RETURN TRUE;
END;
$BODY$
LANGUAGE PLPGSQL;


--------------------------------------------------------------------------------------------------------------------------------------
-- CREACIONES COMPLETAS (encabezado + detalle en UNA sola llamada)
--------------------------------------------------------------------------------------------------------------------------------------
-- Antes el PHP abría una transacción, insertaba el encabezado, buscaba su id
-- e insertaba cada línea. Ahora todo lo hace la base de datos en una sola
-- función: si cualquier línea falla, PostgreSQL deshace TODO (no queda un
-- encabezado sin detalle). El detalle llega como un arreglo JSON.

-- Crea un archivo plano de proveedores con sus líneas. Devuelve su id.
-- wdetalle: [{"id_cronograma":..,"id_factura":..,"id_cuota":..,"id_tipo":"..",
--             "id_proveedor":"..","nom_tercero":"..","id_banco":"..",
--             "ind_tipocuenta":true|false,"cta_proveedor":"..","concepto":".."}, ...]
CREATE OR REPLACE FUNCTION fun_crear_archivo_plano (wnom_archivo        tab_enc_archivo_plano.nom_archivo%TYPE,
                                                    wid_empresa         tab_enc_archivo_plano.id_empresa%TYPE,
                                                    wnom_empresa        tab_enc_archivo_plano.nom_empresa%TYPE,
                                                    wid_banco           tab_enc_archivo_plano.id_banco%TYPE,
                                                    wind_tipocuenta     tab_enc_archivo_plano.ind_tipocuenta%TYPE,
                                                    wcta_empresa        tab_enc_archivo_plano.cta_empresa%TYPE,
                                                    wfecha_aplicacion   tab_enc_archivo_plano.fecha_aplicacion%TYPE,
                                                    wdetalle            JSONB) RETURNS DECIMAL AS
$BODY$
DECLARE wid_archivo_plano   tab_enc_archivo_plano.id_archivo_plano%TYPE;
        wlinea              JSONB;
BEGIN
    IF wdetalle IS NULL OR jsonb_typeof(wdetalle) <> 'array' OR jsonb_array_length(wdetalle) = 0 THEN
        RAISE EXCEPTION 'El archivo plano debe tener al menos un pago.';
    END IF;

    PERFORM fun_insert_enc_archivo_plano(wnom_archivo, wid_empresa, wnom_empresa, wid_banco,
                                         wind_tipocuenta, wcta_empresa, wfecha_aplicacion);

    -- El encabezado recién creado (mismo criterio que usaba el PHP)
    SELECT MAX(id_archivo_plano)
      INTO wid_archivo_plano
      FROM tab_enc_archivo_plano
     WHERE nom_archivo  = wnom_archivo
       AND id_empresa   = wid_empresa
       AND cta_empresa  = wcta_empresa
       AND ind_generado = FALSE;

    IF wid_archivo_plano IS NULL THEN
        RAISE EXCEPTION 'No se pudo recuperar el encabezado del archivo plano recién creado.';
    END IF;

    FOR wlinea IN SELECT e.value FROM jsonb_array_elements(wdetalle) AS e LOOP
        PERFORM fun_insert_det_archivo_plano(wid_archivo_plano,
                                             (wlinea->>'id_cronograma')::DECIMAL,
                                             (wlinea->>'id_factura')::DECIMAL,
                                             (wlinea->>'id_cuota')::DECIMAL,
                                             wlinea->>'id_tipo',
                                             wlinea->>'id_proveedor',
                                             wlinea->>'nom_tercero',
                                             wlinea->>'id_banco',
                                             (wlinea->>'ind_tipocuenta')::BOOLEAN,
                                             wlinea->>'cta_proveedor',
                                             LEFT(wlinea->>'concepto', 80));
    END LOOP;

    RETURN wid_archivo_plano;
END;
$BODY$
LANGUAGE PLPGSQL;


-- Crea un cronograma de pagos con sus cuotas y sus nóminas. Devuelve su id.
-- wcuotas:  [{"id_factura":..,"id_cuota":..}, ...]
-- wnominas: [{"id_cxp_nomina":..}, ...]   (cxp-nomina 30-nov)
-- Debe llevar al menos una cuota o una nómina.
CREATE OR REPLACE FUNCTION fun_crear_cronograma (wnom_cronograma     tab_enc_cronopagos.nom_cronograma%TYPE,
                                                 wfec_programacion   tab_enc_cronopagos.fec_programacion%TYPE,
                                                 wcuotas             JSONB,
                                                 wnominas            JSONB DEFAULT '[]'::JSONB) RETURNS DECIMAL AS
$BODY$
DECLARE wid_cronograma  tab_enc_cronopagos.id_cronograma%TYPE;
        wcuota          JSONB;
        wnomina         JSONB;
        wcant_cuotas    INTEGER := 0;
        wcant_nominas   INTEGER := 0;
BEGIN
    IF wcuotas IS NOT NULL AND jsonb_typeof(wcuotas) = 'array' THEN
        wcant_cuotas := jsonb_array_length(wcuotas);
    END IF;
    IF wnominas IS NOT NULL AND jsonb_typeof(wnominas) = 'array' THEN
        wcant_nominas := jsonb_array_length(wnominas);
    END IF;

    IF wcant_cuotas + wcant_nominas = 0 THEN
        RAISE EXCEPTION 'Seleccione al menos una cuota o una nómina para el cronograma.';
    END IF;

    LOCK TABLE tab_enc_cronopagos IN SHARE ROW EXCLUSIVE MODE;   -- el MAX de abajo es el cronograma de esta llamada

    PERFORM fun_insert_enc_cronopagos(wnom_cronograma, wfec_programacion);

    -- El cronograma recién creado (mismo criterio que usaba el PHP)
    SELECT MAX(id_cronograma) INTO wid_cronograma FROM tab_enc_cronopagos;

    IF wcant_cuotas > 0 THEN
        FOR wcuota IN SELECT e.value FROM jsonb_array_elements(wcuotas) AS e LOOP
            PERFORM fun_insert_det_cronopagos(wid_cronograma,
                                              (wcuota->>'id_factura')::DECIMAL,
                                              (wcuota->>'id_cuota')::DECIMAL,
                                              COALESCE(NULLIF(wcuota->>'modo', ''), 'A')::CHAR(1),   -- (09-dic) notas crédito
                                              wcuota->'notas');
        END LOOP;
    END IF;

    IF wcant_nominas > 0 THEN
        FOR wnomina IN SELECT e.value FROM jsonb_array_elements(wnominas) AS e LOOP
            PERFORM fun_insert_det_cronopagos_nomina(wid_cronograma,
                                                     (wnomina->>'id_cxp_nomina')::DECIMAL);
        END LOOP;
    END IF;

    -- (09-dic) Si todas sus cuotas quedaron pagadas con notas crédito, el cronograma se cierra
    PERFORM fun_cerrar_cronograma_procesado(wid_cronograma);
    RETURN wid_cronograma;
END;
$BODY$
LANGUAGE PLPGSQL;


--------------------------------------------------------------------------------------------------------------------------------------
-- (04-dic) COMPROBANTES CONTABLES DE TESORERÍA
-- Guía «Comprobantes contables de cada módulo». Tablas en tescxp_db.sql, triggers
-- en triggers_tescxp.sql (sección 12) y cambios de estado en fun_updates_tescxp.sql.
--   Apoyo:      fun_doc_pago_tescxp, fun_usuario_contab_tescxp, fun_area_gasto_tescxp,
--               fun_tercero_activo_tescxp
--   Cuentas:    fun_validar_cuenta_contab_tescxp, fun_cuenta_contab_tescxp,
--               fun_list_cuentas_contab_tescxp, fun_cuenta_banco_tescxp
--   Generar:    fun_insert_comprobante_tescxp      guarda un comprobante PENDIENTE
--               fun_generar_comprobante_pagos_tescxp  arma el asiento de un lote
--               fun_procesar_cola_contab_tescxp    lotes nuevos de un archivo → comprobantes
--               fun_encolar_pagos_aprobados_tescxp uso manual: pagos aprobados antes de instalar
--               fun_regenerar_comprobante_tescxp   genera de nuevo uno revertido
-- Asientos: proveedores (tipo 3) D 220505 / C banco · nómina (tipo 26) D 250505 / C banco ·
--           inversores (tipo 3) D capital + interés / C retención + banco.
-- Claves de advisory lock: 930026 numeración, 930028 lotes.
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_doc_pago_tescxp(
    wid_archivo_plano   tab_enc_comprobantes_tescxp.id_archivo_plano%TYPE,
    wnum_lote           tab_enc_comprobantes_tescxp.num_lote%TYPE
) RETURNS VARCHAR AS
$$
    SELECT 'PAG-' || LPAD(wid_archivo_plano::BIGINT::TEXT, GREATEST(6, LENGTH(wid_archivo_plano::BIGINT::TEXT)), '0')
        || '-'    || LPAD(wnum_lote::INTEGER::TEXT,       GREATEST(2, LENGTH(wnum_lote::INTEGER::TEXT)), '0');
$$
LANGUAGE SQL IMMUTABLE;

CREATE OR REPLACE FUNCTION fun_usuario_contab_tescxp() RETURNS VARCHAR AS
$$
DECLARE
    wwusuario   tab_usuarios.id_usuario%TYPE;
BEGIN
    wwusuario := fun_usuario_erp();
    IF wwusuario IS NULL OR NOT EXISTS (SELECT 1 FROM tab_usuarios AS a WHERE a.id_usuario = wwusuario) THEN
        wwusuario := 'admin';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM tab_usuarios AS b WHERE b.id_usuario = wwusuario) THEN
        RAISE EXCEPTION 'No se identificó el usuario que genera el comprobante';
    END IF;
    RETURN wwusuario;
END;
$$
LANGUAGE PLPGSQL STABLE;

CREATE OR REPLACE FUNCTION fun_area_gasto_tescxp(
    wid_usuario     tab_usuarios.id_usuario%TYPE
) RETURNS tab_areas.id_area%TYPE AS
$$
DECLARE
    wwid_area   tab_areas.id_area%TYPE;
BEGIN
    SELECT CASE WHEN COUNT(a.id_area) = 1 THEN MIN(a.id_area) END INTO wwid_area
    FROM tab_areas AS a
    WHERE a.id_responsable = wid_usuario AND a.ind_borrado = FALSE AND a.ind_estado = TRUE;

    IF wwid_area IS NULL AND to_regclass('tab_area_modulo') IS NOT NULL THEN
        SELECT MIN(b.id_area) INTO wwid_area
        FROM tab_area_modulo AS b
        JOIN tab_areas AS c ON c.id_area = b.id_area AND c.ind_borrado = FALSE AND c.ind_estado = TRUE
        WHERE b.id_menu = fun_id_modulo_tesoreria();
    END IF;
    RETURN wwid_area;
END;
$$
LANGUAGE PLPGSQL STABLE;

CREATE OR REPLACE FUNCTION fun_tercero_activo_tescxp(
    wid_tercero     tab_terceros.id_tercero%TYPE
) RETURNS BOOLEAN AS
$$
    SELECT EXISTS (SELECT 1 FROM tab_terceros AS a
                   WHERE a.id_tercero = wid_tercero AND a.ind_estado = TRUE AND a.ind_borrado = FALSE);
$$
LANGUAGE SQL STABLE;

CREATE OR REPLACE FUNCTION fun_validar_cuenta_contab_tescxp(
    wid_concepto    tab_cuentas_contab_tescxp.id_concepto%TYPE,
    wid_cod_puc     tab_cuentas_contab_tescxp.id_cod_puc%TYPE
) RETURNS tab_puc.nom_cuenta%TYPE AS
$$
DECLARE
    wwnom_concepto  tab_cuentas_contab_tescxp.nom_concepto%TYPE;
    wwind_natura    tab_cuentas_contab_tescxp.ind_natura%TYPE;
    wwnom_cuenta    tab_puc.nom_cuenta%TYPE;
    wwnatura_puc    tab_puc.ind_natura%TYPE;
    wwind_estado    tab_puc.ind_estado%TYPE;
    wwreq_tercero   tab_puc.ind_req_tercero%TYPE;
    wwhijas         INTEGER;
BEGIN
    -- CONCEPTO
    SELECT a.nom_concepto, a.ind_natura INTO wwnom_concepto, wwind_natura
    FROM tab_cuentas_contab_tescxp AS a
    WHERE a.id_concepto = wid_concepto;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'El concepto contable % no existe', COALESCE(wid_concepto, '(vacío)');
    END IF;

    -- CUENTA: NULO Y FORMATO
    wid_cod_puc := NULLIF(TRIM(wid_cod_puc), '');
    IF wid_cod_puc IS NULL THEN
        RAISE EXCEPTION '«%»: seleccione una cuenta del PUC', wwnom_concepto;
    END IF;
    IF wid_cod_puc !~ '^[0-9]{4,20}$' THEN
        RAISE EXCEPTION '«%»: el código de la cuenta solo lleva números', wwnom_concepto;
    END IF;

    -- CUENTA: EXISTENCIA Y ESTADO
    SELECT a.nom_cuenta, a.ind_natura, a.ind_estado, a.ind_req_tercero
      INTO wwnom_cuenta, wwnatura_puc, wwind_estado, wwreq_tercero
    FROM tab_puc AS a
    WHERE a.id_cod_puc = wid_cod_puc AND a.ind_borrado = FALSE;
    IF NOT FOUND THEN
        RAISE EXCEPTION '«%»: la cuenta % no existe en el PUC', wwnom_concepto, wid_cod_puc;
    END IF;
    IF NOT wwind_estado THEN
        RAISE EXCEPTION '«%»: la cuenta % está inactiva en Contabilidad', wwnom_concepto, wid_cod_puc;
    END IF;

    -- CUENTA AUXILIAR (sin subcuentas) Y NO MARCADOR DE RANGO
    SELECT COUNT(a.id_cod_puc) INTO wwhijas
    FROM tab_puc AS a
    WHERE a.cod_superior = wid_cod_puc AND a.ind_borrado = FALSE;
    IF wwhijas > 0 THEN
        RAISE EXCEPTION '«%»: la cuenta % tiene subcuentas; elija una cuenta auxiliar', wwnom_concepto, wid_cod_puc;
    END IF;
    IF UPPER(wwnom_cuenta) ~ '[0-9]{4,} A [0-9]{4,}$' OR UPPER(wwnom_cuenta) ~ 'FIN RANGO$' THEN
        RAISE EXCEPTION '«%»: la cuenta % es un marcador de rango del PUC; pida a Contabilidad la cuenta auxiliar',
                        wwnom_concepto, wid_cod_puc;
    END IF;

    -- INTERESES: gasto financiero (débito, 5305) o intereses ya causados por pagar (crédito, 2335)
    IF wid_concepto = 'INV_INTERES' THEN
        IF NOT ((LEFT(wid_cod_puc, 4) = '5305' AND wwnatura_puc) OR (LEFT(wid_cod_puc, 4) = '2335' AND NOT wwnatura_puc)) THEN
            RAISE EXCEPTION '«%»: use una cuenta de 5305 gastos financieros (débito) o, si Financiación ya causó los intereses, de 2335 costos y gastos por pagar',
                            wwnom_concepto;
        END IF;
        RETURN wwnom_cuenta;
    END IF;

    -- NATURALEZA
    IF wwnatura_puc <> wwind_natura THEN
        RAISE EXCEPTION '«%»: la cuenta % es de naturaleza %; este concepto necesita una cuenta %', wwnom_concepto, wid_cod_puc,
                        CASE WHEN wwnatura_puc THEN 'débito' ELSE 'crédito' END,
                        CASE WHEN wwind_natura THEN 'débito' ELSE 'crédito' END;
    END IF;

    -- GRUPO DEL PUC SEGÚN EL CONCEPTO
    IF wid_concepto = 'BANCO' THEN
        IF LEFT(wid_cod_puc, 4) NOT IN ('1110', '1120') THEN
            RAISE EXCEPTION '«%»: use una cuenta de 1110 bancos o de 1120 cuentas de ahorro', wwnom_concepto;
        END IF;
        IF wwreq_tercero THEN
            RAISE EXCEPTION '«%»: la cuenta % pide tercero; la cuenta del banco no lleva tercero', wwnom_concepto, wid_cod_puc;
        END IF;
    END IF;
    IF wid_concepto = 'PROVEEDOR' THEN
        IF LEFT(wid_cod_puc, 1) <> '2' THEN
            RAISE EXCEPTION '«%»: use una cuenta de pasivo (clase 2), por ejemplo de 2205 proveedores', wwnom_concepto;
        END IF;
        IF NOT wwreq_tercero THEN
            RAISE EXCEPTION '«%»: la cuenta % no pide tercero; la cuenta del proveedor debe llevar su NIT', wwnom_concepto, wid_cod_puc;
        END IF;
    END IF;
    IF wid_concepto = 'NOMINA' AND LEFT(wid_cod_puc, 2) <> '25' THEN
        RAISE EXCEPTION '«%»: use una cuenta del grupo 25 (obligaciones laborales), por ejemplo 250505 salarios por pagar', wwnom_concepto;
    END IF;
    IF wid_concepto = 'INV_CAPITAL' AND NOT (LEFT(wid_cod_puc, 2) = '21' OR LEFT(wid_cod_puc, 4) IN ('2355', '2380')) THEN
        RAISE EXCEPTION '«%»: use una cuenta de 21 obligaciones financieras (por ejemplo 219505 particulares), 2355 deudas con socios o 2380 acreedores varios', wwnom_concepto;
    END IF;
    IF wid_concepto = 'INV_RETEFTE' AND LEFT(wid_cod_puc, 4) <> '2365' THEN
        RAISE EXCEPTION '«%»: use una cuenta del grupo 2365 (retención en la fuente), por ejemplo 236535 rendimientos financieros', wwnom_concepto;
    END IF;

    RETURN wwnom_cuenta;
    -- Sin bloque EXCEPTION a propósito: la llaman las otras, que ya limpian el
    -- mensaje (así no sale con «ERROR:» repetido).
END;
$$
LANGUAGE PLPGSQL STABLE;

CREATE OR REPLACE FUNCTION fun_cuenta_contab_tescxp(
    wid_concepto    tab_cuentas_contab_tescxp.id_concepto%TYPE
) RETURNS tab_cuentas_contab_tescxp.id_cod_puc%TYPE AS
$$
DECLARE
    wwid_cod_puc    tab_cuentas_contab_tescxp.id_cod_puc%TYPE;
    wwnom_concepto  tab_cuentas_contab_tescxp.nom_concepto%TYPE;
BEGIN
    SELECT a.id_cod_puc, a.nom_concepto INTO wwid_cod_puc, wwnom_concepto
    FROM tab_cuentas_contab_tescxp AS a
    WHERE a.id_concepto = wid_concepto;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'El concepto contable % no existe', COALESCE(wid_concepto, '(vacío)');
    END IF;
    IF wwid_cod_puc IS NULL THEN
        RAISE EXCEPTION 'Falta configurar la cuenta «%» en Parámetros de Tesorería › Cuentas PUC', wwnom_concepto;
    END IF;

    -- Se revisa otra vez: Contabilidad pudo inactivarla o crearle subcuentas
    PERFORM fun_validar_cuenta_contab_tescxp(wid_concepto, wwid_cod_puc);

    RETURN wwid_cod_puc;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, REGEXP_REPLACE(SQLERRM, '^(ERROR:\s*)+', ''));
END;
$$
LANGUAGE PLPGSQL STABLE;

CREATE OR REPLACE FUNCTION fun_list_cuentas_contab_tescxp()
RETURNS TABLE (
    id_concepto     tab_cuentas_contab_tescxp.id_concepto%TYPE,
    id_cod_puc      tab_puc.id_cod_puc%TYPE,
    nom_cuenta      tab_puc.nom_cuenta%TYPE
) AS
$$
BEGIN
    RETURN QUERY
    SELECT a.id_concepto, b.id_cod_puc, b.nom_cuenta
    FROM tab_cuentas_contab_tescxp AS a
    JOIN tab_puc AS b
      ON b.ind_estado = TRUE
     AND b.ind_borrado = FALSE
     AND UPPER(b.nom_cuenta) !~ '[0-9]{4,} A [0-9]{4,}$'
     AND UPPER(b.nom_cuenta) !~ 'FIN RANGO$'
     AND NOT EXISTS (SELECT 1 FROM tab_puc AS c WHERE c.cod_superior = b.id_cod_puc AND c.ind_borrado = FALSE)
     AND (   (a.id_concepto = 'INV_INTERES' AND ((LEFT(b.id_cod_puc, 4) = '5305' AND b.ind_natura)
                                               OR (LEFT(b.id_cod_puc, 4) = '2335' AND NOT b.ind_natura)))
          OR (a.id_concepto <> 'INV_INTERES' AND b.ind_natura = a.ind_natura
              AND (   (a.id_concepto = 'BANCO'       AND LEFT(b.id_cod_puc, 4) IN ('1110', '1120') AND NOT b.ind_req_tercero)
                   OR (a.id_concepto = 'PROVEEDOR'   AND LEFT(b.id_cod_puc, 1) = '2' AND b.ind_req_tercero)
                   OR (a.id_concepto = 'NOMINA'      AND LEFT(b.id_cod_puc, 2) = '25')
                   OR (a.id_concepto = 'INV_CAPITAL' AND (LEFT(b.id_cod_puc, 2) = '21' OR LEFT(b.id_cod_puc, 4) IN ('2355', '2380')))
                   OR (a.id_concepto = 'INV_RETEFTE' AND LEFT(b.id_cod_puc, 4) = '2365'))))
    ORDER BY a.val_orden, b.id_cod_puc;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, REGEXP_REPLACE(SQLERRM, '^(ERROR:\s*)+', ''));
END;
$$
LANGUAGE PLPGSQL STABLE;

CREATE OR REPLACE FUNCTION fun_cuenta_banco_tescxp(
    wid_empresa     tab_ctas_empresa_contab_tescxp.id_empresa%TYPE,
    wcta_empresa    tab_ctas_empresa_contab_tescxp.cta_empresa%TYPE
) RETURNS tab_ctas_empresa_contab_tescxp.id_cod_puc%TYPE AS
$$
DECLARE
    wwid_cod_puc    tab_ctas_empresa_contab_tescxp.id_cod_puc%TYPE;
BEGIN
    SELECT a.id_cod_puc INTO wwid_cod_puc
    FROM tab_ctas_empresa_contab_tescxp AS a
    WHERE a.id_empresa = wid_empresa AND a.cta_empresa = wcta_empresa;

    IF wwid_cod_puc IS NULL THEN
        RETURN fun_cuenta_contab_tescxp('BANCO');
    END IF;

    BEGIN
        PERFORM fun_validar_cuenta_contab_tescxp('BANCO', wwid_cod_puc);
    EXCEPTION
        WHEN OTHERS THEN
            RAISE EXCEPTION 'La cuenta % de la cuenta bancaria % ya no se puede usar (%). Cámbiela en Parámetros de Tesorería › Cuentas PUC',
                            wwid_cod_puc, wcta_empresa, REGEXP_REPLACE(SQLERRM, '^(ERROR:\s*)+', '');
    END;
    RETURN wwid_cod_puc;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, REGEXP_REPLACE(SQLERRM, '^(ERROR:\s*)+', ''));
END;
$$
LANGUAGE PLPGSQL STABLE;

CREATE OR REPLACE FUNCTION fun_insert_comprobante_tescxp(
    wtip_pago           tab_enc_comprobantes_tescxp.tip_pago%TYPE,
    wid_archivo_plano   tab_enc_comprobantes_tescxp.id_archivo_plano%TYPE,
    wnum_lote           tab_enc_comprobantes_tescxp.num_lote%TYPE,
    wfecha_comprobante  tab_enc_comprobantes_tescxp.fecha_comprobante%TYPE,
    wval_concepto       tab_enc_comprobantes_tescxp.val_concepto%TYPE,
    wval_beneficiario   tab_enc_comprobantes_tescxp.val_beneficiario%TYPE,
    wcant_pagos         tab_enc_comprobantes_tescxp.cant_pagos%TYPE,
    wdetalles           JSONB,
    wusuario_crea       tab_enc_comprobantes_tescxp.usuario_crea%TYPE
) RETURNS TABLE (
    num_comprobante     tab_enc_comprobantes_tescxp.num_comprobante%TYPE,
    val_doc_origen      tab_enc_comprobantes_tescxp.val_doc_origen%TYPE
) AS
$$
DECLARE
    wclave_lock         BIGINT := 930026;
    wwid_tip            tab_enc_comprobantes_tescxp.id_tipcomprobante%TYPE;
    wwid_empresa        tab_enc_archivo_plano.id_empresa%TYPE;
    wwcta_empresa       tab_enc_archivo_plano.cta_empresa%TYPE;
    wwdoc_origen        tab_enc_comprobantes_tescxp.val_doc_origen%TYPE;
    wwnum               tab_enc_comprobantes_tescxp.num_comprobante%TYPE;
    wwtotal_debe        tab_enc_comprobantes_tescxp.total_debe%TYPE := 0;
    wwtotal_haber       tab_enc_comprobantes_tescxp.total_haber%TYPE := 0;
    wwlinea             JSONB;
    wwnum_linea         INTEGER := 0;
    wwcod_puc           tab_det_comprobantes_tescxp.id_cod_puc%TYPE;
    wwdebito            NUMERIC;
    wwcredito           NUMERIC;
    wwid_tercero        tab_det_comprobantes_tescxp.id_tercero%TYPE;
    wwtxt_area          TEXT;
    wwid_area_elabora   tab_enc_comprobantes_tescxp.id_area%TYPE;
    wwind_estado_puc    tab_puc.ind_estado%TYPE;
    wwreq_tercero       tab_puc.ind_req_tercero%TYPE;
BEGIN
    -- NULIDAD
    IF wtip_pago IS NULL OR wid_archivo_plano IS NULL OR wnum_lote IS NULL OR wfecha_comprobante IS NULL THEN
        RAISE EXCEPTION 'Faltan datos del comprobante (tipo de pago, archivo plano, lote o fecha)';
    END IF;
    IF wval_concepto IS NULL OR LENGTH(TRIM(wval_concepto)) < 5 THEN
        RAISE EXCEPTION 'El concepto del comprobante debe tener al menos 5 caracteres';
    END IF;
    IF wval_beneficiario IS NULL OR LENGTH(TRIM(wval_beneficiario)) < 3 THEN
        RAISE EXCEPTION 'Falta el beneficiario del comprobante';
    END IF;
    IF wcant_pagos IS NULL OR wcant_pagos < 1 THEN
        RAISE EXCEPTION 'El comprobante debe tener al menos un pago';
    END IF;
    IF wusuario_crea IS NULL OR TRIM(wusuario_crea) = '' THEN
        RAISE EXCEPTION 'Falta el usuario que genera el comprobante';
    END IF;
    IF wdetalles IS NULL OR jsonb_typeof(wdetalles) <> 'array' OR jsonb_array_length(wdetalles) < 2 THEN
        RAISE EXCEPTION 'El comprobante necesita al menos 2 líneas (débito y crédito)';
    END IF;
    IF jsonb_array_length(wdetalles) > 200 THEN
        RAISE EXCEPTION 'El comprobante tiene % líneas y Contabilidad recibe máximo 200', jsonb_array_length(wdetalles);
    END IF;

    -- RANGO
    IF wtip_pago NOT IN ('CXP', 'NOM', 'INV') THEN
        RAISE EXCEPTION 'Tipo de pago % no válido (CXP, NOM o INV)', wtip_pago;
    END IF;
    IF wfecha_comprobante > CURRENT_DATE THEN
        RAISE EXCEPTION 'La fecha del comprobante no puede ser futura';
    END IF;
    wwid_tip := CASE WHEN wtip_pago = 'NOM' THEN 26 ELSE 3 END;

    -- EXISTENCIA
    SELECT a.id_empresa, a.cta_empresa INTO wwid_empresa, wwcta_empresa
    FROM tab_enc_archivo_plano AS a
    WHERE a.id_archivo_plano = wid_archivo_plano;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'El archivo plano % no existe', wid_archivo_plano;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM tab_usuarios AS c WHERE c.id_usuario = wusuario_crea) THEN
        RAISE EXCEPTION 'El usuario % no existe', wusuario_crea;
    END IF;

    -- DUPLICADO: un lote, un comprobante vigente (los revertidos no cuentan)
    wwdoc_origen := fun_doc_pago_tescxp(wid_archivo_plano, wnum_lote);
    IF EXISTS (SELECT 1 FROM tab_enc_comprobantes_tescxp AS d
               WHERE d.val_doc_origen = wwdoc_origen AND d.ind_estado <> 'REVERTIDO') THEN
        RAISE EXCEPTION 'El documento % ya tiene un comprobante vigente', wwdoc_origen;
    END IF;

    -- LÍNEAS: cuenta auxiliar activa, débito o crédito entero, tercero si la cuenta lo pide, área activa
    FOR wwlinea IN SELECT e.value FROM jsonb_array_elements(wdetalles) AS e LOOP
        wwnum_linea  := wwnum_linea + 1;
        wwcod_puc    := NULLIF(TRIM(COALESCE(wwlinea->>'id_cod_puc', '')), '');
        wwdebito     := COALESCE(NULLIF(wwlinea->>'valor_debito', '')::NUMERIC, 0);
        wwcredito    := COALESCE(NULLIF(wwlinea->>'valor_credito', '')::NUMERIC, 0);
        wwid_tercero := NULLIF(TRIM(COALESCE(wwlinea->>'id_tercero', '')), '');
        wwtxt_area   := NULLIF(TRIM(COALESCE(wwlinea->>'id_area', '')), '');

        IF wwcod_puc IS NULL THEN
            RAISE EXCEPTION 'La línea % no tiene cuenta', wwnum_linea;
        END IF;
        SELECT f.ind_estado, f.ind_req_tercero INTO wwind_estado_puc, wwreq_tercero
        FROM tab_puc AS f
        WHERE f.id_cod_puc = wwcod_puc AND f.ind_borrado = FALSE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Línea %: la cuenta % no existe en el PUC', wwnum_linea, wwcod_puc;
        END IF;
        IF NOT wwind_estado_puc THEN
            RAISE EXCEPTION 'Línea %: la cuenta % está inactiva en Contabilidad', wwnum_linea, wwcod_puc;
        END IF;
        IF EXISTS (SELECT 1 FROM tab_puc AS g WHERE g.cod_superior = wwcod_puc AND g.ind_borrado = FALSE) THEN
            RAISE EXCEPTION 'Línea %: la cuenta % tiene subcuentas; use una cuenta auxiliar', wwnum_linea, wwcod_puc;
        END IF;
        IF NOT ((wwdebito > 0 AND wwcredito = 0) OR (wwdebito = 0 AND wwcredito > 0)) THEN
            RAISE EXCEPTION 'Línea % (cuenta %): debe ser débito o crédito, mayor que cero', wwnum_linea, wwcod_puc;
        END IF;
        IF wwdebito <> TRUNC(wwdebito) OR wwcredito <> TRUNC(wwcredito) THEN
            RAISE EXCEPTION 'Línea % (cuenta %): los valores van en pesos enteros', wwnum_linea, wwcod_puc;
        END IF;
        IF wwreq_tercero AND wwid_tercero IS NULL THEN
            RAISE EXCEPTION 'Línea %: la cuenta % exige tercero', wwnum_linea, wwcod_puc;
        END IF;
        IF wwid_tercero IS NOT NULL AND NOT EXISTS (SELECT 1 FROM tab_terceros AS h
                                                    WHERE h.id_tercero = wwid_tercero AND h.ind_estado = TRUE AND h.ind_borrado = FALSE) THEN
            RAISE EXCEPTION 'Línea %: el tercero % no existe o está inactivo en Terceros', wwnum_linea, wwid_tercero;
        END IF;
        IF wwtxt_area IS NOT NULL THEN
            IF wwtxt_area !~ '^[0-9]+$' OR NOT EXISTS (SELECT 1 FROM tab_areas AS k
                                                       WHERE k.id_area = wwtxt_area::NUMERIC AND k.ind_estado = TRUE AND k.ind_borrado = FALSE) THEN
                RAISE EXCEPTION 'Línea %: el área % no existe o está inactiva', wwnum_linea, wwtxt_area;
            END IF;
        END IF;

        wwtotal_debe  := wwtotal_debe  + wwdebito;
        wwtotal_haber := wwtotal_haber + wwcredito;
    END LOOP;

    IF wwtotal_debe <> wwtotal_haber THEN
        RAISE EXCEPTION 'El comprobante no cuadra: débitos % y créditos %', wwtotal_debe, wwtotal_haber;
    END IF;

    -- Área que elabora: la del usuario que genera el comprobante, si es responsable
    -- de exactamente un área activa (sin área o con varias, queda vacía)
    SELECT CASE WHEN COUNT(r.id_area) = 1 THEN MIN(r.id_area) END INTO wwid_area_elabora
    FROM tab_areas AS r
    WHERE r.id_responsable = wusuario_crea AND r.ind_borrado = FALSE AND r.ind_estado = TRUE;

    -- OPERACIÓN: número siguiente por tipo (un solo comprobante a la vez)
    PERFORM pg_advisory_xact_lock(wclave_lock);
    SELECT COALESCE(MAX(m.num_comprobante), 0) + 1 INTO wwnum
    FROM tab_enc_comprobantes_tescxp AS m
    WHERE m.id_tipcomprobante = wwid_tip;

    INSERT INTO tab_enc_comprobantes_tescxp (num_comprobante, id_tipcomprobante, val_doc_origen, tip_pago, id_archivo_plano,
                                             num_lote, id_empresa, cta_empresa, val_beneficiario, cant_pagos,
                                             fecha_comprobante, val_concepto, total_debe, total_haber, usuario_crea, id_area)
    VALUES (wwnum, wwid_tip, wwdoc_origen, wtip_pago, wid_archivo_plano,
            wnum_lote, wwid_empresa, wwcta_empresa, LEFT(TRIM(wval_beneficiario), 120), wcant_pagos,
            wfecha_comprobante, LEFT(TRIM(wval_concepto), 200), wwtotal_debe, wwtotal_haber, wusuario_crea, wwid_area_elabora);

    INSERT INTO tab_det_comprobantes_tescxp (num_comprobante, id_tipcomprobante, num_linea, id_nivel, id_cod_puc,
                                             descrip_det_comp, valor_debito, valor_credito, id_tercero, id_area)
    SELECT wwnum, wwid_tip, n.ord::SMALLINT, p.id_nivel, p.id_cod_puc,
           LEFT(TRIM(COALESCE(n.value->>'descrip_det_comp', '')), 200),
           COALESCE(NULLIF(n.value->>'valor_debito', '')::NUMERIC, 0),
           COALESCE(NULLIF(n.value->>'valor_credito', '')::NUMERIC, 0),
           NULLIF(TRIM(COALESCE(n.value->>'id_tercero', '')), ''),
           NULLIF(TRIM(COALESCE(n.value->>'id_area', '')), '')::NUMERIC
    FROM jsonb_array_elements(wdetalles) WITH ORDINALITY AS n(value, ord)
    JOIN tab_puc AS p ON p.id_cod_puc = TRIM(n.value->>'id_cod_puc') AND p.ind_borrado = FALSE
    ORDER BY n.ord;

    num_comprobante := wwnum;
    val_doc_origen  := wwdoc_origen;
    RETURN NEXT;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, REGEXP_REPLACE(SQLERRM, '^(ERROR:\s*)+', ''));
END;
$$
LANGUAGE PLPGSQL;

CREATE OR REPLACE FUNCTION fun_generar_comprobante_pagos_tescxp(
    wid_archivo_plano   tab_pagos_contab_tescxp.id_archivo_plano%TYPE,
    wnum_lote           tab_pagos_contab_tescxp.num_lote%TYPE,
    wfecha              DATE
) RETURNS TABLE (
    num_comprobante     tab_enc_comprobantes_tescxp.num_comprobante%TYPE,
    val_doc_origen      tab_enc_comprobantes_tescxp.val_doc_origen%TYPE
) AS
$$
DECLARE
    wwtip               tab_pagos_contab_tescxp.tip_pago%TYPE;
    wwtipos             INTEGER;
    wwcant              INTEGER;
    wwid_empresa        tab_enc_archivo_plano.id_empresa%TYPE;
    wwcta_empresa       tab_enc_archivo_plano.cta_empresa%TYPE;
    wwnom_archivo       tab_enc_archivo_plano.nom_archivo%TYPE;
    wwdoc               tab_enc_comprobantes_tescxp.val_doc_origen%TYPE;
    wwusuario           tab_usuarios.id_usuario%TYPE;
    wwcta_banco         tab_puc.id_cod_puc%TYPE;
    wwcta               tab_puc.id_cod_puc%TYPE;
    wwcta_cap           tab_puc.id_cod_puc%TYPE;
    wwcta_int           tab_puc.id_cod_puc%TYPE;
    wwcta_ret           tab_puc.id_cod_puc%TYPE;
    wwreq_tercero       tab_puc.ind_req_tercero%TYPE;
    wwarea_int          tab_areas.id_area%TYPE;
    wwr                 RECORD;
    wwdetalles          JSONB := '[]'::JSONB;
    wwtotal             NUMERIC := 0;      -- lo que sale del banco
    wwnetos             NUMERIC := 0;      -- suma de val_pago (control)
    wwbenef             INTEGER := 0;
    wwnom_benef         TEXT;
    wwfec_max           DATE;
    wwperiodo           TEXT;
    wwconcepto          TEXT;
    wwbeneficiario      TEXT;
BEGIN
    -- NULIDAD
    IF wid_archivo_plano IS NULL OR wnum_lote IS NULL THEN
        RAISE EXCEPTION 'Faltan el archivo plano o el lote';
    END IF;

    -- EL LOTE
    SELECT MIN(a.tip_pago), COUNT(DISTINCT a.tip_pago), COUNT(a.id_pago) INTO wwtip, wwtipos, wwcant
    FROM tab_pagos_contab_tescxp AS a
    WHERE a.id_archivo_plano = wid_archivo_plano AND a.num_lote = wnum_lote;
    IF wwcant = 0 THEN
        RAISE EXCEPTION 'El lote % del archivo plano % no tiene pagos', wnum_lote, wid_archivo_plano;
    END IF;
    IF wwtipos > 1 THEN
        RAISE EXCEPTION 'El lote % del archivo plano % mezcla tipos de pago', wnum_lote, wid_archivo_plano;
    END IF;

    -- EL ARCHIVO PLANO (de qué cuenta bancaria salió el dinero)
    SELECT b.id_empresa, b.cta_empresa, b.nom_archivo INTO wwid_empresa, wwcta_empresa, wwnom_archivo
    FROM tab_enc_archivo_plano AS b
    WHERE b.id_archivo_plano = wid_archivo_plano;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'El archivo plano % no existe', wid_archivo_plano;
    END IF;

    wwdoc       := fun_doc_pago_tescxp(wid_archivo_plano, wnum_lote);
    wwusuario   := fun_usuario_contab_tescxp();
    wwcta_banco := fun_cuenta_banco_tescxp(wwid_empresa, wwcta_empresa);

    -- -------------------------------------------------------------------------
    -- PAGO A PROVEEDORES: débito a proveedores por proveedor (con su NIT)
    -- -------------------------------------------------------------------------
    IF wwtip = 'CXP' THEN
        wwcta := fun_cuenta_contab_tescxp('PROVEEDOR');
        FOR wwr IN
            SELECT d.id_proveedor AS id_benef, MAX(d.nom_tercero) AS nom_benef,
                   SUM(p.val_pago) AS valor, MAX(p.fec_pago) AS fec_pago,
                   STRING_AGG(p.id_factura::BIGINT::TEXT || '-' || p.id_cuota::INTEGER::TEXT, ', ' ORDER BY p.id_factura, p.id_cuota) AS cuotas
            FROM tab_pagos_contab_tescxp AS q
            JOIN tab_pagos_cxp AS p ON p.id_pago = q.id_pago
            JOIN tab_det_archivo_plano AS d ON d.id_archivo_plano = p.id_archivo_plano AND d.id_cronograma = p.id_cronograma
                                           AND d.id_factura = p.id_factura AND d.id_cuota = p.id_cuota
            WHERE q.tip_pago = 'CXP' AND q.id_archivo_plano = wid_archivo_plano AND q.num_lote = wnum_lote
              AND p.estado_pago = 2
            GROUP BY d.id_proveedor
            ORDER BY MAX(d.nom_tercero), d.id_proveedor
        LOOP
            wwbenef     := wwbenef + 1;
            wwnom_benef := wwr.nom_benef;
            wwtotal     := wwtotal + wwr.valor;
            wwnetos     := wwnetos + wwr.valor;
            wwfec_max   := GREATEST(wwfec_max, wwr.fec_pago);
            wwdetalles  := wwdetalles || jsonb_build_array(jsonb_build_object(
                'id_cod_puc',       wwcta,
                'valor_debito',     wwr.valor,
                'valor_credito',    0,
                'descrip_det_comp', LEFT('Pago a ' || wwr.nom_benef || ' · fact.-cuota ' || wwr.cuotas || ' · ' || wwdoc, 200),
                'id_tercero',       CASE WHEN fun_tercero_activo_tescxp(wwr.id_benef) THEN wwr.id_benef END));
        END LOOP;
        wwconcepto     := 'Pago a proveedores · archivo plano #' || wid_archivo_plano::BIGINT || ' (' || wwnom_archivo || ')';
        wwbeneficiario := CASE WHEN wwbenef = 1 THEN wwnom_benef ELSE wwbenef || ' proveedores' END;

    -- -------------------------------------------------------------------------
    -- PAGO DE NÓMINA: débito a salarios por pagar por empleado (con su documento)
    -- -------------------------------------------------------------------------
    ELSIF wwtip = 'NOM' THEN
        wwcta := fun_cuenta_contab_tescxp('NOMINA');
        SELECT a.ind_req_tercero INTO wwreq_tercero FROM tab_puc AS a WHERE a.id_cod_puc = wwcta AND a.ind_borrado = FALSE;
        FOR wwr IN
            SELECT p.id_empleado AS id_benef, MAX(d.nom_empleado) AS nom_benef,
                   SUM(p.val_pago) AS valor, MAX(p.fec_pago) AS fec_pago,
                   MIN(p.ano_nomina::INTEGER::TEXT || '-' || LPAD(p.mes_nomina::INTEGER::TEXT, 2, '0') || ' Q' || p.val_periodo::INTEGER::TEXT) AS periodo
            FROM tab_pagos_contab_tescxp AS q
            JOIN tab_pagos_nomina AS p ON p.id_pago_nomina = q.id_pago
            JOIN tab_det_archivo_nomina AS d ON d.id_archivo_plano = p.id_archivo_plano AND d.ano_nomina = p.ano_nomina
                                            AND d.mes_nomina = p.mes_nomina AND d.val_periodo = p.val_periodo
                                            AND d.id_empleado = p.id_empleado
            WHERE q.tip_pago = 'NOM' AND q.id_archivo_plano = wid_archivo_plano AND q.num_lote = wnum_lote
              AND p.estado_pago = 2
            GROUP BY p.id_empleado
            ORDER BY MAX(d.nom_empleado), p.id_empleado
        LOOP
            wwbenef     := wwbenef + 1;
            wwnom_benef := wwr.nom_benef;
            wwtotal     := wwtotal + wwr.valor;
            wwnetos     := wwnetos + wwr.valor;
            wwfec_max   := GREATEST(wwfec_max, wwr.fec_pago);
            wwperiodo   := COALESCE(wwperiodo, wwr.periodo);
            IF wwreq_tercero THEN
                IF NOT fun_tercero_activo_tescxp(wwr.id_benef) THEN
                    RAISE EXCEPTION 'El empleado % (documento %) no está registrado o está inactivo en Terceros, y la cuenta % lo exige. Pida que lo registren en Terceros con el mismo documento',
                                    wwr.nom_benef, wwr.id_benef, wwcta;
                END IF;
                wwdetalles := wwdetalles || jsonb_build_array(jsonb_build_object(
                    'id_cod_puc',       wwcta,
                    'valor_debito',     wwr.valor,
                    'valor_credito',    0,
                    'descrip_det_comp', LEFT('Nómina ' || wwr.periodo || ' · ' || wwr.nom_benef || ' · ' || wwdoc, 200),
                    'id_tercero',       wwr.id_benef));
            END IF;
        END LOOP;
        -- La cuenta no pide tercero: una sola línea con el total
        IF NOT wwreq_tercero AND wwtotal > 0 THEN
            wwdetalles := wwdetalles || jsonb_build_array(jsonb_build_object(
                'id_cod_puc',       wwcta,
                'valor_debito',     wwtotal,
                'valor_credito',    0,
                'descrip_det_comp', LEFT('Nómina ' || COALESCE(wwperiodo, '') || ' · ' || wwbenef || ' empleado(s) · ' || wwdoc, 200)));
        END IF;
        wwconcepto     := 'Pago de nómina ' || COALESCE(wwperiodo, '') || ' · archivo plano #' || wid_archivo_plano::BIGINT || ' (' || wwnom_archivo || ')';
        wwbeneficiario := CASE WHEN wwbenef = 1 THEN wwnom_benef ELSE wwbenef || ' empleados' END;

    -- -------------------------------------------------------------------------
    -- PAGO A INVERSORES: capital e interés al débito, retención y banco al crédito
    -- -------------------------------------------------------------------------
    ELSE
        wwcta_cap  := fun_cuenta_contab_tescxp('INV_CAPITAL');
        wwcta_int  := fun_cuenta_contab_tescxp('INV_INTERES');
        wwcta_ret  := fun_cuenta_contab_tescxp('INV_RETEFTE');
        wwarea_int := CASE WHEN LEFT(wwcta_int, 1) IN ('5', '6', '7') THEN fun_area_gasto_tescxp(wwusuario) END;
        FOR wwr IN
            SELECT d.id_inversor AS id_benef, MAX(d.nom_inversor) AS nom_benef,
                   SUM(c.val_capital) AS capital, SUM(c.val_interes) AS interes, SUM(c.val_retencion) AS retencion,
                   SUM(p.val_pago) AS valor, MAX(p.fec_pago) AS fec_pago,
                   STRING_AGG(d.id_proyecto || '/' || d.id_cuota::INTEGER::TEXT, ', ' ORDER BY d.id_proyecto, d.id_cuota) AS cuotas,
                   BOOL_AND(c.val_capital + c.val_interes - c.val_retencion = p.val_pago) AS cuadra
            FROM tab_pagos_contab_tescxp AS q
            JOIN tab_pagos_inversion AS p ON p.id_pago_inversion = q.id_pago
            JOIN tab_det_archivo_inversion AS d ON d.id_archivo_plano = p.id_archivo_plano AND d.id_proyecto = p.id_proyecto
                                               AND d.id_inversor = p.id_inversor AND d.id_cuota = p.id_cuota
            JOIN tab_cuotas_inversion AS c ON c.id_proyecto = p.id_proyecto AND c.id_inversor = p.id_inversor AND c.id_cuota = p.id_cuota
            WHERE q.tip_pago = 'INV' AND q.id_archivo_plano = wid_archivo_plano AND q.num_lote = wnum_lote
              AND p.estado_pago = 2
            GROUP BY d.id_inversor
            ORDER BY MAX(d.nom_inversor), d.id_inversor
        LOOP
            IF NOT wwr.cuadra THEN
                RAISE EXCEPTION 'Las cuotas % del inversor % no cuadran: lo pagado no es capital + interés − retención. Revíselas con Financiación',
                                wwr.cuotas, wwr.nom_benef;
            END IF;
            wwbenef     := wwbenef + 1;
            wwnom_benef := wwr.nom_benef;
            wwtotal     := wwtotal + wwr.valor;
            wwnetos     := wwnetos + wwr.valor;
            wwfec_max   := GREATEST(wwfec_max, wwr.fec_pago);
            IF wwr.capital > 0 THEN
                wwdetalles := wwdetalles || jsonb_build_array(jsonb_build_object(
                    'id_cod_puc',       wwcta_cap,
                    'valor_debito',     wwr.capital,
                    'valor_credito',    0,
                    'descrip_det_comp', LEFT('Capital · ' || wwr.nom_benef || ' · cuota ' || wwr.cuotas || ' · ' || wwdoc, 200),
                    'id_tercero',       wwr.id_benef));
            END IF;
            IF wwr.interes > 0 THEN
                wwdetalles := wwdetalles || jsonb_build_array(jsonb_build_object(
                    'id_cod_puc',       wwcta_int,
                    'valor_debito',     wwr.interes,
                    'valor_credito',    0,
                    'descrip_det_comp', LEFT('Intereses · ' || wwr.nom_benef || ' · cuota ' || wwr.cuotas || ' · ' || wwdoc, 200),
                    'id_tercero',       wwr.id_benef,
                    'id_area',          wwarea_int));
            END IF;
            IF wwr.retencion > 0 THEN
                wwdetalles := wwdetalles || jsonb_build_array(jsonb_build_object(
                    'id_cod_puc',       wwcta_ret,
                    'valor_debito',     0,
                    'valor_credito',    wwr.retencion,
                    'descrip_det_comp', LEFT('Retención en la fuente · ' || wwr.nom_benef || ' · ' || wwdoc, 200),
                    'id_tercero',       wwr.id_benef));
            END IF;
        END LOOP;
        wwconcepto     := 'Pago a inversores · archivo plano #' || wid_archivo_plano::BIGINT || ' (' || wwnom_archivo || ')';
        wwbeneficiario := CASE WHEN wwbenef = 1 THEN wwnom_benef ELSE wwbenef || ' inversores' END;
    END IF;

    IF wwtotal <= 0 OR wwbenef = 0 THEN
        RAISE EXCEPTION 'El lote % del archivo plano % no tiene pagos aprobados por el banco', wnum_lote, wid_archivo_plano;
    END IF;
    IF wwtotal <> wwnetos THEN
        RAISE EXCEPTION 'El total del lote (%) no coincide con la suma de los pagos (%)', wwtotal, wwnetos;
    END IF;

    -- CRÉDITO AL BANCO: el total que salió de la cuenta bancaria del archivo
    wwdetalles := wwdetalles || jsonb_build_array(jsonb_build_object(
        'id_cod_puc',       wwcta_banco,
        'valor_debito',     0,
        'valor_credito',    wwtotal,
        'descrip_det_comp', LEFT('Salida de la cuenta bancaria ' || wwcta_empresa || ' · ' || wwdoc, 200)));

    -- OPERACIÓN: guarda el comprobante PENDIENTE (valida cuentas, terceros, áreas y cuadre)
    RETURN QUERY
    SELECT r.num_comprobante, r.val_doc_origen
    FROM fun_insert_comprobante_tescxp(wwtip, wid_archivo_plano, wnum_lote, COALESCE(wfecha, wwfec_max, CURRENT_DATE),
                                       LEFT(wwconcepto, 200), LEFT(wwbeneficiario, 120), wwcant,
                                       wwdetalles, wwusuario) AS r;

EXCEPTION
    -- Un solo mensaje, con el archivo en el texto
    WHEN OTHERS THEN
        RAISE EXCEPTION 'No se pudo generar el comprobante contable del archivo plano #% (lote %): %',
                        wid_archivo_plano, wnum_lote, REGEXP_REPLACE(SQLERRM, '^(ERROR:\s*)+', '');
END;
$$
LANGUAGE PLPGSQL;

CREATE OR REPLACE FUNCTION fun_procesar_cola_contab_tescxp(
    wid_archivo_plano   tab_pagos_contab_tescxp.id_archivo_plano%TYPE
) RETURNS INTEGER AS
$$
DECLARE
    wclave_lock     BIGINT := 930028;
    wwtip           tab_pagos_contab_tescxp.tip_pago%TYPE;
    wwtam           INTEGER;
    wwbase          INTEGER;
    wwinicio        INTEGER;
    wwlote          INTEGER;
    wwgenerados     INTEGER := 0;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM tab_pagos_contab_tescxp AS a
                   WHERE a.id_archivo_plano = wid_archivo_plano AND a.num_lote IS NULL) THEN
        RETURN 0;
    END IF;

    PERFORM pg_advisory_xact_lock(wclave_lock);

    SELECT COALESCE(MAX(b.num_lote), 0) INTO wwbase
    FROM tab_pagos_contab_tescxp AS b
    WHERE b.id_archivo_plano = wid_archivo_plano;
    wwinicio := wwbase;

    FOR wwtip IN
        SELECT DISTINCT c.tip_pago FROM tab_pagos_contab_tescxp AS c
        WHERE c.id_archivo_plano = wid_archivo_plano AND c.num_lote IS NULL
        ORDER BY c.tip_pago
    LOOP
        -- Beneficiarios por comprobante: 1 línea cada uno (inversores: hasta 3) + la del banco
        wwtam := CASE WHEN wwtip = 'INV' THEN 60 ELSE 190 END;

        UPDATE tab_pagos_contab_tescxp AS q
           SET num_lote = wwbase + g.grupo
          FROM (SELECT x.id_pago, ((DENSE_RANK() OVER (ORDER BY x.benef)) - 1) / wwtam + 1 AS grupo
                  FROM (SELECT y.id_pago,
                               CASE y.tip_pago
                                    WHEN 'CXP' THEN (SELECT e.id_proveedor FROM tab_pagos_cxp AS p
                                                       JOIN tab_det_archivo_plano AS e ON e.id_archivo_plano = p.id_archivo_plano
                                                        AND e.id_cronograma = p.id_cronograma AND e.id_factura = p.id_factura
                                                        AND e.id_cuota = p.id_cuota
                                                      WHERE p.id_pago = y.id_pago)
                                    WHEN 'NOM' THEN (SELECT p.id_empleado FROM tab_pagos_nomina AS p WHERE p.id_pago_nomina = y.id_pago)
                                    ELSE            (SELECT p.id_inversor FROM tab_pagos_inversion AS p WHERE p.id_pago_inversion = y.id_pago)
                               END AS benef
                          FROM tab_pagos_contab_tescxp AS y
                         WHERE y.id_archivo_plano = wid_archivo_plano AND y.num_lote IS NULL AND y.tip_pago = wwtip) AS x) AS g
         WHERE q.tip_pago = wwtip AND q.id_pago = g.id_pago;

        SELECT MAX(h.num_lote) INTO wwbase
        FROM tab_pagos_contab_tescxp AS h
        WHERE h.id_archivo_plano = wid_archivo_plano;
    END LOOP;

    -- Un comprobante por cada lote nuevo
    FOR wwlote IN wwinicio + 1 .. wwbase LOOP
        PERFORM fun_generar_comprobante_pagos_tescxp(wid_archivo_plano, wwlote::NUMERIC, NULL::DATE);
        wwgenerados := wwgenerados + 1;
    END LOOP;
    RETURN wwgenerados;
END;
$$
LANGUAGE PLPGSQL;

CREATE OR REPLACE FUNCTION fun_encolar_pagos_aprobados_tescxp(
    wfec_desde      DATE
) RETURNS INTEGER AS
$$
DECLARE
    wwarchivo       tab_pagos_contab_tescxp.id_archivo_plano%TYPE;
    wwgenerados     INTEGER := 0;
BEGIN
    IF wfec_desde IS NULL THEN
        RAISE EXCEPTION 'Indique desde qué fecha de pago se contabilizan los pagos';
    END IF;

    INSERT INTO tab_pagos_contab_tescxp (tip_pago, id_pago, id_archivo_plano)
    SELECT 'CXP', p.id_pago, p.id_archivo_plano FROM tab_pagos_cxp AS p
     WHERE p.estado_pago = 2 AND p.fec_pago >= wfec_desde
    UNION ALL
    SELECT 'NOM', p.id_pago_nomina, p.id_archivo_plano FROM tab_pagos_nomina AS p
     WHERE p.estado_pago = 2 AND p.fec_pago >= wfec_desde
    UNION ALL
    SELECT 'INV', p.id_pago_inversion, p.id_archivo_plano FROM tab_pagos_inversion AS p
     WHERE p.estado_pago = 2 AND p.fec_pago >= wfec_desde
    ON CONFLICT (tip_pago, id_pago) DO NOTHING;

    FOR wwarchivo IN
        SELECT DISTINCT a.id_archivo_plano FROM tab_pagos_contab_tescxp AS a
        WHERE a.num_lote IS NULL ORDER BY a.id_archivo_plano
    LOOP
        wwgenerados := wwgenerados + fun_procesar_cola_contab_tescxp(wwarchivo);
    END LOOP;
    RETURN wwgenerados;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, REGEXP_REPLACE(SQLERRM, '^(ERROR:\s*)+', ''));
END;
$$
LANGUAGE PLPGSQL;

CREATE OR REPLACE FUNCTION fun_regenerar_comprobante_tescxp(
    wnum_comprobante    tab_enc_comprobantes_tescxp.num_comprobante%TYPE,
    wid_tipcomprobante  tab_enc_comprobantes_tescxp.id_tipcomprobante%TYPE
) RETURNS TABLE (
    num_comprobante     tab_enc_comprobantes_tescxp.num_comprobante%TYPE,
    val_doc_origen      tab_enc_comprobantes_tescxp.val_doc_origen%TYPE
) AS
$$
DECLARE
    wwind_estado        tab_enc_comprobantes_tescxp.ind_estado%TYPE;
    wwdoc_origen        tab_enc_comprobantes_tescxp.val_doc_origen%TYPE;
    wwid_archivo        tab_enc_comprobantes_tescxp.id_archivo_plano%TYPE;
    wwnum_lote          tab_enc_comprobantes_tescxp.num_lote%TYPE;
BEGIN
    -- NULIDAD
    IF wnum_comprobante IS NULL OR wid_tipcomprobante IS NULL THEN
        RAISE EXCEPTION 'Falta el número o el tipo del comprobante';
    END IF;

    -- EXISTENCIA Y ESTADO
    SELECT a.ind_estado, a.val_doc_origen, a.id_archivo_plano, a.num_lote
      INTO wwind_estado, wwdoc_origen, wwid_archivo, wwnum_lote
    FROM tab_enc_comprobantes_tescxp AS a
    WHERE a.num_comprobante = wnum_comprobante AND a.id_tipcomprobante = wid_tipcomprobante;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'El comprobante % de tipo % no existe', wnum_comprobante, wid_tipcomprobante;
    END IF;
    IF wwind_estado <> 'REVERTIDO' THEN
        RAISE EXCEPTION 'Solo se genera de nuevo un comprobante revertido (el % está %)',
                        wwdoc_origen, LOWER(wwind_estado);
    END IF;

    -- DUPLICADO: el lote no puede tener ya otro vigente
    IF EXISTS (SELECT 1 FROM tab_enc_comprobantes_tescxp AS b
               WHERE b.val_doc_origen = wwdoc_origen AND b.ind_estado <> 'REVERTIDO') THEN
        RAISE EXCEPTION 'El documento % ya tiene un comprobante vigente', wwdoc_origen;
    END IF;

    -- OPERACIÓN: el mismo generador del pago, con las cuentas de hoy y la fecha de hoy
    RETURN QUERY
    SELECT c.num_comprobante, c.val_doc_origen
    FROM fun_generar_comprobante_pagos_tescxp(wwid_archivo, wwnum_lote, CURRENT_DATE) AS c;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, REGEXP_REPLACE(SQLERRM, '^(ERROR:\s*)+', ''));
END;
$$
LANGUAGE PLPGSQL;


--------------------------------------------------------------------------------------------------------------------------------------
-- (09-dic) NOTAS CRÉDITO DEL PROVEEDOR EN EL CRONOGRAMA DE PAGOS
-- Las notas crédito son de Compras (vw_notas_credito_compro / tab_aplica_nc_compro):
-- Tesorería no escribe en sus tablas, usa fun_aplicar_nc_compro, fun_liberar_nc_compro
-- y fun_pagar_nc_compro (compro/scripts/functions/fun_notas_credito_compro.sql).
--   · Al programar una cuota se descuentan sus notas: automático (primero las de la
--     misma orden de compra, luego de la más antigua a la más reciente) o a mano
--     (cuáles y cuánto de cada una), si tab_pmtros_tescxp.ind_nc_manual lo permite.
--   · val_a_pagar de la línea = cuota - notas; el archivo plano sale con ese valor.
--   · Si las notas cubren toda la cuota, la cuota queda pagada sin ir al banco.
--   · Si el banco rechaza, se quita la cuota o se borra el cronograma, se liberan.
--   · La deuda del proveedor baja al pagarse la cuota, por el valor completo de la
--     cuota (trg_actualizar_saldo_proveedor, sin cambios).
--------------------------------------------------------------------------------------------------------------------------------------

-- Descuenta las notas de una cuota ya insertada en el cronograma y deja el neto.
-- Uso interno (fun_insert_det_cronopagos y fun_cambiar_nc_cronograma).
CREATE OR REPLACE FUNCTION fun_aplicar_nc_cuota_tescxp (wid_cronograma  tab_det_cronopagos.id_cronograma%TYPE,
                                                        wid_factura     tab_det_cronopagos.id_factura%TYPE,
                                                        wid_cuota       tab_det_cronopagos.id_cuota%TYPE,
                                                        wmodo           CHAR(1),
                                                        wnotas          JSONB) RETURNS DECIMAL AS
$BODY$
DECLARE wval_cuota       tab_cuotasxfactura.val_cuota%TYPE;
        wid_proveedor    tab_cuentasxpagar.id_proveedor%TYPE;
        wid_ordencompra  tab_cuentasxpagar.id_ordencompra%TYPE;
        wval_nota        tab_det_cronopagos.val_nota_credito%TYPE;
        wmanual          tab_pmtros_tescxp.ind_nc_manual%TYPE;
BEGIN
    wmodo := COALESCE(NULLIF(UPPER(TRIM(wmodo)), ''), 'A');
    IF wmodo NOT IN ('A', 'M') THEN
        RAISE EXCEPTION 'El modo de las notas crédito no es válido (A automático o M manual).';
    END IF;

-- ELECCIÓN MANUAL: solo si Parámetros de Tesorería la permite
    IF wmodo = 'M' THEN
        SELECT p.ind_nc_manual INTO wmanual
          FROM tab_pmtros_tescxp p
         WHERE p.ind_borrado = FALSE
         ORDER BY p.id_empresa
         LIMIT 1;
        IF COALESCE(wmanual, TRUE) = FALSE THEN
            RAISE EXCEPTION 'La elección manual de notas crédito está desactivada en Parámetros de Tesorería: use la sugerencia automática.';
        END IF;
    END IF;

    SELECT c.val_cuota, f.id_proveedor, f.id_ordencompra
      INTO wval_cuota, wid_proveedor, wid_ordencompra
      FROM tab_cuotasxfactura c
      JOIN tab_cuentasxpagar  f ON f.id_factura = c.id_factura
     WHERE c.id_factura = wid_factura
       AND c.id_cuota   = wid_cuota;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'La cuota % de la factura % no existe.', wid_cuota, wid_factura;
    END IF;

    wval_nota := fun_aplicar_nc_compro(wid_proveedor, wid_ordencompra, wid_cronograma, wid_factura, wid_cuota,
                                       wval_cuota, wmodo, COALESCE(wnotas, '[]'::JSONB), COALESCE(fun_usuario_erp(), 'SISTEMA'));

-- NETO DE LA LÍNEA (trg_calcular_total_cronograma recalcula el total del cronograma)
    UPDATE tab_det_cronopagos
    SET    val_nota_credito = wval_nota,
           val_a_pagar      = wval_cuota - wval_nota
    WHERE  id_cronograma = wid_cronograma
      AND  id_factura    = wid_factura
      AND  id_cuota      = wid_cuota;

-- LAS NOTAS CUBRIERON TODA LA CUOTA: queda pagada sin ir al banco
-- (trg_actualizar_saldo_factura y trg_actualizar_saldo_proveedor bajan saldo y deuda)
    IF wval_nota > 0 AND wval_nota >= wval_cuota THEN
        UPDATE tab_cuotasxfactura
        SET    ind_pagada = TRUE
        WHERE  id_factura = wid_factura
          AND  id_cuota   = wid_cuota
          AND  ind_pagada = FALSE;
        PERFORM fun_pagar_nc_compro(wid_cronograma, wid_factura, wid_cuota);
    END IF;

    RETURN wval_nota;
END;
$BODY$
LANGUAGE PLPGSQL;


-- Cambia (o quita) las notas crédito de una cuota de un cronograma pendiente.
-- Solo mientras la cuota no esté en un archivo plano ni pagada.
-- wmodo 'A' = volver a la sugerencia automática; 'M' con wnotas = las elegidas
-- (lista vacía = sin notas). Devuelve el total de notas que quedó aplicado.
CREATE OR REPLACE FUNCTION fun_cambiar_nc_cronograma (wid_cronograma  tab_det_cronopagos.id_cronograma%TYPE,
                                                      wid_factura     tab_det_cronopagos.id_factura%TYPE,
                                                      wid_cuota       tab_det_cronopagos.id_cuota%TYPE,
                                                      wmodo           CHAR(1),
                                                      wnotas          JSONB) RETURNS DECIMAL AS
$BODY$
DECLARE wval_cuota   tab_cuotasxfactura.val_cuota%TYPE;
        wind_pagada  tab_cuotasxfactura.ind_pagada%TYPE;
        wtotal       tab_det_cronopagos.val_nota_credito%TYPE;
BEGIN
    IF wid_cronograma IS NULL OR wid_factura IS NULL OR wid_cuota IS NULL THEN
        RAISE EXCEPTION 'El cronograma, la factura y la cuota son obligatorios.';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM tab_enc_cronopagos
                    WHERE id_cronograma = wid_cronograma AND ind_borrado = FALSE AND ind_estado = FALSE) THEN
        RAISE EXCEPTION 'El cronograma % no existe, fue eliminado o ya está pagado.', wid_cronograma;
    END IF;

    PERFORM 1 FROM tab_det_cronopagos
     WHERE id_cronograma = wid_cronograma AND id_factura = wid_factura AND id_cuota = wid_cuota
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'La cuota % de la factura % no está en el cronograma %.', wid_cuota, wid_factura, wid_cronograma;
    END IF;

    SELECT val_cuota, ind_pagada INTO wval_cuota, wind_pagada
      FROM tab_cuotasxfactura
     WHERE id_factura = wid_factura AND id_cuota = wid_cuota;
    IF wind_pagada THEN
        RAISE EXCEPTION 'La cuota % de la factura % ya está pagada: sus notas crédito no se pueden cambiar.', wid_cuota, wid_factura;
    END IF;

    IF EXISTS (SELECT 1 FROM tab_det_archivo_plano
                WHERE id_cronograma = wid_cronograma AND id_factura = wid_factura AND id_cuota = wid_cuota) THEN
        RAISE EXCEPTION 'La cuota % de la factura % ya está en un archivo plano: sus notas crédito no se pueden cambiar.', wid_cuota, wid_factura;
    END IF;

-- SE LIBERAN LAS NOTAS ACTUALES Y SE APLICAN LAS NUEVAS
    PERFORM fun_liberar_nc_compro(wid_cronograma, wid_factura, wid_cuota, COALESCE(fun_usuario_erp(), 'SISTEMA'), 'Se cambiaron las notas de la cuota');
    UPDATE tab_det_cronopagos
    SET    val_nota_credito = 0,
           val_a_pagar      = wval_cuota
    WHERE  id_cronograma = wid_cronograma AND id_factura = wid_factura AND id_cuota = wid_cuota;

    wtotal := fun_aplicar_nc_cuota_tescxp(wid_cronograma, wid_factura, wid_cuota, wmodo, wnotas);

    PERFORM fun_cerrar_cronograma_procesado(wid_cronograma);
    RETURN wtotal;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;