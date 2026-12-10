-- =============================================================================
-- MIGRACIÓN — TESORERÍA: NOTAS CRÉDITO EN EL CRONOGRAMA DE PAGOS v1.0 (2026-12-09)
-- Archivo: tescxp/scripts/scripts_auxiliares/migracion_notas_credito_tescxp_v1.0.sql
--
-- Requiere: compro/scripts/migracion_notas_credito_compro_v1.0.sql (ejecutarla antes).
-- Se puede ejecutar varias veces.
--   1. Columnas nuevas: tab_det_cronopagos.val_nota_credito y tab_pmtros_tescxp.ind_nc_manual
--   2. Funciones nuevas y las que cambian (las mismas de fun_inserts / fun_updates /
--      fun_deletes_tescxp.sql, que ya traen estos cambios)
--   3. Resumen
-- Sin DROP TABLE.
-- =============================================================================
BEGIN;

DO $$
BEGIN
    IF to_regproc('fun_aplicar_nc_compro') IS NULL THEN
        RAISE EXCEPTION 'Falta la migración de Compras (migracion_notas_credito_compro_v1.0.sql): ejecútela primero.';
    END IF;
END;
$$;

-- 1. COLUMNAS
ALTER TABLE tab_det_cronopagos ADD COLUMN IF NOT EXISTS val_nota_credito DECIMAL(10,0) NOT NULL DEFAULT 0;
ALTER TABLE tab_det_cronopagos DROP CONSTRAINT IF EXISTS det_crono_nota_credito;
ALTER TABLE tab_det_cronopagos ADD CONSTRAINT det_crono_nota_credito CHECK (val_nota_credito >= 0 AND val_nota_credito <= 9999999999);
ALTER TABLE tab_pmtros_tescxp  ADD COLUMN IF NOT EXISTS ind_nc_manual BOOLEAN NOT NULL DEFAULT TRUE;

-- 2. FUNCIONES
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

-- 3. RESUMEN
SELECT 'Columnas nuevas (2 de 2)' AS dato,
       ((SELECT COUNT(*) FROM information_schema.columns WHERE table_name = 'tab_det_cronopagos' AND column_name = 'val_nota_credito')
      + (SELECT COUNT(*) FROM information_schema.columns WHERE table_name = 'tab_pmtros_tescxp'  AND column_name = 'ind_nc_manual'))::TEXT || ' de 2' AS valor
UNION ALL
SELECT 'Funciones nuevas (3 de 3)', COUNT(*)::TEXT || ' de 3' FROM pg_proc
 WHERE proname IN ('fun_aplicar_nc_cuota_tescxp','fun_cambiar_nc_cronograma','fun_update_nc_manual_tescxp')
UNION ALL
SELECT 'fun_insert_det_cronopagos (debe ser 1)', COUNT(*)::TEXT FROM pg_proc WHERE proname = 'fun_insert_det_cronopagos';

COMMIT;
