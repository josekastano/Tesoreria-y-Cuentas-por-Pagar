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
              WHERE proname IN ('fun_update_motivos_rechazo',
                                -- (04-dic) comprobantes contables
                                'fun_update_cuentas_contab_tescxp',
                                'fun_update_cta_empresa_contab_tescxp',
                                'fun_update_tipo_pago_contab_tescxp',   -- ya no existe: se quitó el interruptor por tipo de pago
                                'fun_anular_comprobante_tescxp',   -- ya no existe: los comprobantes no se anulan
                                'fun_sincronizar_comprobantes_tescxp',
                                'fun_enviar_comprobantes_tescxp',
                                'fun_revertir_comprobante_tescxp',

                                'fun_update_festivos',
                                'fun_update_enc_caja_menor',
                                'fun_update_det_caja_menor',
                                'fun_update_pmtros_tescxp',
                                'fun_update_ctas_empresa',
                                'fun_update_bancoxprov',
                                'fun_update_enc_cronopagos',
                                'fun_update_enc_archivo_plano',
                                'fun_update_codigos_respuesta_banco',
                                'fun_update_bancos',
                                'fun_update_pagos_cxp',
                                'fun_update_origen_archivo_plano',
                                'fun_update_archivo_nomina',
                                'fun_update_archivo_inversion',
                                'fun_update_pagos_nomina',
                                'fun_update_pagos_inversion') LOOP
        EXECUTE 'DROP FUNCTION ' || r.fn;
    END LOOP;
END $$;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE UPDATE DE FESTIVOS
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_update_festivos (wid_festivo     tab_festivos.id_festivo%TYPE,
                                                wfecha          tab_festivos.fecha%TYPE,
                                                wnom_festivo    tab_festivos.nom_festivo%TYPE) RETURNS BOOLEAN AS
$BODY$
BEGIN

-- FORMATO: lista blanca de caracteres (mismo patrón que erp_lib en PHP y JS).
-- Un valor vacío o nulo pasa aquí; lo obligatorio lo validan las reglas de abajo.
    IF wnom_festivo IS NOT NULL AND wnom_festivo <> '' AND wnom_festivo !~ '^[A-Za-zÁÉÍÓÚáéíóúÑñÜü0-9 .,&()/''-]+$' THEN
        RAISE EXCEPTION 'El nombre del festivo solo admite letras, números, espacios y los signos . , - & ( ) / ''';
    END IF;

-- VALIDAR QUE EL ID DEL FESTIVO NO SEA NULO
    IF wid_festivo IS NULL THEN
        RAISE EXCEPTION 'El ID del festivo no puede ser nulo.';
    END IF;

-- VALIDAR QUE LA FECHA NO SEA NULA
    IF wfecha IS NULL THEN
        RAISE EXCEPTION 'La fecha del festivo no puede ser nula.';
    END IF;

-- VALIDAR QUE EL NOMBRE DEL FESTIVO NO SEA NULO
    IF wnom_festivo IS NULL THEN
        RAISE EXCEPTION 'El nombre del festivo no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL FESTIVO EXISTA Y NO ESTÉ BORRADO
    IF NOT EXISTS (SELECT 1 FROM tab_festivos WHERE id_festivo = wid_festivo AND ind_borrado = FALSE) THEN
        RAISE EXCEPTION 'El festivo % no existe o se encuentra inactivo.', wid_festivo;
    END IF;

-- VALIDAR QUE LA FECHA NO SEA MENOR A LA ACTUAL
    IF wfecha < CURRENT_DATE THEN
        RAISE EXCEPTION 'La fecha del festivo no puede ser anterior a la fecha actual.';
    END IF;

-- VALIDAR QUE EL NOMBRE NO SEA VACÍO
    IF wnom_festivo = '' THEN
        RAISE EXCEPTION 'El nombre del festivo no puede estar vacío.';
    END IF;

-- VALIDAR QUE EL NOMBRE ESTÉ ENTRE 3 Y 30 CARACTERES
    IF LENGTH(wnom_festivo) < 3 OR LENGTH(wnom_festivo) > 50 THEN
        RAISE EXCEPTION 'El nombre del festivo debe tener entre 3 y 50 caracteres.';
    END IF;

-- VALIDAR QUE NO EXISTA OTRO FESTIVO ACTIVO EN LA MISMA FECHA
    IF EXISTS (SELECT 1 FROM tab_festivos WHERE fecha = wfecha AND id_festivo <> wid_festivo AND ind_borrado = FALSE) THEN
        RAISE EXCEPTION 'Ya existe otro festivo activo registrado en la fecha %.', wfecha;
    END IF;

-- SI TODO VA BIEN, SE ACTUALIZA EN tab_festivos
    UPDATE tab_festivos
    SET    fecha       = wfecha,
           nom_festivo = wnom_festivo
    WHERE  id_festivo  = wid_festivo;

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE UPDATE DE ENCABEZADO DE CAJA MENOR
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_update_enc_caja_menor (wid_caja_menor      tab_enc_caja_menor.id_caja_menor%TYPE,
                                                      wnom_caja_menor     tab_enc_caja_menor.nom_caja_menor%TYPE) RETURNS BOOLEAN AS
$BODY$
BEGIN

-- FORMATO: lista blanca de caracteres (mismo patrón que erp_lib en PHP y JS).
-- Un valor vacío o nulo pasa aquí; lo obligatorio lo validan las reglas de abajo.
    IF wnom_caja_menor IS NOT NULL AND wnom_caja_menor <> '' AND wnom_caja_menor !~ '^[A-Za-zÁÉÍÓÚáéíóúÑñÜü0-9 .,&()/''-]+$' THEN
        RAISE EXCEPTION 'El nombre de la caja solo admite letras, números, espacios y los signos . , - & ( ) / ''';
    END IF;

-- VALIDAR QUE EL ID DE LA CAJA MENOR NO SEA NULO
    IF wid_caja_menor IS NULL THEN
        RAISE EXCEPTION 'El ID de la caja menor no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL NOMBRE DE LA CAJA MENOR NO SEA NULO
    IF wnom_caja_menor IS NULL THEN
        RAISE EXCEPTION 'El nombre de la caja menor no puede ser nulo.';
    END IF;

-- VALIDAR QUE LA CAJA MENOR EXISTA, ESTÉ ACTIVA Y NO ESTÉ CERRADA
    IF NOT EXISTS (SELECT 1 FROM tab_enc_caja_menor WHERE id_caja_menor = wid_caja_menor AND ind_estado_caja_m = TRUE) THEN
        RAISE EXCEPTION 'La caja menor % no existe, está inactiva o ya fue cerrada.', wid_caja_menor;
    END IF;

-- VALIDAR QUE EL NOMBRE NO SEA VACÍO
    IF wnom_caja_menor = '' THEN
        RAISE EXCEPTION 'El nombre de la caja menor no puede estar vacío.';
    END IF; 

-- VALIDAR QUE EL NOMBRE ESTÉ ENTRE 3 Y 50 CARACTERES
    IF LENGTH(wnom_caja_menor) < 3 OR LENGTH(wnom_caja_menor) > 50 THEN
        RAISE EXCEPTION 'El nombre de la caja menor debe tener entre 3 y 50 caracteres.';
    END IF;

-- SI TODO VA BIEN, SE ACTUALIZA EN tab_enc_caja_menor
    UPDATE tab_enc_caja_menor
    SET    nom_caja_menor = wnom_caja_menor
    WHERE  id_caja_menor  = wid_caja_menor;

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE UPDATE (CAMBIO DE ESTADO) DE DETALLE DE CAJA MENOR
-- CORRECCIÓN: no permite cambiar el estado de movimientos de una caja cerrada.
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_update_det_caja_menor (wid_caja_menor      tab_det_caja_menor.id_caja_menor%TYPE,
                                                      wid_movimiento      tab_det_caja_menor.id_movimiento%TYPE,
                                                      wind_estado         tab_det_caja_menor.ind_estado%TYPE) RETURNS BOOLEAN AS
$BODY$

DECLARE
    wind_estado_actual  tab_det_caja_menor.ind_estado%TYPE;
    wcaja_activa        tab_enc_caja_menor.ind_estado_caja_m%TYPE;

BEGIN

-- VALIDAR QUE EL ID DE LA CAJA MENOR NO SEA NULO
    IF wid_caja_menor IS NULL THEN
        RAISE EXCEPTION 'El ID de la caja menor no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL ID DEL MOVIMIENTO NO SEA NULO
    IF wid_movimiento IS NULL THEN
        RAISE EXCEPTION 'El ID del movimiento no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL INDICADOR DE ESTADO NO SEA NULO
    IF wind_estado IS NULL THEN
        RAISE EXCEPTION 'El indicador de estado no puede ser nulo.';
    END IF;

-- VALIDAR QUE LA CAJA EXISTA Y ESTÉ ACTIVA
    SELECT ind_estado_caja_m INTO wcaja_activa
    FROM   tab_enc_caja_menor
    WHERE  id_caja_menor = wid_caja_menor
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'La caja menor % no existe.', wid_caja_menor;
    END IF;

    IF wcaja_activa IS NOT TRUE THEN
        RAISE EXCEPTION 'La caja menor % está cerrada; sus movimientos no pueden modificarse.', wid_caja_menor;
    END IF;

-- VALIDAR QUE EL MOVIMIENTO EXISTA Y OBTENER SU ESTADO ACTUAL
    SELECT ind_estado INTO wind_estado_actual
    FROM   tab_det_caja_menor
    WHERE  id_caja_menor = wid_caja_menor AND id_movimiento = wid_movimiento;

    IF wind_estado_actual IS NULL THEN
        RAISE EXCEPTION 'El movimiento % de la caja menor % no existe.', wid_movimiento, wid_caja_menor;
    END IF;

-- VALIDAR QUE EL MOVIMIENTO NO ESTÉ YA REEMBOLSADO (ESTADO FINAL)
    IF wind_estado_actual = 3 THEN
        RAISE EXCEPTION 'El movimiento % ya fue reembolsado y no puede modificarse.', wid_movimiento;
    END IF;

-- VALIDAR QUE EL INDICADOR DE ESTADO ESTÉ ENTRE 1 Y 3
    IF wind_estado < 1 OR wind_estado > 3 THEN
        RAISE EXCEPTION 'El indicador de estado debe ser 1 (Pendiente), 2 (Aprobado) o 3 (Reembolsado).';
    END IF;

-- VALIDAR QUE NO SE INTENTE RETROCEDER EL ESTADO (1 -> 2 -> 3, no al revés)
    IF wind_estado < wind_estado_actual THEN
        RAISE EXCEPTION 'No se puede regresar el movimiento del estado % al estado %.', wind_estado_actual, wind_estado;
    END IF;

-- SE ACTUALIZA EL ESTADO EN tab_det_caja_menor
-- (el ajuste de monto_disponible lo hace el trigger trg_actualizar_disponible_caja_menor)
    UPDATE tab_det_caja_menor
    SET    ind_estado    = wind_estado
    WHERE  id_caja_menor = wid_caja_menor AND id_movimiento = wid_movimiento;

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;


--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE UPDATE DE PARÁMETROS DE TESORERÍA Y CXP
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_update_pmtros_tescxp (wid_empresa         tab_pmtros_tescxp.id_empresa%TYPE,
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

-- VALIDAR QUE LA EMPRESA EXISTA Y NO ESTÉ BORRADA
    IF NOT EXISTS (SELECT 1 FROM tab_pmtros_tescxp WHERE id_empresa = wid_empresa AND ind_borrado = FALSE) THEN
        RAISE EXCEPTION 'La empresa % no existe en los parámetros o se encuentra inactiva.', wid_empresa;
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

-- SI TODO VA BIEN, SE ACTUALIZA EN tab_pmtros_tescxp
    UPDATE tab_pmtros_tescxp
    SET    fec_diapago1      = wfec_diapago1,
           fec_diapago2      = wfec_diapago2,
           fec_diapago3      = wfec_diapago3,
           val_min_reembolso = wval_min_reembolso
    WHERE  id_empresa        = wid_empresa;

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE UPDATE DE CUENTAS DE LA EMPRESA
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_update_ctas_empresa (wid_empresa         tab_ctas_empresa.id_empresa%TYPE,
                                                    wcta_empresa        tab_ctas_empresa.cta_empresa%TYPE,
                                                    wid_banco           tab_ctas_empresa.id_banco%TYPE,
                                                    wind_tipocuenta     tab_ctas_empresa.ind_tipocuenta%TYPE) RETURNS BOOLEAN AS
$BODY$
BEGIN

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

-- VALIDAR QUE LA CUENTA DE LA EMPRESA EXISTA Y NO ESTÉ BORRADA
    IF NOT EXISTS (SELECT 1 FROM tab_ctas_empresa WHERE id_empresa = wid_empresa AND cta_empresa = wcta_empresa AND ind_borrado = FALSE) THEN
        RAISE EXCEPTION 'La cuenta % de la empresa % no existe o se encuentra inactiva.', wcta_empresa, wid_empresa;
    END IF;

-- VALIDAR QUE EL BANCO EXISTA
    IF NOT EXISTS (SELECT 1 FROM tab_bancos WHERE id_banco = wid_banco) THEN
        RAISE EXCEPTION 'El banco % no existe.', wid_banco;
    END IF;

-- VALIDAR QUE EL ID DEL BANCO TENGA ENTRE 6 Y 10 CARACTERES
    IF LENGTH(wid_banco) < 6 OR LENGTH(wid_banco) > 10 THEN
        RAISE EXCEPTION 'El ID del banco debe tener entre 6 y 10 caracteres.';
    END IF;

-- SI TODO VA BIEN, SE ACTUALIZA EN tab_ctas_empresa
    UPDATE tab_ctas_empresa
    SET    id_banco       = wid_banco,
           ind_tipocuenta = wind_tipocuenta
    WHERE  id_empresa     = wid_empresa AND cta_empresa = wcta_empresa;

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE UPDATE DE BANCOS POR PROVEEDORES
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_update_bancoxprov (wid_proveedor       tab_bancoxprov.id_proveedor%TYPE,
                                                  wcta_proveedor      tab_bancoxprov.cta_proveedor%TYPE,
                                                  wid_banco           tab_bancoxprov.id_banco%TYPE,
                                                  wind_tipocuenta     tab_bancoxprov.ind_tipocuenta%TYPE) RETURNS BOOLEAN AS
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

-- VALIDAR QUE EL ID DEL BANCO NO SEA NULO
    IF wid_banco IS NULL THEN
        RAISE EXCEPTION 'El ID del banco no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL INDICADOR DE TIPO DE CUENTA NO SEA NULO
    IF wind_tipocuenta IS NULL THEN
        RAISE EXCEPTION 'El indicador de tipo de cuenta no puede ser nulo.';
    END IF;

-- VALIDAR QUE LA CUENTA DEL PROVEEDOR EXISTA Y NO ESTÉ BORRADA
    IF NOT EXISTS (SELECT 1 FROM tab_bancoxprov WHERE id_proveedor = wid_proveedor AND cta_proveedor = wcta_proveedor AND ind_borrado = FALSE) THEN
        RAISE EXCEPTION 'La cuenta % del proveedor % no existe o se encuentra inactiva.', wcta_proveedor, wid_proveedor;
    END IF;

-- VALIDAR QUE EL BANCO EXISTA
    IF NOT EXISTS (SELECT 1 FROM tab_bancos WHERE id_banco = wid_banco) THEN
        RAISE EXCEPTION 'El banco % no existe.', wid_banco;
    END IF;

-- VALIDAR QUE EL ID DEL BANCO TENGA ENTRE 6 Y 10 CARACTERES
    IF LENGTH(wid_banco) < 6 OR LENGTH(wid_banco) > 10 THEN
        RAISE EXCEPTION 'El ID del banco debe tener entre 6 y 10 caracteres.';
    END IF;

-- SI TODO VA BIEN, SE ACTUALIZA EN tab_bancoxprov
    UPDATE tab_bancoxprov
    SET    id_banco       = wid_banco,
           ind_tipocuenta = wind_tipocuenta
    WHERE  id_proveedor   = wid_proveedor AND cta_proveedor = wcta_proveedor;

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE UPDATE DE ENCABEZADO DE CRONOGRAMA DE PAGOS
-- NOTA: ind_estado (pagado/pendiente) NO se actualiza aquí; lo cierra
--       fun_cerrar_cronograma_procesado cuando el banco ya respondió todas sus
--       cuotas (aprobadas o rechazadas).
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_update_enc_cronopagos (wid_cronograma      tab_enc_cronopagos.id_cronograma%TYPE,
                                                      wnom_cronograma     tab_enc_cronopagos.nom_cronograma%TYPE,
                                                      wfec_programacion   tab_enc_cronopagos.fec_programacion%TYPE) RETURNS BOOLEAN AS
$BODY$
BEGIN

-- FORMATO: lista blanca de caracteres (mismo patrón que erp_lib en PHP y JS).
-- Un valor vacío o nulo pasa aquí; lo obligatorio lo validan las reglas de abajo.
    IF wnom_cronograma IS NOT NULL AND wnom_cronograma <> '' AND wnom_cronograma !~ '^[A-Za-zÁÉÍÓÚáéíóúÑñÜü0-9 .,&()/''-]+$' THEN
        RAISE EXCEPTION 'El nombre del cronograma solo admite letras, números, espacios y los signos . , - & ( ) / ''';
    END IF;

-- VALIDAR QUE EL ID DEL CRONOGRAMA NO SEA NULO
    IF wid_cronograma IS NULL THEN
        RAISE EXCEPTION 'El ID del cronograma no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL NOMBRE DEL CRONOGRAMA NO SEA NULO
    IF wnom_cronograma IS NULL THEN
        RAISE EXCEPTION 'El nombre del cronograma no puede ser nulo.';
    END IF;

-- VALIDAR QUE LA FECHA DE PROGRAMACIÓN NO SEA NULA
    IF wfec_programacion IS NULL THEN
        RAISE EXCEPTION 'La fecha de programación no puede ser nula.';
    END IF;

-- VALIDAR QUE EL CRONOGRAMA EXISTA, NO ESTÉ BORRADO Y ESTÉ PENDIENTE (NO PAGADO)
    IF NOT EXISTS (SELECT 1 FROM tab_enc_cronopagos WHERE id_cronograma = wid_cronograma AND ind_borrado = FALSE AND ind_estado = FALSE) THEN
        RAISE EXCEPTION 'El cronograma % no existe, se encuentra inactivo o ya fue pagado.', wid_cronograma;
    END IF;

-- VALIDAR QUE EL NOMBRE NO SEA VACÍO
    IF wnom_cronograma = '' THEN
        RAISE EXCEPTION 'El nombre del cronograma no puede estar vacío.';
    END IF;

-- VALIDAR QUE EL NOMBRE ESTÉ ENTRE 3 Y 30 CARACTERES
    IF LENGTH(wnom_cronograma) < 3 OR LENGTH(wnom_cronograma) > 30 THEN
        RAISE EXCEPTION 'El nombre del cronograma debe tener entre 3 y 30 caracteres.';
    END IF;

-- VALIDAR QUE LA FECHA DE PROGRAMACIÓN SEA MAYOR O IGUAL A LA FECHA ACTUAL
    IF wfec_programacion < CURRENT_DATE THEN
        RAISE EXCEPTION 'La fecha de programación no puede ser anterior a la fecha actual.';
    END IF;

-- SI TODO VA BIEN, SE ACTUALIZA EN tab_enc_cronopagos
    UPDATE tab_enc_cronopagos
    SET    nom_cronograma    = wnom_cronograma,
           fec_programacion  = wfec_programacion
    WHERE  id_cronograma     = wid_cronograma;

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE UPDATE DE ENCABEZADO DE ARCHIVO PLANO
-- NOTA: Solo se permite editar mientras el archivo plano NO haya sido generado (ind_generado = FALSE).
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_update_enc_archivo_plano (wid_archivo_plano   tab_enc_archivo_plano.id_archivo_plano%TYPE,
                                                         wid_banco           tab_enc_archivo_plano.id_banco%TYPE,
                                                         wnom_archivo        tab_enc_archivo_plano.nom_archivo%TYPE) RETURNS BOOLEAN AS
$BODY$
BEGIN

-- FORMATO: lista blanca de caracteres (mismo patrón que erp_lib en PHP y JS).
-- Un valor vacío o nulo pasa aquí; lo obligatorio lo validan las reglas de abajo.
    IF wnom_archivo IS NOT NULL AND wnom_archivo <> '' AND wnom_archivo !~ '^[A-Za-zÁÉÍÓÚáéíóúÑñÜü0-9 .,&()/''-]+$' THEN
        RAISE EXCEPTION 'El nombre del archivo solo admite letras, números, espacios y los signos . , - & ( ) / ''';
    END IF;

-- VALIDAR QUE EL ID DEL ARCHIVO PLANO NO SEA NULO
    IF wid_archivo_plano IS NULL THEN
        RAISE EXCEPTION 'El ID del archivo plano no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL ID DEL BANCO NO SEA NULO
    IF wid_banco IS NULL THEN
        RAISE EXCEPTION 'El ID del banco no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL NOMBRE DEL ARCHIVO NO SEA NULO
    IF wnom_archivo IS NULL THEN
        RAISE EXCEPTION 'El nombre del archivo plano no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL ARCHIVO PLANO EXISTA Y NO ESTÉ GENERADO AÚN
    IF NOT EXISTS (SELECT 1 FROM tab_enc_archivo_plano WHERE id_archivo_plano = wid_archivo_plano AND ind_generado = FALSE) THEN
        RAISE EXCEPTION 'El archivo plano % no existe o ya fue generado.', wid_archivo_plano;
    END IF;

-- VALIDAR QUE EL BANCO EXISTA
    IF NOT EXISTS (SELECT 1 FROM tab_bancos WHERE id_banco = wid_banco) THEN
        RAISE EXCEPTION 'El banco % no existe.', wid_banco;
    END IF;

-- VALIDAR QUE EL ID DEL BANCO TENGA ENTRE 6 Y 10 CARACTERES
    IF LENGTH(wid_banco) < 6 OR LENGTH(wid_banco) > 10 THEN
        RAISE EXCEPTION 'El ID del banco debe tener entre 6 y 10 caracteres.';
    END IF;

-- VALIDAR QUE EL NOMBRE DEL ARCHIVO NO SEA VACÍO
    IF wnom_archivo = '' THEN
        RAISE EXCEPTION 'El nombre del archivo plano no puede estar vacío.';
    END IF;

-- VALIDAR QUE EL NOMBRE DEL ARCHIVO TENGA ENTRE 3 Y 30 CARACTERES
    IF LENGTH(wnom_archivo) < 3 OR LENGTH(wnom_archivo) > 30 THEN
        RAISE EXCEPTION 'El nombre del archivo plano debe tener entre 3 y 30 caracteres.';
    END IF;

-- SI TODO VA BIEN, SE ACTUALIZA EN tab_enc_archivo_plano
    UPDATE tab_enc_archivo_plano
    SET    id_banco          = wid_banco,
           nom_archivo       = wnom_archivo
    WHERE  id_archivo_plano  = wid_archivo_plano;

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE UPDATE DE CÓDIGOS DE RESPUESTA DEL BANCO
-- NOTA: id_codigo e id_banco identifican el registro y no se cambian. Con
--       wind_borrado = FALSE se puede reactivar un código dado de baja.
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_update_codigos_respuesta_banco (wid_codigo      tab_codigos_respuesta_banco.id_codigo%TYPE,
                                                               wid_banco       tab_codigos_respuesta_banco.id_banco%TYPE,
                                                               wdes_motivo     tab_codigos_respuesta_banco.des_motivo%TYPE,
                                                               wind_borrado    tab_codigos_respuesta_banco.ind_borrado%TYPE) RETURNS BOOLEAN AS
$BODY$
BEGIN

-- FORMATO: lista blanca de caracteres (mismo patrón que erp_lib en PHP y JS).
-- Un valor vacío o nulo pasa aquí; lo obligatorio lo validan las reglas de abajo.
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

    IF wind_borrado IS NULL THEN
        RAISE EXCEPTION 'El indicador de borrado no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL CÓDIGO EXISTA
    IF NOT EXISTS (SELECT 1 FROM tab_codigos_respuesta_banco WHERE id_codigo = wid_codigo AND id_banco = wid_banco) THEN
        RAISE EXCEPTION 'El código % no existe para el banco %.', wid_codigo, wid_banco;
    END IF;

-- VALIDAR LONGITUD DE LA DESCRIPCIÓN
    IF LENGTH(TRIM(wdes_motivo)) < 3 OR LENGTH(wdes_motivo) > 100 THEN
        RAISE EXCEPTION 'La descripción del código debe tener entre 3 y 100 caracteres.';
    END IF;

-- SI TODO VA BIEN, SE ACTUALIZA
    UPDATE tab_codigos_respuesta_banco
    SET    des_motivo  = TRIM(wdes_motivo),
           ind_borrado = wind_borrado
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
-- FUNCIÓN DE UPDATE DE BANCOS
-- NOTA: Actualiza el nombre y el indicador de estado del banco. Si se envía wind_estado en
--       FALSE (inactivar), no se permite hacerlo si el banco está siendo usado en cuentas
--       activas de la empresa o de proveedores.
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_update_bancos (wid_banco     tab_bancos.id_banco%TYPE,
                                              wnom_banco     tab_bancos.nom_banco%TYPE,
                                              wind_estado    tab_bancos.ind_estado%TYPE) RETURNS BOOLEAN AS
$BODY$
BEGIN

-- FORMATO: lista blanca de caracteres (mismo patrón que erp_lib en PHP y JS).
-- Un valor vacío o nulo pasa aquí; lo obligatorio lo validan las reglas de abajo.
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

-- VALIDAR QUE EL BANCO EXISTA Y NO ESTÉ BORRADO
    IF NOT EXISTS (SELECT 1 FROM tab_bancos WHERE id_banco = wid_banco AND ind_borrado = FALSE) THEN
        RAISE EXCEPTION 'El banco % no existe o se encuentra borrado.', wid_banco;
    END IF;

-- VALIDAR QUE EL NOMBRE DEL BANCO NO SEA VACÍO
    IF wnom_banco = '' THEN
        RAISE EXCEPTION 'El nombre del banco no puede estar vacío.';
    END IF;

-- VALIDAR QUE EL NOMBRE DEL BANCO TENGA ENTRE 4 Y 50 CARACTERES
    IF LENGTH(wnom_banco) < 4 OR LENGTH(wnom_banco) > 50 THEN
        RAISE EXCEPTION 'El nombre del banco debe tener entre 4 y 50 caracteres.';
    END IF;

-- SI SE VA A INACTIVAR EL BANCO (wind_estado = FALSE), VALIDAR QUE NO ESTÉ SIENDO USADO
    IF wind_estado = FALSE THEN

        IF EXISTS (SELECT 1 FROM tab_ctas_empresa WHERE id_banco = wid_banco AND ind_borrado = FALSE) THEN
            RAISE EXCEPTION 'El banco % está asociado a cuentas activas de la empresa y no puede ser inactivado.', wid_banco;
        END IF;

        IF EXISTS (SELECT 1 FROM tab_bancoxprov WHERE id_banco = wid_banco AND ind_borrado = FALSE) THEN
            RAISE EXCEPTION 'El banco % está asociado a cuentas activas de proveedores y no puede ser inactivado.', wid_banco;
        END IF;

    END IF;

-- SI TODO VA BIEN, SE ACTUALIZA EN tab_bancos
    UPDATE tab_bancos
    SET    nom_banco  = wnom_banco,
           ind_estado = wind_estado
    WHERE  id_banco   = wid_banco;

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE UPDATE DE PAGOS DE CUENTAS POR PAGAR
-- NOTA: Solo resuelve pagos que siguen en 1 (PENDIENTE): los pasa a 2
--       (APROBADO) o 3 (RECHAZADO) con el código que mandó el banco. Un pago
--       ya resuelto no se vuelve a cambiar; si fue rechazado, la cuota se
--       reintenta en un archivo plano nuevo.
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_update_pagos_cxp (wid_pago        tab_pagos_cxp.id_pago%TYPE,
                                                 westado_pago    tab_pagos_cxp.estado_pago%TYPE,
                                                 wid_codigo      tab_pagos_cxp.id_codigo%TYPE) RETURNS BOOLEAN AS
$BODY$

DECLARE westado_actual  tab_pagos_cxp.estado_pago%TYPE;
        wid_banco       tab_pagos_cxp.id_banco%TYPE;
        wid_factura     tab_pagos_cxp.id_factura%TYPE;
        wid_cuota       tab_pagos_cxp.id_cuota%TYPE;
        wid_cronograma  tab_pagos_cxp.id_cronograma%TYPE;

BEGIN

-- VALIDAR QUE LOS CAMPOS NO SEAN NULOS
    IF wid_pago IS NULL THEN
        RAISE EXCEPTION 'El ID del pago no puede ser nulo.';
    END IF;

    IF westado_pago IS NULL THEN
        RAISE EXCEPTION 'El estado del pago no puede ser nulo.';
    END IF;

    IF wid_codigo IS NULL THEN
        RAISE EXCEPTION 'El código de respuesta del banco no puede ser nulo.';
    END IF;

-- VALIDAR QUE EL PAGO EXISTA Y TRAER SUS DATOS
    SELECT estado_pago, id_banco, id_factura, id_cuota, id_cronograma
      INTO westado_actual, wid_banco, wid_factura, wid_cuota, wid_cronograma
      FROM tab_pagos_cxp
     WHERE id_pago = wid_pago;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'El pago % no existe.', wid_pago;
    END IF;

-- VALIDAR QUE SIGA EN PENDIENTE
    IF westado_actual <> 1 THEN
        RAISE EXCEPTION 'El pago % ya fue resuelto (estado %) y no puede modificarse.', wid_pago,
            CASE westado_actual WHEN 2 THEN 'APROBADO' ELSE 'RECHAZADO' END;
    END IF;

-- VALIDAR QUE EL ESTADO NUEVO SEA APROBADO O RECHAZADO
    IF westado_pago NOT IN (2, 3) THEN
        RAISE EXCEPTION 'El estado % no es válido: debe ser 2 (Aprobado) o 3 (Rechazado).', westado_pago;
    END IF;

-- VALIDAR QUE EL CÓDIGO EXISTA Y ESTÉ ACTIVO PARA EL BANCO DEL PAGO
    IF NOT EXISTS (SELECT 1 FROM tab_codigos_respuesta_banco
                    WHERE id_codigo   = wid_codigo
                      AND id_banco    = wid_banco
                      AND ind_borrado = FALSE) THEN
        RAISE EXCEPTION 'El código % no existe o está inactivo para el banco %.', wid_codigo, wid_banco;
    END IF;

-- SI SE VA A APROBAR, VALIDAR QUE LA CUOTA NO ESTÉ YA PAGADA
    IF westado_pago = 2 AND EXISTS (SELECT 1 FROM tab_cuotasxfactura
                                     WHERE id_factura = wid_factura
                                       AND id_cuota   = wid_cuota
                                       AND ind_pagada = TRUE) THEN
        RAISE EXCEPTION 'La cuota % de la factura % ya fue pagada.', wid_cuota, wid_factura;
    END IF;

-- SI TODO VA BIEN, SE ACTUALIZA EN tab_pagos_cxp
    UPDATE tab_pagos_cxp
    SET    estado_pago = westado_pago,
           id_codigo   = wid_codigo
    WHERE  id_pago     = wid_pago;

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
-- FUNCIÓN AUXILIAR: CAMBIAR NOMBRE, CUENTA DE ORIGEN Y FECHA DE UN ARCHIVO PLANO
-- La usan fun_update_archivo_nomina y fun_update_archivo_inversion: Nómina y
-- Financiero no eligen de qué cuenta sale el dinero; Tesorería lo ajusta
-- antes de descargar el archivo. Banco y tipo de cuenta salen de la cuenta
-- elegida. Solo mientras el archivo no esté generado.
-- No se llama desde PHP.
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_update_origen_archivo_plano (wid_archivo_plano  tab_enc_archivo_plano.id_archivo_plano%TYPE,
                                                            wnom_archivo       tab_enc_archivo_plano.nom_archivo%TYPE,
                                                            wid_empresa        tab_enc_archivo_plano.id_empresa%TYPE,
                                                            wcta_empresa       tab_enc_archivo_plano.cta_empresa%TYPE,
                                                            wfecha_aplicacion  tab_enc_archivo_plano.fecha_aplicacion%TYPE) RETURNS VOID AS
$BODY$
DECLARE wind_generado  tab_enc_archivo_plano.ind_generado%TYPE;
        wcta           RECORD;
        wdia1          tab_pmtros_tescxp.fec_diapago1%TYPE;
        wdia2          tab_pmtros_tescxp.fec_diapago2%TYPE;
        wdia3          tab_pmtros_tescxp.fec_diapago3%TYPE;
        wnom_festivo   tab_festivos.nom_festivo%TYPE;
BEGIN

    IF wid_archivo_plano IS NULL OR wnom_archivo IS NULL OR wid_empresa IS NULL
       OR wcta_empresa IS NULL OR wfecha_aplicacion IS NULL THEN
        RAISE EXCEPTION 'Archivo, nombre, cuenta de origen y fecha de aplicación son obligatorios.';
    END IF;

    SELECT ind_generado INTO wind_generado
      FROM tab_enc_archivo_plano
     WHERE id_archivo_plano = wid_archivo_plano;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'El archivo plano % no existe.', wid_archivo_plano;
    END IF;

    IF wind_generado THEN
        RAISE EXCEPTION 'El archivo plano % ya fue generado y no se puede editar.', wid_archivo_plano;
    END IF;

    IF LENGTH(TRIM(wnom_archivo)) < 3 OR LENGTH(wnom_archivo) > 30 THEN
        RAISE EXCEPTION 'El nombre del archivo plano debe tener entre 3 y 30 caracteres.';
    END IF;

-- CUENTA DE ORIGEN ACTIVA, CON BANCO ACTIVO
    SELECT c.id_banco, c.ind_tipocuenta
      INTO wcta
      FROM tab_ctas_empresa c
      JOIN tab_bancos       b ON b.id_banco = c.id_banco
     WHERE c.id_empresa  = wid_empresa
       AND c.cta_empresa = wcta_empresa
       AND c.ind_borrado = FALSE
       AND b.ind_borrado = FALSE
       AND b.ind_estado  = TRUE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'La cuenta % no está registrada, está inactiva o su banco está inactivo.', wcta_empresa;
    END IF;

-- FECHA: no pasada, día de pago y no festivo (misma regla que fun_insert_enc_archivo_plano)
    IF wfecha_aplicacion < CURRENT_DATE THEN
        RAISE EXCEPTION 'La fecha de aplicación no puede ser anterior a la fecha actual.';
    END IF;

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

    SELECT nom_festivo INTO wnom_festivo
      FROM tab_festivos
     WHERE fecha = wfecha_aplicacion AND ind_borrado = FALSE
     LIMIT 1;

    IF FOUND THEN
        RAISE EXCEPTION 'La fecha de aplicación % es festivo (%).', TO_CHAR(wfecha_aplicacion, 'DD/MM/YYYY'), wnom_festivo;
    END IF;

    UPDATE tab_enc_archivo_plano
       SET nom_archivo      = TRIM(wnom_archivo),
           id_empresa       = wid_empresa,
           cta_empresa      = wcta_empresa,
           id_banco         = wcta.id_banco,
           ind_tipocuenta   = wcta.ind_tipocuenta,
           fecha_aplicacion = wfecha_aplicacion
     WHERE id_archivo_plano = wid_archivo_plano;
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN: EDITAR UN ARCHIVO DE NÓMINA (nombre, cuenta de origen y fecha)
-- Tesorería puede cambiar de qué cuenta sale el dinero y cuándo se aplica
-- mientras no lo haya descargado (también en los archivos viejos que Nómina
-- enviaba directo).
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_update_archivo_nomina (wid_archivo_plano  tab_enc_archivo_plano.id_archivo_plano%TYPE,
                                                      wnom_archivo       tab_enc_archivo_plano.nom_archivo%TYPE,
                                                      wid_empresa        tab_enc_archivo_plano.id_empresa%TYPE,
                                                      wcta_empresa       tab_enc_archivo_plano.cta_empresa%TYPE,
                                                      wfecha_aplicacion  tab_enc_archivo_plano.fecha_aplicacion%TYPE) RETURNS BOOLEAN AS
$BODY$
BEGIN
    IF fun_tipo_archivo_plano(wid_archivo_plano) IS DISTINCT FROM 'NOMINA' THEN
        RAISE EXCEPTION 'El archivo plano % no existe o no es de nómina.', wid_archivo_plano;
    END IF;

    PERFORM fun_update_origen_archivo_plano(wid_archivo_plano, wnom_archivo, wid_empresa, wcta_empresa, wfecha_aplicacion);
    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN: EDITAR UN ARCHIVO DE INVERSIONES (nombre, cuenta de origen y fecha)
-- Financiero no elige de qué cuenta sale el dinero: Tesorería lo ajusta aquí
-- antes de descargarlo.
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_update_archivo_inversion (wid_archivo_plano  tab_enc_archivo_plano.id_archivo_plano%TYPE,
                                                         wnom_archivo       tab_enc_archivo_plano.nom_archivo%TYPE,
                                                         wid_empresa        tab_enc_archivo_plano.id_empresa%TYPE,
                                                         wcta_empresa       tab_enc_archivo_plano.cta_empresa%TYPE,
                                                         wfecha_aplicacion  tab_enc_archivo_plano.fecha_aplicacion%TYPE) RETURNS BOOLEAN AS
$BODY$
BEGIN
    IF fun_tipo_archivo_plano(wid_archivo_plano) IS DISTINCT FROM 'INVERSION' THEN
        RAISE EXCEPTION 'El archivo plano % no existe o no es de inversiones.', wid_archivo_plano;
    END IF;

    PERFORM fun_update_origen_archivo_plano(wid_archivo_plano, wnom_archivo, wid_empresa, wcta_empresa, wfecha_aplicacion);
    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;

--------------------------------------------------------------------------------------------------------------------------------------
-- FUNCIÓN DE UPDATE DE PAGOS DE NÓMINA
-- Resuelve un pago que quedó PENDIENTE (1) a APROBADO (2) o RECHAZADO (3).
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_update_pagos_nomina (wid_pago_nomina  tab_pagos_nomina.id_pago_nomina%TYPE,
                                                    westado_pago     tab_pagos_nomina.estado_pago%TYPE,
                                                    wid_codigo       tab_pagos_nomina.id_codigo%TYPE) RETURNS BOOLEAN AS
$BODY$
DECLARE wpago           RECORD;
        wid_cronograma  tab_det_archivo_nomina.id_cronograma%TYPE;
BEGIN

    IF wid_pago_nomina IS NULL OR westado_pago IS NULL OR wid_codigo IS NULL THEN
        RAISE EXCEPTION 'Pago, estado y código de respuesta son obligatorios.';
    END IF;

    SELECT p.estado_pago, p.id_banco, p.ano_nomina, p.mes_nomina, p.val_periodo, p.id_empleado, p.fec_pago, p.id_archivo_plano
      INTO wpago
      FROM tab_pagos_nomina p
     WHERE p.id_pago_nomina = wid_pago_nomina;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'El pago de nómina % no existe.', wid_pago_nomina;
    END IF;

    IF wpago.estado_pago <> 1 THEN
        RAISE EXCEPTION 'El pago de nómina % ya fue resuelto (estado %) y no puede modificarse.', wid_pago_nomina,
            CASE wpago.estado_pago WHEN 2 THEN 'APROBADO' ELSE 'RECHAZADO' END;
    END IF;

    IF westado_pago NOT IN (2, 3) THEN
        RAISE EXCEPTION 'El estado % no es válido: debe ser 2 (Aprobado) o 3 (Rechazado).', westado_pago;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM tab_codigos_respuesta_banco
                    WHERE id_codigo   = wid_codigo
                      AND id_banco    = wpago.id_banco
                      AND ind_borrado = FALSE) THEN
        RAISE EXCEPTION 'El código % no existe o está inactivo para el banco %.', wid_codigo, wpago.id_banco;
    END IF;

    UPDATE tab_pagos_nomina
       SET estado_pago = westado_pago,
           id_codigo   = wid_codigo
     WHERE id_pago_nomina = wid_pago_nomina;

    PERFORM fun_aplicar_respuesta_nomina(wpago.ano_nomina, wpago.mes_nomina, wpago.val_periodo,
                                         wpago.id_empleado, westado_pago, wpago.fec_pago);

-- (cxp-nomina 30-nov) Cerrar el cronograma de la nómina si el banco ya respondió todo
    SELECT d.id_cronograma INTO wid_cronograma
      FROM tab_det_archivo_nomina d
     WHERE d.id_archivo_plano = wpago.id_archivo_plano
       AND d.ano_nomina       = wpago.ano_nomina
       AND d.mes_nomina       = wpago.mes_nomina
       AND d.val_periodo      = wpago.val_periodo
       AND d.id_empleado      = wpago.id_empleado;

    IF wid_cronograma IS NOT NULL THEN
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
-- FUNCIÓN DE UPDATE DE PAGOS DE INVERSIONES
-- Resuelve un pago que quedó PENDIENTE (1) a APROBADO (2) o RECHAZADO (3).
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_update_pagos_inversion (wid_pago_inversion  tab_pagos_inversion.id_pago_inversion%TYPE,
                                                       westado_pago        tab_pagos_inversion.estado_pago%TYPE,
                                                       wid_codigo          tab_pagos_inversion.id_codigo%TYPE) RETURNS BOOLEAN AS
$BODY$
DECLARE wpago RECORD;
BEGIN

    IF wid_pago_inversion IS NULL OR westado_pago IS NULL OR wid_codigo IS NULL THEN
        RAISE EXCEPTION 'Pago, estado y código de respuesta son obligatorios.';
    END IF;

    SELECT p.estado_pago, p.id_banco, p.id_proyecto, p.id_inversor, p.id_cuota, p.fec_pago
      INTO wpago
      FROM tab_pagos_inversion p
     WHERE p.id_pago_inversion = wid_pago_inversion;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'El pago de inversión % no existe.', wid_pago_inversion;
    END IF;

    IF wpago.estado_pago <> 1 THEN
        RAISE EXCEPTION 'El pago de inversión % ya fue resuelto (estado %) y no puede modificarse.', wid_pago_inversion,
            CASE wpago.estado_pago WHEN 2 THEN 'APROBADO' ELSE 'RECHAZADO' END;
    END IF;

    IF westado_pago NOT IN (2, 3) THEN
        RAISE EXCEPTION 'El estado % no es válido: debe ser 2 (Aprobado) o 3 (Rechazado).', westado_pago;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM tab_codigos_respuesta_banco
                    WHERE id_codigo   = wid_codigo
                      AND id_banco    = wpago.id_banco
                      AND ind_borrado = FALSE) THEN
        RAISE EXCEPTION 'El código % no existe o está inactivo para el banco %.', wid_codigo, wpago.id_banco;
    END IF;

    UPDATE tab_pagos_inversion
       SET estado_pago = westado_pago,
           id_codigo   = wid_codigo
     WHERE id_pago_inversion = wid_pago_inversion;

    PERFORM fun_aplicar_respuesta_inversion(wpago.id_proyecto, wpago.id_inversor, wpago.id_cuota,
                                            westado_pago, wpago.fec_pago);

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;


--------------------------------------------------------------------------------------------------------------------------------------
-- (04-dic) COMPROBANTES CONTABLES DE TESORERÍA
--   Parámetros › Cuentas PUC:
--     fun_update_cuentas_contab_tescxp       cuenta de un concepto
--     fun_update_cta_empresa_contab_tescxp   cuenta de una cuenta bancaria ('' = usar la general)
--   Pantalla Comprobantes Contables:
--     fun_sincronizar_comprobantes_tescxp    los que Contabilidad devolvió pasan a REVERTIDO
--     fun_enviar_comprobantes_tescxp         envía los pendientes y rechazados (módulo 'tescxp')
--     fun_revertir_comprobante_tescxp        pide a Contabilidad la reversión de uno ENVIADO
-- Clave de advisory lock: 930027 envío.
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_update_cuentas_contab_tescxp(
    wid_concepto    tab_cuentas_contab_tescxp.id_concepto%TYPE,
    wid_cod_puc     tab_cuentas_contab_tescxp.id_cod_puc%TYPE
) RETURNS BOOLEAN AS
$$
BEGIN
    wid_cod_puc := NULLIF(TRIM(wid_cod_puc), '');

    -- Valida (si no sirve, lanza el motivo)
    PERFORM fun_validar_cuenta_contab_tescxp(wid_concepto, wid_cod_puc);

    UPDATE tab_cuentas_contab_tescxp
       SET id_nivel   = (SELECT a.id_nivel FROM tab_puc AS a WHERE a.id_cod_puc = wid_cod_puc AND a.ind_borrado = FALSE),
           id_cod_puc = wid_cod_puc
    WHERE id_concepto = wid_concepto
      AND id_cod_puc IS DISTINCT FROM wid_cod_puc;

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, REGEXP_REPLACE(SQLERRM, '^(ERROR:\s*)+', ''));
END;
$$
LANGUAGE PLPGSQL;

CREATE OR REPLACE FUNCTION fun_update_cta_empresa_contab_tescxp(
    wid_empresa     tab_ctas_empresa_contab_tescxp.id_empresa%TYPE,
    wcta_empresa    tab_ctas_empresa_contab_tescxp.cta_empresa%TYPE,
    wid_cod_puc     tab_ctas_empresa_contab_tescxp.id_cod_puc%TYPE
) RETURNS BOOLEAN AS
$$
BEGIN
    -- NULIDAD Y EXISTENCIA
    IF wid_empresa IS NULL OR wcta_empresa IS NULL THEN
        RAISE EXCEPTION 'Falta la cuenta bancaria de la empresa';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM tab_ctas_empresa AS a
                   WHERE a.id_empresa = wid_empresa AND a.cta_empresa = wcta_empresa) THEN
        RAISE EXCEPTION 'La cuenta bancaria % no existe en Cuentas de la empresa', wcta_empresa;
    END IF;

    wid_cod_puc := NULLIF(TRIM(wid_cod_puc), '');

    -- Vacía: usa la general
    IF wid_cod_puc IS NULL THEN
        DELETE FROM tab_ctas_empresa_contab_tescxp
         WHERE id_empresa = wid_empresa AND cta_empresa = wcta_empresa;
        RETURN TRUE;
    END IF;

    -- Misma regla que la cuenta general BANCO
    PERFORM fun_validar_cuenta_contab_tescxp('BANCO', wid_cod_puc);

    INSERT INTO tab_ctas_empresa_contab_tescxp (id_empresa, cta_empresa, id_nivel, id_cod_puc)
    SELECT wid_empresa, wcta_empresa, b.id_nivel, b.id_cod_puc
      FROM tab_puc AS b
     WHERE b.id_cod_puc = wid_cod_puc AND b.ind_borrado = FALSE
    ON CONFLICT (id_empresa, cta_empresa) DO UPDATE
       SET id_nivel   = EXCLUDED.id_nivel,
           id_cod_puc = EXCLUDED.id_cod_puc
     WHERE tab_ctas_empresa_contab_tescxp.id_cod_puc IS DISTINCT FROM EXCLUDED.id_cod_puc;

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, REGEXP_REPLACE(SQLERRM, '^(ERROR:\s*)+', ''));
END;
$$
LANGUAGE PLPGSQL;


CREATE OR REPLACE FUNCTION fun_sincronizar_comprobantes_tescxp()
RETURNS INTEGER AS
$$
DECLARE
    wwactualizados  INTEGER := 0;
BEGIN
    UPDATE tab_enc_comprobantes_tescxp AS c
       SET ind_estado = 'REVERTIDO',
           txt_motivo = LEFT(COALESCE(NULLIF(TRIM(SUBSTRING(r.val_concepto FROM '\):\s*(.*)$')), ''),
                                      'Revertido en Contabilidad (comprobante ' || r.num_comprobante || ')'), 500)
      FROM tab_enc_comprobantes AS r
     WHERE c.ind_estado            = 'ENVIADO'
       AND r.nom_modulo_origen     = 'tescxp'
       AND r.ind_borrado           = FALSE
       AND r.num_comp_revertido    = c.num_comp_contab
       AND r.id_tipcomp_revertido  = c.id_tipcomprobante;
    GET DIAGNOSTICS wwactualizados = ROW_COUNT;
    RETURN wwactualizados;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, REGEXP_REPLACE(SQLERRM, '^(ERROR:\s*)+', ''));
END;
$$
LANGUAGE PLPGSQL;

CREATE OR REPLACE FUNCTION fun_enviar_comprobantes_tescxp(
    wusuario            tab_enc_comprobantes_tescxp.usuario_envio%TYPE
) RETURNS TABLE (
    num_comprobante     tab_enc_comprobantes_tescxp.num_comprobante%TYPE,
    id_tipcomprobante   tab_enc_comprobantes_tescxp.id_tipcomprobante%TYPE,
    val_doc_origen      tab_enc_comprobantes_tescxp.val_doc_origen%TYPE,
    ind_resultado       VARCHAR,
    txt_mensaje         TEXT,
    num_oficial_contab  tab_enc_comprobantes_tescxp.num_oficial_contab%TYPE
) AS
$$
DECLARE
    wclave_lock         BIGINT := 930027;
    wwcomp              RECORD;
    wwdetalles          JSONB;
    wwrecibe            BOOLEAN;
    wwmsg_periodo       TEXT;
    wwnum_contab        tab_enc_comprobantes_tescxp.num_comp_contab%TYPE;
    wwnum_oficial       tab_enc_comprobantes_tescxp.num_oficial_contab%TYPE;
    wwmotivo            TEXT;
BEGIN
    -- NULIDAD Y EXISTENCIA
    IF wusuario IS NULL OR TRIM(wusuario) = '' THEN
        RAISE EXCEPTION 'Falta el usuario que envía los comprobantes';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM tab_usuarios AS a WHERE a.id_usuario = wusuario) THEN
        RAISE EXCEPTION 'El usuario % no existe', wusuario;
    END IF;

    -- Un solo envío a la vez (doble clic o dos personas al mismo tiempo)
    IF NOT pg_try_advisory_xact_lock(wclave_lock) THEN
        RAISE EXCEPTION 'Ya hay un envío de comprobantes de Tesorería en curso. Espere unos segundos e intente de nuevo.';
    END IF;

    -- Primero, los que Contabilidad ya devolvió por su cuenta
    PERFORM fun_sincronizar_comprobantes_tescxp();

    FOR wwcomp IN
        SELECT b.num_comprobante, b.id_tipcomprobante, b.val_doc_origen, b.fecha_comprobante, b.val_concepto, b.id_area
        FROM tab_enc_comprobantes_tescxp AS b
        WHERE b.ind_estado IN ('PENDIENTE', 'RECHAZADO')
        ORDER BY b.fecha_comprobante, b.id_tipcomprobante, b.num_comprobante
        FOR UPDATE
    LOOP
        num_comprobante    := wwcomp.num_comprobante;
        id_tipcomprobante  := wwcomp.id_tipcomprobante;
        val_doc_origen     := wwcomp.val_doc_origen;
        num_oficial_contab := NULL;
        wwnum_contab       := NULL;
        wwnum_oficial      := NULL;

        -- ¿Contabilidad recibe comprobantes con esa fecha?
        SELECT c.ind_recibe, c.txt_mensaje INTO wwrecibe, wwmsg_periodo
        FROM fun_periodo_recibe_comprobantes(wwcomp.fecha_comprobante) AS c;
        IF NOT COALESCE(wwrecibe, FALSE) THEN
            ind_resultado := 'FUERA_PERIODO';
            txt_mensaje   := RTRIM(COALESCE(NULLIF(TRIM(wwmsg_periodo), ''), 'Contabilidad no recibe comprobantes de esa fecha'), '.')
                             || '. Para enviarlo, pida a Contabilidad que abra el período de esa fecha.';
            RETURN NEXT;
            CONTINUE;
        END IF;

        -- Líneas tal como las espera Contabilidad
        SELECT jsonb_agg(jsonb_build_object(
                   'id_cod_puc',       d.id_cod_puc,
                   'valor_debito',     d.valor_debito,
                   'valor_credito',    d.valor_credito,
                   'descrip_det_comp', d.descrip_det_comp,
                   'id_tercero',       d.id_tercero,
                   'id_area',          d.id_area) ORDER BY d.num_linea)
          INTO wwdetalles
        FROM tab_det_comprobantes_tescxp AS d
        WHERE d.num_comprobante = wwcomp.num_comprobante AND d.id_tipcomprobante = wwcomp.id_tipcomprobante;

        -- Envío: si Contabilidad lo rechaza, solo se deshace este comprobante
        BEGIN
            PERFORM fun_generar_comprobante_modulo('tescxp'::VARCHAR, wwcomp.val_doc_origen::VARCHAR,
                                                   wwcomp.id_tipcomprobante::SMALLINT, wwcomp.fecha_comprobante,
                                                   wwcomp.val_concepto::VARCHAR, wwcomp.id_area::NUMERIC, wwdetalles,
                                                   wusuario::VARCHAR);

            -- Número que asignó Contabilidad (el documento o su reenvío /R<n>)
            SELECT e.num_comprobante, e.num_oficial INTO wwnum_contab, wwnum_oficial
            FROM tab_enc_comprobantes AS e
            WHERE e.nom_modulo_origen = 'tescxp' AND e.ind_borrado = FALSE AND e.num_comp_revertido IS NULL
              AND e.id_tipcomprobante = wwcomp.id_tipcomprobante
              AND (e.val_doc_origen = wwcomp.val_doc_origen OR e.val_doc_origen LIKE wwcomp.val_doc_origen || '/R%')
            ORDER BY e.fec_crea DESC, e.num_comprobante DESC
            LIMIT 1;
            IF wwnum_contab IS NULL THEN
                RAISE EXCEPTION 'Contabilidad no devolvió el número del comprobante';
            END IF;

            UPDATE tab_enc_comprobantes_tescxp
               SET ind_estado         = 'ENVIADO',
                   txt_motivo         = '',
                   num_comp_contab    = wwnum_contab,
                   num_oficial_contab = wwnum_oficial,
                   fec_envio          = CURRENT_TIMESTAMP,
                   usuario_envio      = wusuario
             WHERE tab_enc_comprobantes_tescxp.num_comprobante   = wwcomp.num_comprobante
               AND tab_enc_comprobantes_tescxp.id_tipcomprobante = wwcomp.id_tipcomprobante;

            ind_resultado      := 'ENVIADO';
            txt_mensaje        := 'Contabilidad lo recibió con el número oficial ' || COALESCE(wwnum_oficial::TEXT, '');
            num_oficial_contab := wwnum_oficial;
        EXCEPTION
            WHEN OTHERS THEN
                wwmotivo := LEFT(COALESCE(NULLIF(TRIM(REGEXP_REPLACE(SQLERRM, '^(ERROR:\s*)+', '')), ''),
                                          'Contabilidad rechazó el comprobante'), 500);
                IF LENGTH(wwmotivo) < 5 THEN
                    wwmotivo := 'Rechazado: ' || wwmotivo;
                END IF;
                UPDATE tab_enc_comprobantes_tescxp
                   SET ind_estado = 'RECHAZADO',
                       txt_motivo = wwmotivo
                 WHERE tab_enc_comprobantes_tescxp.num_comprobante   = wwcomp.num_comprobante
                   AND tab_enc_comprobantes_tescxp.id_tipcomprobante = wwcomp.id_tipcomprobante;
                ind_resultado := 'RECHAZADO';
                txt_mensaje   := wwmotivo;
        END;
        RETURN NEXT;
    END LOOP;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, REGEXP_REPLACE(SQLERRM, '^(ERROR:\s*)+', ''));
END;
$$
LANGUAGE PLPGSQL;

CREATE OR REPLACE FUNCTION fun_revertir_comprobante_tescxp(
    wnum_comprobante    tab_enc_comprobantes_tescxp.num_comprobante%TYPE,
    wid_tipcomprobante  tab_enc_comprobantes_tescxp.id_tipcomprobante%TYPE,
    wtxt_motivo         tab_enc_comprobantes_tescxp.txt_motivo%TYPE,
    wusuario            tab_enc_comprobantes_tescxp.usuario_envio%TYPE
) RETURNS BOOLEAN AS
$$
DECLARE
    wwind_estado    tab_enc_comprobantes_tescxp.ind_estado%TYPE;
    wwdoc_origen    tab_enc_comprobantes_tescxp.val_doc_origen%TYPE;
BEGIN
    -- NULIDAD Y FORMATO
    IF wnum_comprobante IS NULL OR wid_tipcomprobante IS NULL THEN
        RAISE EXCEPTION 'Falta el número o el tipo del comprobante';
    END IF;
    IF wtxt_motivo IS NULL OR LENGTH(TRIM(wtxt_motivo)) < 5 THEN
        RAISE EXCEPTION 'Escriba el motivo de la reversión (mínimo 5 caracteres)';
    END IF;
    IF wusuario IS NULL OR NOT EXISTS (SELECT 1 FROM tab_usuarios AS a WHERE a.id_usuario = wusuario) THEN
        RAISE EXCEPTION 'Falta el usuario que pide la reversión';
    END IF;

    -- Si Contabilidad ya lo devolvió por su cuenta, aquí queda REVERTIDO (y no se pide otra vez)
    PERFORM fun_sincronizar_comprobantes_tescxp();

    -- EXISTENCIA Y ESTADO
    SELECT b.ind_estado, b.val_doc_origen INTO wwind_estado, wwdoc_origen
    FROM tab_enc_comprobantes_tescxp AS b
    WHERE b.num_comprobante = wnum_comprobante AND b.id_tipcomprobante = wid_tipcomprobante
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'El comprobante % de tipo % no existe', wnum_comprobante, wid_tipcomprobante;
    END IF;
    IF wwind_estado = 'REVERTIDO' THEN
        RAISE EXCEPTION 'El comprobante % ya está revertido en Contabilidad: genérelo de nuevo si hace falta', wwdoc_origen;
    END IF;
    IF wwind_estado <> 'ENVIADO' THEN
        RAISE EXCEPTION 'Solo se revierte un comprobante ENVIADO (el % está %): si no se ha enviado, anúlelo',
                        wwdoc_origen, LOWER(wwind_estado);
    END IF;

    -- OPERACIÓN: Contabilidad crea la reversión espejo (si falla, nada cambia aquí)
    PERFORM fun_revertir_comprobante_modulo('tescxp'::VARCHAR, wwdoc_origen::VARCHAR, NULL::DATE,
                                            LEFT('Reversión desde Tesorería: ' || TRIM(wtxt_motivo), 200)::VARCHAR,
                                            wusuario::VARCHAR);

    UPDATE tab_enc_comprobantes_tescxp
       SET ind_estado = 'REVERTIDO',
           txt_motivo = LEFT(TRIM(wtxt_motivo), 500)
     WHERE num_comprobante = wnum_comprobante AND id_tipcomprobante = wid_tipcomprobante;

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, REGEXP_REPLACE(SQLERRM, '^(ERROR:\s*)+', ''));
END;
$$
LANGUAGE PLPGSQL;


--------------------------------------------------------------------------------------------------------------------------------------
-- (09-dic) PARÁMETRO: ¿SE PUEDEN ELEGIR A MANO LAS NOTAS CRÉDITO AL PROGRAMAR?
-- TRUE: el usuario puede cambiar la sugerencia automática / FALSE: solo automático.
--------------------------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_update_nc_manual_tescxp (wid_empresa     tab_pmtros_tescxp.id_empresa%TYPE,
                                                        wind_nc_manual  tab_pmtros_tescxp.ind_nc_manual%TYPE) RETURNS BOOLEAN AS
$BODY$
BEGIN
    IF wid_empresa IS NULL THEN
        RAISE EXCEPTION 'El ID de la empresa no puede ser nulo.';
    END IF;
    IF wind_nc_manual IS NULL THEN
        RAISE EXCEPTION 'Indique si se pueden elegir a mano las notas crédito.';
    END IF;

    UPDATE tab_pmtros_tescxp
    SET    ind_nc_manual = wind_nc_manual
    WHERE  id_empresa    = wid_empresa
      AND  ind_borrado   = FALSE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'No existen parámetros de Tesorería para la empresa %.', wid_empresa;
    END IF;

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, SQLERRM);
END;
$BODY$
LANGUAGE PLPGSQL;