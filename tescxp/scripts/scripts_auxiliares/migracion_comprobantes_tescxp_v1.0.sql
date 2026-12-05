-- =============================================================================
-- MIGRACIÓN · COMPROBANTES CONTABLES DE TESORERÍA (tescxp) · v1.0 · 04-dic-2026
-- Archivo: tescxp/scripts/migracion_comprobantes_tescxp_v1.0.sql
--
-- Paso 7 de la guía «Comprobantes contables de cada módulo» (C10): todo en UNA
-- transacción. Si algo falla, no queda nada a medias.
--
--   1. Verificación previa: funciones de Contabilidad, tipos de comprobante 3 y
--      26, tablas de Tesorería, funciones del núcleo y menús de Tesorería.
--   2. Lo mismo que traen tescxp_db.sql, triggers_tescxp.sql, fun_inserts y fun_updates (sección «04-dic»), más el menú.
--   3. Resumen.
--
-- Sin DROP TABLE (solo DROP TRIGGER / DROP INDEX IF EXISTS para recrearlos). Todo
-- con IF NOT EXISTS / CREATE OR REPLACE / ON CONFLICT: se puede correr dos veces.
--
-- SOLO PARA UNA BASE QUE YA TIENE TESORERÍA (por ejemplo el servidor actual).
-- En una base NUEVA no se usa: todo está en tescxp_db.sql, triggers_tescxp.sql,
-- fun_inserts_tescxp.sql y fun_updates_tescxp.sql (+ comprobantes/07 para el menú).
--
-- CÓMO CORRERLO (primero la migración, DESPUÉS los PHP):
--   psql -h localhost -U postgres -d db_adsoerp -v ON_ERROR_STOP=1 -f migracion_comprobantes_tescxp_v1.0.sql
-- En una base LOCAL sin las cuentas del PUC, corra antes comprobantes/00_cuentas_puc_tescxp.sql.
-- =============================================================================
\set ON_ERROR_STOP 1
BEGIN;
SET LOCAL client_min_messages = warning;

-- #####################################################################
-- 1. VERIFICACIÓN PREVIA (no cambia nada; si falta algo, se detiene)
-- #####################################################################
DO $$
DECLARE
    wfaltan     TEXT := '';
    wnom        TEXT;
BEGIN
    -- Contabilidad
    IF NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.proname = 'fun_generar_comprobante_modulo') THEN  wfaltan := wfaltan || E'\n - fun_generar_comprobante_modulo (Contabilidad)'; END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.proname = 'fun_revertir_comprobante_modulo') THEN wfaltan := wfaltan || E'\n - fun_revertir_comprobante_modulo (Contabilidad)'; END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.proname = 'fun_periodo_recibe_comprobantes') THEN wfaltan := wfaltan || E'\n - fun_periodo_recibe_comprobantes (Contabilidad)'; END IF;
    IF to_regclass('tab_puc') IS NULL THEN                         wfaltan := wfaltan || E'\n - tab_puc (Contabilidad)'; END IF;
    IF to_regclass('tab_enc_comprobantes') IS NULL
       OR NOT EXISTS (SELECT 1 FROM information_schema.columns c
                       WHERE c.table_name = 'tab_enc_comprobantes' AND c.column_name IN ('nom_modulo_origen'))
       OR NOT EXISTS (SELECT 1 FROM information_schema.columns c
                       WHERE c.table_name = 'tab_enc_comprobantes' AND c.column_name IN ('num_comp_revertido')) THEN
        wfaltan := wfaltan || E'\n - tab_enc_comprobantes con nom_modulo_origen y num_comp_revertido (Contabilidad v3)';
    END IF;
    IF to_regclass('tab_tip_comprobantes') IS NULL THEN
        wfaltan := wfaltan || E'\n - tab_tip_comprobantes (Contabilidad)';
    ELSE
        IF NOT EXISTS (SELECT 1 FROM tab_tip_comprobantes t WHERE t.id_tipcomprobante = 3 AND t.ind_borrado = FALSE) THEN
            wfaltan := wfaltan || E'\n - tipo de comprobante 3 (Comprobante de egreso)';
        END IF;
        IF NOT EXISTS (SELECT 1 FROM tab_tip_comprobantes t WHERE t.id_tipcomprobante = 26 AND t.ind_borrado = FALSE) THEN
            wfaltan := wfaltan || E'\n - tipo de comprobante 26 (Pago de nómina)';
        END IF;
    END IF;
    -- Tesorería
    IF to_regclass('tab_enc_archivo_plano') IS NULL OR to_regclass('tab_ctas_empresa') IS NULL THEN
        wfaltan := wfaltan || E'\n - tablas de Tesorería (tab_enc_archivo_plano, tab_ctas_empresa)';
    END IF;
    IF to_regclass('tab_pagos_cxp') IS NULL OR to_regclass('tab_pagos_nomina') IS NULL OR to_regclass('tab_pagos_inversion') IS NULL
       OR to_regclass('tab_det_archivo_inversion') IS NULL OR to_regclass('tab_cuotas_inversion') IS NULL THEN
        wfaltan := wfaltan || E'\n - tablas de pagos de Tesorería (tab_pagos_cxp, tab_pagos_nomina, tab_pagos_inversion, tab_det_archivo_inversion, tab_cuotas_inversion)';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.proname = 'fun_usuario_erp') OR NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.proname = 'fun_id_modulo_tesoreria') THEN
        wfaltan := wfaltan || E'\n - fun_usuario_erp / fun_id_modulo_tesoreria (corra antes fun_inserts_tescxp.sql)';
    END IF;
    -- Núcleo
    IF NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.proname = 'fun_mensaje_error') OR NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.proname = 'fun_audit_trail') THEN
        wfaltan := wfaltan || E'\n - fun_mensaje_error / fun_audit_trail (núcleo)';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.proname = 'fun_insert_menu') OR NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.proname = 'fun_insert_menu_usuario') THEN
        wfaltan := wfaltan || E'\n - fun_insert_menu / fun_insert_menu_usuario (núcleo)';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM tab_menus m WHERE m.nom_programa LIKE '%modules/tescxp/%') THEN
        wfaltan := wfaltan || E'\n - menús de Tesorería (ninguna opción apunta a modules/tescxp/)';
    END IF;

    IF wfaltan <> '' THEN
        RAISE EXCEPTION 'No se puede instalar: falta%', wfaltan;
    END IF;

    -- Aviso (no detiene): el nombre de los tipos debería ser el esperado
    SELECT t.nom_tipcomprobante INTO wnom FROM tab_tip_comprobantes t WHERE t.id_tipcomprobante = 3;
    IF wnom NOT ILIKE '%egreso%' THEN
        RAISE WARNING 'El tipo 3 se llama «%» (se esperaba «Comprobante de egreso»). Confírmelo con Contabilidad.', wnom;
    END IF;
    SELECT t.nom_tipcomprobante INTO wnom FROM tab_tip_comprobantes t WHERE t.id_tipcomprobante = 26;
    IF wnom NOT ILIKE '%pago de n%' THEN
        RAISE WARNING 'El tipo 26 se llama «%» (se esperaba «Pago de nómina»). Confírmelo con Contabilidad.', wnom;
    END IF;
END;
$$;

-- #####################################################################
-- 2. CUENTAS POR CONCEPTO, POR CUENTA BANCARIA Y TIPOS DE PAGO (paso 1)
--    (igual que en los archivos del módulo: tescxp_db, triggers, fun_inserts, fun_updates)
-- #####################################################################
-- =============================================================================
-- TESORERÍA — CUENTAS CONTABLES DE LOS COMPROBANTES DE PAGO        (2026-12-04)
--
-- Paso 1 de la guía «Comprobantes contables de cada módulo» (C1). Guarda qué
-- cuenta del PUC usa Tesorería en cada concepto del comprobante que se genera
-- cuando el banco APRUEBA un pago (respuesta del banco en Historial de pagos):
--
--   BANCO        Bancos (cuenta general): sale el dinero          naturaleza débito  · 111005
--   PROVEEDOR    Proveedores por pagar (con el NIT)               naturaleza crédito · 220505
--   NOMINA       Salarios por pagar (con el documento)            naturaleza crédito · 250505
--   INV_CAPITAL  Capital que se le devuelve al inversor           naturaleza crédito · 219505
--   INV_INTERES  Intereses del inversor (gasto o por pagar)       débito 5305 / crédito 2335 · 530520
--   INV_RETEFTE  Retención en la fuente sobre los intereses       naturaleza crédito · 236535
--
-- Además:
--   tab_ctas_empresa_contab_tescxp  cuenta del PUC de CADA cuenta bancaria de la
--                                   empresa (opcional; sin fila usa BANCO). Así la
--                                   conciliación bancaria de Contabilidad, que es
--                                   por cuenta del PUC, cuadra cuenta por cuenta.
--   tab_tipos_pago_contab_tescxp    qué pagos contabiliza Tesorería y con qué tipo
--                                   de comprobante: proveedores (3 Comprobante de
--                                   egreso), nómina (26 Pago de nómina) e inversores
--                                   (3). Cada uno se puede apagar si otro módulo
--                                   ya registra ese pago.
--
-- * Sin DROP TABLE: CREATE ... IF NOT EXISTS / ON CONFLICT. Se puede correr varias veces.
-- * Requiere Contabilidad (tab_puc, tab_tip_comprobantes), el script general
--   (fun_audit_trail) y Tesorería (tab_ctas_empresa).
-- * Las cuentas sugeridas se ponen SOLO si existen en el PUC y se pueden usar
--   (activas, sin borrar y sin subcuentas). Las demás quedan vacías y se eligen en
--   Parámetros de Tesorería › Cuentas PUC. No se toca una cuenta ya elegida.
-- * PROVEEDOR sugiere la misma cuenta que Compras configuró para PROVEEDOR (si
--   existe tab_cuentas_contab_compras): Compras la acredita y Tesorería la debita.
-- =============================================================================
DO $$
BEGIN
    IF to_regclass('tab_puc') IS NULL OR to_regclass('tab_tip_comprobantes') IS NULL THEN
        RAISE EXCEPTION 'Falta el módulo de Contabilidad (tab_puc / tab_tip_comprobantes). Instálelo primero.';
    END IF;
    IF to_regclass('tab_ctas_empresa') IS NULL OR to_regclass('tab_enc_archivo_plano') IS NULL THEN
        RAISE EXCEPTION 'Faltan las tablas de Tesorería (tab_ctas_empresa / tab_enc_archivo_plano).';
    END IF;
END $$;

-- -----------------------------------------------------------------------------
-- 1. CUENTA POR CONCEPTO
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS tab_cuentas_contab_tescxp
(
    id_concepto         VARCHAR(12)     NOT NULL,                                                       -- Concepto del comprobante (regla: chk_concepto_contab_tescxp)
    nom_concepto        VARCHAR(60)     NOT NULL CHECK(LENGTH(TRIM(nom_concepto)) >= 3),                -- Nombre que se muestra en Parámetros
    val_orden           DECIMAL(2,0)    NOT NULL CHECK(val_orden >= 1 AND val_orden <= 99),             -- Orden en pantalla
    ind_natura          BOOLEAN         NOT NULL,                                                       -- Naturaleza esperada de la cuenta: TRUE = débito / FALSE = crédito
    id_nivel            DECIMAL(1,0)    NULL,                                                           -- Nivel de la cuenta en el PUC (parte de su llave)
    id_cod_puc          VARCHAR(20)     NULL,                                                           -- Cuenta del PUC (NULL = sin configurar)
    PRIMARY KEY(id_concepto),
    CONSTRAINT chk_concepto_contab_tescxp CHECK(id_concepto IN ('BANCO','PROVEEDOR','NOMINA','INV_CAPITAL','INV_INTERES','INV_RETEFTE')),
    CONSTRAINT chk_cuenta_completa_tescxp CHECK((id_nivel IS NULL) = (id_cod_puc IS NULL)),
    CONSTRAINT fk_cuenta_contab_tescxp FOREIGN KEY(id_nivel, id_cod_puc) REFERENCES tab_puc(id_nivel, id_cod_puc)
);

CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_cuentas_contab_tescxp
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();

-- Las 6 filas. La cuenta sugerida solo si ya se puede usar; si la fila existe, solo se
-- actualizan nombre, orden y naturaleza (la cuenta elegida se respeta).
DO $$
DECLARE
    wwcta_compras   VARCHAR(20);
BEGIN
    -- La cuenta de proveedores que ya usa Compras (si Compras está instalado y la configuró)
    IF to_regclass('tab_cuentas_contab_compras') IS NOT NULL THEN
        EXECUTE 'SELECT a.id_cod_puc FROM tab_cuentas_contab_compras AS a WHERE a.id_concepto = ''PROVEEDOR'''
           INTO wwcta_compras;
    END IF;

    INSERT INTO tab_cuentas_contab_tescxp (id_concepto, nom_concepto, val_orden, ind_natura, id_nivel, id_cod_puc)
    SELECT a.id_concepto, a.nom_concepto, a.val_orden, a.ind_natura, b.id_nivel, b.id_cod_puc
    FROM (VALUES ('BANCO',       'Bancos (cuenta general)',                 1, TRUE,  '111005'),
                 ('PROVEEDOR',   'Proveedores por pagar',                   2, FALSE, COALESCE(wwcta_compras, '220505')),
                 ('NOMINA',      'Salarios por pagar',                      3, FALSE, '250505'),
                 ('INV_CAPITAL', 'Capital por devolver a inversores',       4, FALSE, '219505'),
                 ('INV_INTERES', 'Intereses de los inversores',             5, TRUE,  '530520'),
                 ('INV_RETEFTE', 'Retención en la fuente de los intereses', 6, FALSE, '236535'))
         AS a(id_concepto, nom_concepto, val_orden, ind_natura, cod_sugerido)
    LEFT JOIN tab_puc AS b ON b.id_cod_puc = a.cod_sugerido AND b.ind_estado = TRUE AND b.ind_borrado = FALSE
                          AND NOT EXISTS (SELECT 1 FROM tab_puc AS c WHERE c.cod_superior = b.id_cod_puc AND c.ind_borrado = FALSE)
    ON CONFLICT (id_concepto) DO UPDATE
       SET nom_concepto = EXCLUDED.nom_concepto,
           val_orden    = EXCLUDED.val_orden,
           ind_natura   = EXCLUDED.ind_natura;
END $$;

-- -----------------------------------------------------------------------------
-- 2. CUENTA DEL PUC DE CADA CUENTA BANCARIA DE LA EMPRESA (opcional)
--    Sin fila: se usa la cuenta general BANCO.
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS tab_ctas_empresa_contab_tescxp
(
    id_empresa          VARCHAR(10)     NOT NULL,                                                       -- Empresa (tab_ctas_empresa)
    cta_empresa         VARCHAR(16)     NOT NULL,                                                       -- Cuenta bancaria de la empresa
    id_nivel            DECIMAL(1,0)    NOT NULL,                                                       -- Nivel de la cuenta en el PUC
    id_cod_puc          VARCHAR(20)     NOT NULL,                                                       -- Cuenta del PUC (clase 11) de esa cuenta bancaria
    PRIMARY KEY(id_empresa, cta_empresa),
    CONSTRAINT fk_cta_empresa_contab_tescxp FOREIGN KEY(id_empresa, cta_empresa) REFERENCES tab_ctas_empresa(id_empresa, cta_empresa),
    CONSTRAINT fk_cta_empresa_puc_tescxp    FOREIGN KEY(id_nivel, id_cod_puc)     REFERENCES tab_puc(id_nivel, id_cod_puc)
);

CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_ctas_empresa_contab_tescxp
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();

-- -----------------------------------------------------------------------------
-- 3. QUÉ PAGOS CONTABILIZA TESORERÍA Y CON QUÉ TIPO
--    El tipo es fijo (lo valida la regla): Contabilidad lo debe tener en
--    fun_uso_tipo_comprobante para no dejarlo borrar ni desactivar.
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS tab_tipos_pago_contab_tescxp
(
    tip_pago            CHAR(3)         NOT NULL,                                                       -- CXP proveedores · NOM nómina · INV inversores
    nom_tipo            VARCHAR(40)     NOT NULL CHECK(LENGTH(TRIM(nom_tipo)) >= 3),                    -- Nombre en pantalla
    val_orden           DECIMAL(1,0)    NOT NULL,                                                       -- Orden en pantalla
    id_tipcomprobante   SMALLINT        NOT NULL,                                                       -- Tipo de comprobante de Contabilidad
    ind_genera          BOOLEAN         NOT NULL DEFAULT TRUE,                                          -- TRUE: Tesorería genera el comprobante al aprobarse el pago
    PRIMARY KEY(tip_pago),
    CONSTRAINT chk_tip_pago_contab_tescxp CHECK(tip_pago IN ('CXP', 'NOM', 'INV')),
    CONSTRAINT chk_tipo_comp_pago_tescxp  CHECK((tip_pago = 'NOM' AND id_tipcomprobante = 26) OR
                                                (tip_pago IN ('CXP', 'INV') AND id_tipcomprobante = 3))
    -- Sin llave foránea a tab_tip_comprobantes (igual que en tescxp_db.sql): la llave está
    -- en tab_enc_comprobantes_tescxp.
);
-- Bases donde ya se instaló la versión con llave foránea: se quita
ALTER TABLE tab_tipos_pago_contab_tescxp DROP CONSTRAINT IF EXISTS fk_tipo_comp_pago_tescxp;

CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_tipos_pago_contab_tescxp
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();

-- Si la fila ya existe se respeta si está encendida o apagada
INSERT INTO tab_tipos_pago_contab_tescxp (tip_pago, nom_tipo, val_orden, id_tipcomprobante, ind_genera)
VALUES ('CXP', 'Pagos a proveedores', 1, 3,  TRUE),
       ('NOM', 'Pagos de nómina',     2, 26, TRUE),
       ('INV', 'Pagos a inversores',  3, 3,  TRUE)
ON CONFLICT (tip_pago) DO UPDATE
   SET nom_tipo  = EXCLUDED.nom_tipo,
       val_orden = EXCLUDED.val_orden;

-- Verificación
SELECT a.val_orden, a.nom_concepto, COALESCE(a.id_cod_puc, '(sin configurar)') AS cuenta
FROM tab_cuentas_contab_tescxp AS a
ORDER BY a.val_orden;

-- #####################################################################
-- 3. FUNCIONES DE LAS CUENTAS (paso 1)
--    (igual que en los archivos del módulo: tescxp_db, triggers, fun_inserts, fun_updates)
-- #####################################################################
-- =============================================================================
-- TESORERÍA — FUNCIONES DE LAS CUENTAS CONTABLES DEL COMPROBANTE   (2026-12-04)
-- Requiere: lo anterior de esta migración
--
--   fun_validar_cuenta_contab_tescxp(concepto, cuenta)       → nombre de la cuenta
--       Revisa que la cuenta sirva para el concepto. Sin bloque EXCEPTION (la
--       llaman las demás, que ya limpian el mensaje).
--   fun_update_cuentas_contab_tescxp(concepto, cuenta)       → TRUE
--       Guarda la cuenta de un concepto (Parámetros › Cuentas PUC).
--   fun_cuenta_contab_tescxp(concepto)                       → código de la cuenta
--       La cuenta configurada, revisada otra vez (la usa el generador).
--   fun_list_cuentas_contab_tescxp()                         → concepto, cuenta, nombre
--       Las cuentas que se pueden elegir en cada concepto (MISMAS reglas).
--   fun_update_cta_empresa_contab_tescxp(empresa, cta, cuenta) → TRUE
--       Cuenta del PUC de una cuenta bancaria de la empresa (vacía = usar BANCO).
--   fun_cuenta_banco_tescxp(empresa, cta)                    → código de la cuenta
--       La de esa cuenta bancaria o, si no tiene, la general BANCO.
--   fun_update_tipo_pago_contab_tescxp(tipo, genera)         → TRUE
--       Enciende o apaga la generación de comprobantes de un tipo de pago.
--
-- Una cuenta sirve si: existe en el PUC, está activa y sin borrar, no tiene
-- subcuentas (es auxiliar, igual que lo exige Contabilidad), no es un marcador de
-- rango («… 220501 A 220598», «… FIN RANGO»), tiene la naturaleza del concepto y
-- es del grupo que corresponde:
--   BANCO        débito  · 1110 bancos o 1120 cuentas de ahorro; sin exigir tercero
--   PROVEEDOR    crédito · clase 2 y pide tercero (va con el NIT del proveedor)
--   NOMINA       crédito · grupo 25 (obligaciones laborales)
--   INV_CAPITAL  crédito · 21 obligaciones financieras, 2355 deudas con socios o 2380 acreedores varios
--   INV_INTERES  débito 5305 (gasto financiero)  o  crédito 2335 (si Financiación ya lo causó)
--   INV_RETEFTE  crédito · 2365 (retención en la fuente)
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. fun_validar_cuenta_contab_tescxp
-- -----------------------------------------------------------------------------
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

-- -----------------------------------------------------------------------------
-- 2. fun_update_cuentas_contab_tescxp
-- -----------------------------------------------------------------------------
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

-- -----------------------------------------------------------------------------
-- 3. fun_cuenta_contab_tescxp
-- -----------------------------------------------------------------------------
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

-- -----------------------------------------------------------------------------
-- 4. fun_list_cuentas_contab_tescxp
--    Las cuentas del PUC que se pueden elegir en cada concepto. Aplica las MISMAS
--    reglas que fun_validar_cuenta_contab_tescxp (si se cambia una allá, se cambia
--    aquí). Al guardar manda siempre la validación.
-- -----------------------------------------------------------------------------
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

-- -----------------------------------------------------------------------------
-- 5. fun_update_cta_empresa_contab_tescxp
--    Cuenta del PUC de una cuenta bancaria de la empresa. Vacía = quitarla
--    (esa cuenta bancaria vuelve a usar la general BANCO).
-- -----------------------------------------------------------------------------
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

-- -----------------------------------------------------------------------------
-- 6. fun_cuenta_banco_tescxp
--    La cuenta del PUC de la cuenta bancaria de la que salió el dinero; si no
--    tiene una propia, la general BANCO. Se revisa otra vez (pudo inactivarse).
-- -----------------------------------------------------------------------------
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

-- -----------------------------------------------------------------------------
-- 7. fun_update_tipo_pago_contab_tescxp
--    Enciende o apaga la generación de comprobantes de un tipo de pago. Apagar
--    no borra nada: los pagos que se aprueben desde ese momento no generan
--    comprobante (lo registra otro módulo).
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_update_tipo_pago_contab_tescxp(
    wtip_pago       tab_tipos_pago_contab_tescxp.tip_pago%TYPE,
    wind_genera     tab_tipos_pago_contab_tescxp.ind_genera%TYPE
) RETURNS BOOLEAN AS
$$
BEGIN
    IF wtip_pago IS NULL OR wind_genera IS NULL THEN
        RAISE EXCEPTION 'Faltan el tipo de pago o si genera comprobante';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM tab_tipos_pago_contab_tescxp AS a WHERE a.tip_pago = wtip_pago) THEN
        RAISE EXCEPTION 'El tipo de pago % no existe', wtip_pago;
    END IF;

    UPDATE tab_tipos_pago_contab_tescxp
       SET ind_genera = wind_genera
     WHERE tip_pago = wtip_pago
       AND ind_genera IS DISTINCT FROM wind_genera;

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE EXCEPTION '%', fun_mensaje_error(SQLSTATE, REGEXP_REPLACE(SQLERRM, '^(ERROR:\s*)+', ''));
END;
$$
LANGUAGE PLPGSQL;

-- #####################################################################
-- 4. TABLAS DE COMPROBANTES Y COLA DE PAGOS (paso 2)
--    (igual que en los archivos del módulo: tescxp_db, triggers, fun_inserts, fun_updates)
-- #####################################################################
-- =============================================================================
-- TESORERÍA — COMPROBANTES CONTABLES PROPIOS DEL MÓDULO             (2026-12-04)
--
-- Paso 2 de la guía (C4). El «cuaderno» de comprobantes de Tesorería:
--
--   tab_pagos_contab_tescxp       qué pago aprobado por el banco va en qué lote.
--                                 Un LOTE = los pagos de un mismo archivo plano que
--                                 el banco aprobó en una misma importación de la
--                                 respuesta (Historial de pagos). Cada lote es UN
--                                 comprobante («PAG-<archivo>-<lote>»).
--   tab_enc_comprobantes_tescxp   encabezado (un comprobante por lote)
--   tab_det_comprobantes_tescxp   líneas (débito o crédito, cuenta, tercero, área)
--
-- Tipos (catálogo de Contabilidad):
--    3 Comprobante de egreso   pagos a proveedores (CXP) y a inversores (INV)
--   26 Pago de nómina          pagos de nómina (NOM)
--
-- Estados:  PENDIENTE  → ENVIADO | RECHAZADO
--           RECHAZADO  → ENVIADO (reenvío)
--           ENVIADO    → REVERTIDO
--           No se anulan. REVERTIDO es final (se puede generar uno nuevo del mismo lote).
--
-- * Sin DROP TABLE: CREATE ... IF NOT EXISTS. Se puede ejecutar varias veces.
-- * Requiere: Contabilidad (tab_puc, tab_tip_comprobantes), el script general
--   (tab_terceros, tab_areas, tab_usuarios, fun_audit_trail) y Tesorería
--   (tab_enc_archivo_plano, tab_pagos_cxp, tab_pagos_nomina, tab_pagos_inversion).
-- =============================================================================
DO $$
BEGIN
    IF to_regclass('tab_puc') IS NULL OR to_regclass('tab_tip_comprobantes') IS NULL THEN
        RAISE EXCEPTION 'Falta el módulo de Contabilidad (tab_puc / tab_tip_comprobantes). Instálelo primero.';
    END IF;
    IF to_regclass('tab_pagos_cxp') IS NULL OR to_regclass('tab_pagos_nomina') IS NULL OR to_regclass('tab_pagos_inversion') IS NULL THEN
        RAISE EXCEPTION 'Faltan las tablas de pagos de Tesorería (tab_pagos_cxp / tab_pagos_nomina / tab_pagos_inversion).';
    END IF;
END $$;

-- -----------------------------------------------------------------------------
-- 1. PAGOS QUE VAN A CONTABILIDAD (cola y lote)
--    La llena un trigger cuando un pago queda APROBADO (estado 2). Al final de esa
--    transacción se le asigna su lote y se genera el comprobante (num_lote deja de
--    ser NULL). No se borra ni se cambia después.
--    id_pago es el de tab_pagos_cxp (CXP), tab_pagos_nomina (NOM) o
--    tab_pagos_inversion (INV).
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS tab_pagos_contab_tescxp
(
    tip_pago            CHAR(3)         NOT NULL CHECK(tip_pago IN ('CXP', 'NOM', 'INV')),                     -- Tabla de pagos de origen
    id_pago             DECIMAL(10,0)   NOT NULL CHECK(id_pago > 0),                                           -- Pago aprobado
    id_archivo_plano    DECIMAL(10,0)   NOT NULL,                                                              -- Archivo plano del pago
    num_lote            DECIMAL(3,0)    NULL CHECK(num_lote IS NULL OR num_lote > 0),                          -- Lote (NULL solo dentro de la transacción que lo aprobó)
    fec_registro        TIMESTAMPTZ     NOT NULL DEFAULT CURRENT_TIMESTAMP,                                    -- Cuándo se aprobó
    PRIMARY KEY(tip_pago, id_pago),
    FOREIGN KEY(id_archivo_plano) REFERENCES tab_enc_archivo_plano(id_archivo_plano)
);
CREATE INDEX IF NOT EXISTS idx_pagos_contab_tescxp_lote ON tab_pagos_contab_tescxp (id_archivo_plano, num_lote);

-- -----------------------------------------------------------------------------
-- 2. ENCABEZADO
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS tab_enc_comprobantes_tescxp
(
    num_comprobante     DECIMAL(10,0)   NOT NULL CHECK(num_comprobante > 0),                                   -- Numeración propia de Tesorería, por tipo
    id_tipcomprobante   SMALLINT        NOT NULL CHECK(id_tipcomprobante IN (3, 26)),                          -- 3 Comprobante de egreso / 26 Pago de nómina
    val_doc_origen      VARCHAR(40)     NOT NULL CHECK(val_doc_origen ~ '^PAG-[0-9]{6,10}-[0-9]{2,3}$'),       -- Documento: PAG-000045-01 (archivo plano 45, lote 1)
    tip_pago            CHAR(3)         NOT NULL CHECK(tip_pago IN ('CXP', 'NOM', 'INV')),                     -- Qué se pagó: proveedores, nómina o inversores
    id_archivo_plano    DECIMAL(10,0)   NOT NULL,                                                              -- Archivo plano de origen
    num_lote            DECIMAL(3,0)    NOT NULL CHECK(num_lote > 0),                                          -- Lote del archivo
    id_empresa          VARCHAR(10)     NOT NULL,                                                              -- Cuenta bancaria de la que salió el dinero
    cta_empresa         VARCHAR(16)     NOT NULL,
    val_beneficiario    VARCHAR(120)    NOT NULL CHECK(LENGTH(TRIM(val_beneficiario)) >= 3),                   -- «Proveedor X» o «12 empleados» (para la lista)
    cant_pagos          DECIMAL(5,0)    NOT NULL CHECK(cant_pagos > 0),                                        -- Pagos del lote
    fecha_comprobante   DATE            NOT NULL,                                                              -- Fecha contable (fecha de pago del banco)
    val_concepto        VARCHAR(200)    NOT NULL CHECK(LENGTH(TRIM(val_concepto)) >= 5),                       -- Descripción
    total_debe          DECIMAL(15,0)   NOT NULL CHECK(total_debe > 0),                                        -- Suma de débitos
    total_haber         DECIMAL(15,0)   NOT NULL CHECK(total_haber > 0),                                       -- Suma de créditos
    ind_estado          VARCHAR(10)     NOT NULL DEFAULT 'PENDIENTE'
                        CHECK(ind_estado IN ('PENDIENTE', 'ENVIADO', 'RECHAZADO', 'REVERTIDO')),     -- Estado frente a Contabilidad
    txt_motivo          VARCHAR(500)    NOT NULL DEFAULT '',                                                   -- Motivo del rechazo o de la reversión
    num_comp_contab     DECIMAL(10,0)   NULL,                                                                  -- Número interno que asignó Contabilidad
    num_oficial_contab  DECIMAL(10,0)   NULL,                                                                  -- Número oficial que asignó Contabilidad
    fec_envio           TIMESTAMPTZ     NULL,                                                                  -- Cuándo se envió
    usuario_envio       VARCHAR(50)     NULL,                                                                  -- Quién lo envió
    id_area             DECIMAL(5,0)    NULL,                                                                  -- Área que elabora (la del usuario que lo generó)
    usuario_crea        VARCHAR(50)     NOT NULL,                                                              -- Quién lo generó (quien importó la respuesta del banco)
    fec_crea            TIMESTAMPTZ     NOT NULL DEFAULT CURRENT_TIMESTAMP,                                    -- Cuándo se generó
    PRIMARY KEY(num_comprobante, id_tipcomprobante),
    FOREIGN KEY(id_tipcomprobante) REFERENCES tab_tip_comprobantes(id_tipcomprobante),
    FOREIGN KEY(id_archivo_plano)  REFERENCES tab_enc_archivo_plano(id_archivo_plano),
    FOREIGN KEY(id_area)           REFERENCES tab_areas(id_area),
    FOREIGN KEY(usuario_crea)      REFERENCES tab_usuarios(id_usuario),
    FOREIGN KEY(usuario_envio)     REFERENCES tab_usuarios(id_usuario),
    -- Débitos = créditos
    CONSTRAINT chk_comp_tescxp_cuadre CHECK(total_debe = total_haber),
    -- Nómina con el tipo 26; proveedores e inversores con el 3
    CONSTRAINT chk_comp_tescxp_tipo CHECK(
        (tip_pago = 'NOM' AND id_tipcomprobante = 26) OR (tip_pago IN ('CXP', 'INV') AND id_tipcomprobante = 3)),
    -- Los datos del envío existen solo si se envió (ENVIADO o, después, REVERTIDO)
    CONSTRAINT chk_comp_tescxp_envio CHECK(
        (ind_estado IN ('ENVIADO', 'REVERTIDO')) =
        (num_comp_contab IS NOT NULL AND num_oficial_contab IS NOT NULL AND fec_envio IS NOT NULL AND usuario_envio IS NOT NULL)),
    -- Rechazado y revertido siempre dicen por qué
    CONSTRAINT chk_comp_tescxp_motivo CHECK(
        ind_estado NOT IN ('RECHAZADO', 'REVERTIDO') OR LENGTH(TRIM(txt_motivo)) >= 5)
);

-- Un documento (lote) tiene a lo sumo un comprobante vigente
DROP INDEX IF EXISTS uq_comp_tescxp_doc_vigente;
CREATE UNIQUE INDEX uq_comp_tescxp_doc_vigente
    ON tab_enc_comprobantes_tescxp (val_doc_origen)
    WHERE ind_estado <> 'REVERTIDO';

CREATE INDEX IF NOT EXISTS idx_comp_tescxp_estado_fecha ON tab_enc_comprobantes_tescxp (ind_estado, fecha_comprobante);
CREATE INDEX IF NOT EXISTS idx_comp_tescxp_archivo      ON tab_enc_comprobantes_tescxp (id_archivo_plano, num_lote);

-- -----------------------------------------------------------------------------
-- 3. LÍNEAS
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS tab_det_comprobantes_tescxp
(
    num_comprobante     DECIMAL(10,0)   NOT NULL,                                                              -- Comprobante
    id_tipcomprobante   SMALLINT        NOT NULL,                                                              -- Tipo
    num_linea           SMALLINT        NOT NULL CHECK(num_linea > 0),                                         -- Número de línea
    id_nivel            DECIMAL(1,0)    NOT NULL,                                                              -- Nivel de la cuenta (parte de la llave del PUC)
    id_cod_puc          VARCHAR(20)     NOT NULL,                                                              -- Cuenta auxiliar del PUC
    descrip_det_comp    VARCHAR(200)    NOT NULL DEFAULT '',                                                   -- Descripción de la línea
    valor_debito        DECIMAL(15,0)   NOT NULL DEFAULT 0 CHECK(valor_debito >= 0),                           -- Débito
    valor_credito       DECIMAL(15,0)   NOT NULL DEFAULT 0 CHECK(valor_credito >= 0),                          -- Crédito
    id_tercero          VARCHAR(10)     NULL,                                                                  -- Tercero (obligatorio si la cuenta lo pide)
    id_area             DECIMAL(5,0)    NULL,                                                                  -- Área (en las líneas de gasto)
    PRIMARY KEY(num_comprobante, id_tipcomprobante, num_linea),
    FOREIGN KEY(num_comprobante, id_tipcomprobante) REFERENCES tab_enc_comprobantes_tescxp(num_comprobante, id_tipcomprobante),
    FOREIGN KEY(id_nivel, id_cod_puc) REFERENCES tab_puc(id_nivel, id_cod_puc),
    FOREIGN KEY(id_tercero)           REFERENCES tab_terceros(id_tercero),
    FOREIGN KEY(id_area)              REFERENCES tab_areas(id_area),
    -- Cada línea es débito o crédito, nunca las dos ni ninguna
    CONSTRAINT chk_det_comp_tescxp_valor CHECK(
        (valor_debito > 0 AND valor_credito = 0) OR (valor_debito = 0 AND valor_credito > 0))
);

-- Auditoría (igual que el resto de tablas de Tesorería)
CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_pagos_contab_tescxp
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();
CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_enc_comprobantes_tescxp
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();
CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_det_comprobantes_tescxp
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();

-- #####################################################################
-- 5. PROTECCIONES, CREAR Y ANULAR (paso 2)
--    (igual que en los archivos del módulo: tescxp_db, triggers, fun_inserts, fun_updates)
-- #####################################################################
-- =============================================================================
-- TESORERÍA — PROTECCIONES, CREAR Y ANULAR COMPROBANTES             (2026-12-04)
-- Requiere: lo anterior de esta migración
--
--   Triggers de protección (guía, C5):
--     tri_proteger_comprobantes_tescxp      encabezado: nada se borra; lo que lo
--                                           identifica y valoriza no cambia; solo
--                                           transiciones de estado válidas.
--     tri_proteger_det_comprobantes_tescxp  líneas: no se modifican ni se borran;
--                                           solo se agregan a uno PENDIENTE.
--     tri_cuadre_comprobantes_tescxp        al final de la transacción: al menos 2
--                                           líneas y suman los totales (diferido).
--     tri_proteger_pagos_contab_tescxp      la cola de pagos: no se borra; el lote
--                                           se asigna una sola vez.
--   fun_doc_pago_tescxp             Documento de un lote: PAG-<archivo>-<lote>.
--   fun_insert_comprobante_tescxp   Guarda un comprobante PENDIENTE (encabezado + líneas),
--                                   con las mismas validaciones de Contabilidad.
--   (Los comprobantes de Tesorería no se anulan: si una versión anterior creó
--    fun_anular_comprobante_tescxp, se borra.)
-- Clave de advisory lock en uso: 930026 (numeración de comprobantes de Tesorería).
-- =============================================================================
DROP FUNCTION IF EXISTS fun_anular_comprobante_tescxp(NUMERIC, SMALLINT, VARCHAR);

-- -----------------------------------------------------------------------------
-- 1. PROTECCIÓN DEL ENCABEZADO
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_trg_proteger_comprobantes_tescxp() RETURNS TRIGGER AS
$$
BEGIN
    IF TG_OP = 'DELETE' THEN
        RAISE EXCEPTION 'Los comprobantes de Tesorería no se borran ni se anulan: el comprobante % (tipo %), una vez enviado, se puede revertir en Contabilidad',
                        OLD.num_comprobante, OLD.id_tipcomprobante;
    END IF;

    -- Lo que identifica y valoriza el comprobante nunca cambia
    IF NEW.num_comprobante   IS DISTINCT FROM OLD.num_comprobante   OR
       NEW.id_tipcomprobante IS DISTINCT FROM OLD.id_tipcomprobante OR
       NEW.val_doc_origen    IS DISTINCT FROM OLD.val_doc_origen    OR
       NEW.tip_pago          IS DISTINCT FROM OLD.tip_pago          OR
       NEW.id_archivo_plano  IS DISTINCT FROM OLD.id_archivo_plano  OR
       NEW.num_lote          IS DISTINCT FROM OLD.num_lote          OR
       NEW.id_empresa        IS DISTINCT FROM OLD.id_empresa        OR
       NEW.cta_empresa       IS DISTINCT FROM OLD.cta_empresa       OR
       NEW.val_beneficiario  IS DISTINCT FROM OLD.val_beneficiario  OR
       NEW.cant_pagos        IS DISTINCT FROM OLD.cant_pagos        OR
       NEW.fecha_comprobante IS DISTINCT FROM OLD.fecha_comprobante OR
       NEW.val_concepto      IS DISTINCT FROM OLD.val_concepto      OR
       NEW.total_debe        IS DISTINCT FROM OLD.total_debe        OR
       NEW.total_haber       IS DISTINCT FROM OLD.total_haber       OR
       NEW.usuario_crea      IS DISTINCT FROM OLD.usuario_crea      OR
       NEW.id_area           IS DISTINCT FROM OLD.id_area           OR
       NEW.fec_crea          IS DISTINCT FROM OLD.fec_crea THEN
        RAISE EXCEPTION 'El comprobante % de Tesorería no se puede modificar: si está errado, envíelo, pida la reversión y genérelo de nuevo', OLD.val_doc_origen;
    END IF;

    -- Estados finales
    IF OLD.ind_estado = 'REVERTIDO' THEN
        RAISE EXCEPTION 'El comprobante % ya está % y no admite cambios', OLD.val_doc_origen, LOWER(OLD.ind_estado);
    END IF;

    -- Transiciones válidas
    IF NEW.ind_estado IS DISTINCT FROM OLD.ind_estado AND NOT (
           (OLD.ind_estado = 'PENDIENTE' AND NEW.ind_estado IN ('ENVIADO', 'RECHAZADO')) OR
           (OLD.ind_estado = 'RECHAZADO' AND NEW.ind_estado = 'ENVIADO') OR
           (OLD.ind_estado = 'ENVIADO'   AND NEW.ind_estado = 'REVERTIDO')) THEN
        RAISE EXCEPTION 'El comprobante % no puede pasar de % a %', OLD.val_doc_origen, OLD.ind_estado, NEW.ind_estado;
    END IF;

    -- Enviado: solo puede pasar a REVERTIDO; los datos del envío quedan fijos
    IF OLD.ind_estado = 'ENVIADO' AND (
           NEW.ind_estado IS NOT DISTINCT FROM OLD.ind_estado OR
           NEW.num_comp_contab    IS DISTINCT FROM OLD.num_comp_contab    OR
           NEW.num_oficial_contab IS DISTINCT FROM OLD.num_oficial_contab OR
           NEW.fec_envio          IS DISTINCT FROM OLD.fec_envio          OR
           NEW.usuario_envio      IS DISTINCT FROM OLD.usuario_envio) THEN
        RAISE EXCEPTION 'El comprobante % ya está en Contabilidad y no se modifica: solo se puede revertir', OLD.val_doc_origen;
    END IF;

    RETURN NEW;
END;
$$
LANGUAGE PLPGSQL;

CREATE OR REPLACE TRIGGER tri_proteger_comprobantes_tescxp
    BEFORE UPDATE OR DELETE ON tab_enc_comprobantes_tescxp
    FOR EACH ROW EXECUTE FUNCTION fun_trg_proteger_comprobantes_tescxp();

-- -----------------------------------------------------------------------------
-- 2. PROTECCIÓN DE LAS LÍNEAS
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_trg_proteger_det_comprobantes_tescxp() RETURNS TRIGGER AS
$$
DECLARE
    wwind_estado    tab_enc_comprobantes_tescxp.ind_estado%TYPE;
BEGIN
    IF TG_OP IN ('UPDATE', 'DELETE') THEN
        RAISE EXCEPTION 'Las líneas de un comprobante de Tesorería no se modifican ni se borran: si está errado, envíelo, pida la reversión y genérelo de nuevo';
    END IF;

    SELECT a.ind_estado INTO wwind_estado
    FROM tab_enc_comprobantes_tescxp AS a
    WHERE a.num_comprobante = NEW.num_comprobante AND a.id_tipcomprobante = NEW.id_tipcomprobante;
    IF wwind_estado IS DISTINCT FROM 'PENDIENTE' THEN
        RAISE EXCEPTION 'Solo se agregan líneas a un comprobante PENDIENTE (el % de tipo % está %)',
                        NEW.num_comprobante, NEW.id_tipcomprobante, COALESCE(wwind_estado, 'sin crear');
    END IF;
    RETURN NEW;
END;
$$
LANGUAGE PLPGSQL;

CREATE OR REPLACE TRIGGER tri_proteger_det_comprobantes_tescxp
    BEFORE INSERT OR UPDATE OR DELETE ON tab_det_comprobantes_tescxp
    FOR EACH ROW EXECUTE FUNCTION fun_trg_proteger_det_comprobantes_tescxp();

-- -----------------------------------------------------------------------------
-- 3. CUADRE AL FINAL DE LA TRANSACCIÓN (diferido: primero el encabezado, después las líneas)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_trg_cuadre_comprobantes_tescxp() RETURNS TRIGGER AS
$$
DECLARE
    wwtotal_debe    tab_enc_comprobantes_tescxp.total_debe%TYPE;
    wwtotal_haber   tab_enc_comprobantes_tescxp.total_haber%TYPE;
    wwsum_debito    tab_det_comprobantes_tescxp.valor_debito%TYPE;
    wwsum_credito   tab_det_comprobantes_tescxp.valor_credito%TYPE;
    wwlineas        INTEGER;
BEGIN
    SELECT a.total_debe, a.total_haber INTO wwtotal_debe, wwtotal_haber
    FROM tab_enc_comprobantes_tescxp AS a
    WHERE a.num_comprobante = NEW.num_comprobante AND a.id_tipcomprobante = NEW.id_tipcomprobante;

    SELECT COUNT(b.num_linea), COALESCE(SUM(b.valor_debito), 0), COALESCE(SUM(b.valor_credito), 0)
      INTO wwlineas, wwsum_debito, wwsum_credito
    FROM tab_det_comprobantes_tescxp AS b
    WHERE b.num_comprobante = NEW.num_comprobante AND b.id_tipcomprobante = NEW.id_tipcomprobante;

    IF wwlineas < 2 THEN
        RAISE EXCEPTION 'El comprobante % (tipo %) de Tesorería necesita al menos 2 líneas (débito y crédito)',
                        NEW.num_comprobante, NEW.id_tipcomprobante;
    END IF;
    IF wwsum_debito <> wwtotal_debe OR wwsum_credito <> wwtotal_haber THEN
        RAISE EXCEPTION 'Las líneas del comprobante % (tipo %) no suman sus totales (débitos %, créditos %; encabezado %)',
                        NEW.num_comprobante, NEW.id_tipcomprobante, wwsum_debito, wwsum_credito, wwtotal_debe;
    END IF;
    RETURN NULL;
END;
$$
LANGUAGE PLPGSQL;

-- Un trigger de restricción no admite CREATE OR REPLACE: se quita y se vuelve a crear
DROP TRIGGER IF EXISTS tri_cuadre_comprobantes_tescxp ON tab_enc_comprobantes_tescxp;
CREATE CONSTRAINT TRIGGER tri_cuadre_comprobantes_tescxp
    AFTER INSERT ON tab_enc_comprobantes_tescxp
    DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION fun_trg_cuadre_comprobantes_tescxp();

-- -----------------------------------------------------------------------------
-- 4. PROTECCIÓN DE LA COLA DE PAGOS
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_trg_proteger_pagos_contab_tescxp() RETURNS TRIGGER AS
$$
BEGIN
    IF TG_OP = 'DELETE' THEN
        RAISE EXCEPTION 'Los pagos ya contabilizados por Tesorería no se borran (pago % %)', OLD.tip_pago, OLD.id_pago;
    END IF;
    IF NEW.tip_pago         IS DISTINCT FROM OLD.tip_pago         OR
       NEW.id_pago          IS DISTINCT FROM OLD.id_pago          OR
       NEW.id_archivo_plano IS DISTINCT FROM OLD.id_archivo_plano OR
       NEW.fec_registro     IS DISTINCT FROM OLD.fec_registro     OR
       (OLD.num_lote IS NOT NULL AND NEW.num_lote IS DISTINCT FROM OLD.num_lote) THEN
        RAISE EXCEPTION 'El pago % % ya tiene su lote contable y no se cambia', OLD.tip_pago, OLD.id_pago;
    END IF;
    RETURN NEW;
END;
$$
LANGUAGE PLPGSQL;

CREATE OR REPLACE TRIGGER tri_proteger_pagos_contab_tescxp
    BEFORE UPDATE OR DELETE ON tab_pagos_contab_tescxp
    FOR EACH ROW EXECUTE FUNCTION fun_trg_proteger_pagos_contab_tescxp();

-- -----------------------------------------------------------------------------
-- 5. fun_doc_pago_tescxp: documento de un lote, «PAG-000045-01»
--    (archivo plano con al menos 6 dígitos y lote con al menos 2; LPAD solo no
--    sirve porque recorta los números más largos)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_doc_pago_tescxp(
    wid_archivo_plano   tab_enc_comprobantes_tescxp.id_archivo_plano%TYPE,
    wnum_lote           tab_enc_comprobantes_tescxp.num_lote%TYPE
) RETURNS VARCHAR AS
$$
    SELECT 'PAG-' || LPAD(wid_archivo_plano::BIGINT::TEXT, GREATEST(6, LENGTH(wid_archivo_plano::BIGINT::TEXT)), '0')
        || '-'    || LPAD(wnum_lote::INTEGER::TEXT,       GREATEST(2, LENGTH(wnum_lote::INTEGER::TEXT)), '0');
$$
LANGUAGE SQL IMMUTABLE;

-- -----------------------------------------------------------------------------
-- 6. fun_insert_comprobante_tescxp
--    wdetalles: arreglo JSON, una línea por elemento:
--      {"id_cod_puc":"220505","valor_debito":1000000,"valor_credito":0,
--       "descrip_det_comp":"…","id_tercero":"900123456","id_area":3}
--    Valida cada línea igual que Contabilidad (así el error sale al generar y no
--    al enviar). Devuelve el número del comprobante y su documento.
-- -----------------------------------------------------------------------------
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


-- #####################################################################
-- 6. GENERADOR Y TRIGGERS DEL PAGO APROBADO (paso 3)
--    (igual que en los archivos del módulo: tescxp_db, triggers, fun_inserts, fun_updates)
-- #####################################################################
-- =============================================================================
-- TESORERÍA — COMPROBANTE DE LOS PAGOS QUE APRUEBA EL BANCO         (2026-12-04)
-- Requiere: lo anterior de esta migración y,
--           de Tesorería, fun_usuario_erp y fun_id_modulo_tesoreria (fun_inserts_tescxp.sql).
--
-- Paso 3 de la guía (C6). EL EVENTO: el banco APRUEBA un pago (estado_pago = 2) en
-- tab_pagos_cxp, tab_pagos_nomina o tab_pagos_inversion (Historial de pagos ›
-- Importar respuesta del banco, o al resolver un pago pendiente).
--
--   1. tri_encolar_pago_*  (AFTER, por fila)  anota el pago en tab_pagos_contab_tescxp.
--   2. tri_lote_pagos_tescxp (CONSTRAINT TRIGGER diferido, al final de la transacción)
--      junta los pagos anotados de cada archivo plano en un LOTE y genera UN
--      comprobante por lote. Como la importación de la respuesta del banco es
--      «todo o nada» en una sola transacción, cada importación deja un comprobante
--      por archivo (y no uno por empleado o por cuota). Si el lote tiene muchos
--      beneficiarios se parte en varios (máximo 200 líneas por comprobante).
--   3. Si el comprobante no se puede armar (falta una cuenta, un empleado no está en
--      Terceros...), la transacción NO se confirma: la respuesta del banco no se
--      aplica y el usuario ve el motivo (igual que Compras al aprobar la orden).
--
-- LOS ASIENTOS (todo en pesos enteros, débitos = créditos):
--   Pago a proveedores (tipo 3 Comprobante de egreso)
--     DÉBITO  PROVEEDOR    lo pagado a cada proveedor, con su NIT (salda la cuenta por
--                          pagar que acreditó Compras al aprobar la orden)
--     CRÉDITO BANCO        el total, a la cuenta de la cuenta bancaria del archivo
--   Pago de nómina (tipo 26 Pago de nómina)
--     DÉBITO  NOMINA       el neto pagado a cada empleado, con su documento (salda los
--                          salarios por pagar que acreditó Gestión Humana al liquidar).
--                          Si la cuenta no pide tercero, va en una sola línea.
--     CRÉDITO BANCO        el total
--   Pago a inversores (tipo 3 Comprobante de egreso), por inversor:
--     DÉBITO  INV_CAPITAL  el capital que se le devuelve
--     DÉBITO  INV_INTERES  el interés bruto (gasto financiero con área, o 2335 si ya se causó)
--     CRÉDITO INV_RETEFTE  la retención en la fuente sobre los intereses
--     CRÉDITO BANCO        el neto girado (capital + interés − retención)
--
-- Claves de advisory lock en uso: 930028 (lotes de pagos de Tesorería).
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 0. AUXILIARES
-- -----------------------------------------------------------------------------
-- Usuario que genera: el de la sesión (myapp.user_id, el mismo de la auditoría);
-- si no hay (proceso automático), admin.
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

-- Área de las líneas de gasto (intereses de inversores): la del usuario que genera
-- el comprobante si es responsable de una sola área; si no, el área dueña del
-- módulo de Tesorería (tab_area_modulo). NULL si ninguna.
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

-- ¿El tercero existe y está activo? (Contabilidad rechaza un tercero que no lo esté)
CREATE OR REPLACE FUNCTION fun_tercero_activo_tescxp(
    wid_tercero     tab_terceros.id_tercero%TYPE
) RETURNS BOOLEAN AS
$$
    SELECT EXISTS (SELECT 1 FROM tab_terceros AS a
                   WHERE a.id_tercero = wid_tercero AND a.ind_estado = TRUE AND a.ind_borrado = FALSE);
$$
LANGUAGE SQL STABLE;

-- -----------------------------------------------------------------------------
-- 1. fun_generar_comprobante_pagos_tescxp
--    Arma y guarda (PENDIENTE) el comprobante de un lote.
--    wfecha: NULL = la fecha de pago del banco (la más reciente del lote);
--            «Generar de nuevo» manda la de hoy.
-- -----------------------------------------------------------------------------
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

-- -----------------------------------------------------------------------------
-- 2. fun_procesar_cola_contab_tescxp
--    Los pagos anotados de un archivo que aún no tienen lote: les asigna el lote
--    siguiente y genera su comprobante. Si son muchos beneficiarios, parte el lote
--    (cada comprobante queda con máximo 200 líneas). Devuelve cuántos generó.
-- -----------------------------------------------------------------------------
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

-- -----------------------------------------------------------------------------
-- 3. TRIGGER POR FILA: el pago quedó APROBADO → se anota en la cola
--    Argumentos: tipo de pago (CXP, NOM, INV) y nombre de la columna del id.
--    Si ese tipo de pago está apagado en Parámetros, no se anota.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_trg_encolar_pago_tescxp() RETURNS TRIGGER AS
$$
DECLARE
    wwtip       tab_pagos_contab_tescxp.tip_pago%TYPE := TG_ARGV[0];
    wwid_pago   tab_pagos_contab_tescxp.id_pago%TYPE  := (to_jsonb(NEW) ->> TG_ARGV[1])::NUMERIC;
BEGIN
    IF NOT COALESCE((SELECT a.ind_genera FROM tab_tipos_pago_contab_tescxp AS a WHERE a.tip_pago = wwtip), FALSE) THEN
        RETURN NULL;
    END IF;

    INSERT INTO tab_pagos_contab_tescxp (tip_pago, id_pago, id_archivo_plano)
    VALUES (wwtip, wwid_pago, NEW.id_archivo_plano)
    ON CONFLICT (tip_pago, id_pago) DO NOTHING;
    RETURN NULL;
END;
$$
LANGUAGE PLPGSQL;

-- Proveedores
CREATE OR REPLACE TRIGGER tri_encolar_pago_cxp_ins
    AFTER INSERT ON tab_pagos_cxp
    FOR EACH ROW WHEN (NEW.estado_pago = 2)
    EXECUTE FUNCTION fun_trg_encolar_pago_tescxp('CXP', 'id_pago');
CREATE OR REPLACE TRIGGER tri_encolar_pago_cxp_upd
    AFTER UPDATE OF estado_pago ON tab_pagos_cxp
    FOR EACH ROW WHEN (NEW.estado_pago = 2 AND OLD.estado_pago IS DISTINCT FROM 2)
    EXECUTE FUNCTION fun_trg_encolar_pago_tescxp('CXP', 'id_pago');

-- Nómina
CREATE OR REPLACE TRIGGER tri_encolar_pago_nomina_ins
    AFTER INSERT ON tab_pagos_nomina
    FOR EACH ROW WHEN (NEW.estado_pago = 2)
    EXECUTE FUNCTION fun_trg_encolar_pago_tescxp('NOM', 'id_pago_nomina');
CREATE OR REPLACE TRIGGER tri_encolar_pago_nomina_upd
    AFTER UPDATE OF estado_pago ON tab_pagos_nomina
    FOR EACH ROW WHEN (NEW.estado_pago = 2 AND OLD.estado_pago IS DISTINCT FROM 2)
    EXECUTE FUNCTION fun_trg_encolar_pago_tescxp('NOM', 'id_pago_nomina');

-- Inversores
CREATE OR REPLACE TRIGGER tri_encolar_pago_inversion_ins
    AFTER INSERT ON tab_pagos_inversion
    FOR EACH ROW WHEN (NEW.estado_pago = 2)
    EXECUTE FUNCTION fun_trg_encolar_pago_tescxp('INV', 'id_pago_inversion');
CREATE OR REPLACE TRIGGER tri_encolar_pago_inversion_upd
    AFTER UPDATE OF estado_pago ON tab_pagos_inversion
    FOR EACH ROW WHEN (NEW.estado_pago = 2 AND OLD.estado_pago IS DISTINCT FROM 2)
    EXECUTE FUNCTION fun_trg_encolar_pago_tescxp('INV', 'id_pago_inversion');

-- -----------------------------------------------------------------------------
-- 4. TRIGGER DIFERIDO: al final de la transacción, lote y comprobante
--    Se dispara una vez por pago anotado; el primero hace el trabajo de todo el
--    archivo y los demás ya no encuentran pagos sin lote.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fun_trg_lote_pagos_tescxp() RETURNS TRIGGER AS
$$
BEGIN
    PERFORM fun_procesar_cola_contab_tescxp(NEW.id_archivo_plano);
    RETURN NULL;
END;
$$
LANGUAGE PLPGSQL;

DROP TRIGGER IF EXISTS tri_lote_pagos_tescxp ON tab_pagos_contab_tescxp;
CREATE CONSTRAINT TRIGGER tri_lote_pagos_tescxp
    AFTER INSERT ON tab_pagos_contab_tescxp
    DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION fun_trg_lote_pagos_tescxp();

-- -----------------------------------------------------------------------------
-- 5. fun_encolar_pagos_aprobados_tescxp (uso manual, una sola vez si hace falta)
--    Los pagos que el banco aprobó ANTES de instalar esto (o mientras su tipo
--    estaba apagado) no tienen comprobante. Esta función los contabiliza desde
--    una fecha de pago: SELECT fun_encolar_pagos_aprobados_tescxp('2026-12-01');
--    Solo los tipos encendidos y solo los que aún no están en la cola.
--    Devuelve cuántos comprobantes generó.
-- -----------------------------------------------------------------------------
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
       AND EXISTS (SELECT 1 FROM tab_tipos_pago_contab_tescxp AS t WHERE t.tip_pago = 'CXP' AND t.ind_genera)
    UNION ALL
    SELECT 'NOM', p.id_pago_nomina, p.id_archivo_plano FROM tab_pagos_nomina AS p
     WHERE p.estado_pago = 2 AND p.fec_pago >= wfec_desde
       AND EXISTS (SELECT 1 FROM tab_tipos_pago_contab_tescxp AS t WHERE t.tip_pago = 'NOM' AND t.ind_genera)
    UNION ALL
    SELECT 'INV', p.id_pago_inversion, p.id_archivo_plano FROM tab_pagos_inversion AS p
     WHERE p.estado_pago = 2 AND p.fec_pago >= wfec_desde
       AND EXISTS (SELECT 1 FROM tab_tipos_pago_contab_tescxp AS t WHERE t.tip_pago = 'INV' AND t.ind_genera)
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

-- #####################################################################
-- 7. ENVIAR, REVERTIR, GENERAR DE NUEVO Y SINCRONIZAR (paso 4)
--    (igual que en los archivos del módulo: tescxp_db, triggers, fun_inserts, fun_updates)
-- #####################################################################
-- =============================================================================
-- TESORERÍA — ENVÍO DE COMPROBANTES A CONTABILIDAD                  (2026-12-04)
-- Requiere: lo anterior de esta migración y,
--           de Contabilidad, fun_generar_comprobante_modulo,
--           fun_revertir_comprobante_modulo y fun_periodo_recibe_comprobantes.
--
-- Paso 4 de la guía (C7), igual que Compras:
--   fun_sincronizar_comprobantes_tescxp()
--        Los ENVIADOS que Contabilidad devolvió por su cuenta («Recibidos de
--        módulos» › Devolver) pasan a REVERTIDO con el motivo de Contabilidad.
--        Solo lee las tablas de Contabilidad.
--   fun_enviar_comprobantes_tescxp(usuario)
--        Botón «Enviar a Contabilidad»: manda los PENDIENTES y RECHAZADOS de fechas
--        que Contabilidad recibe. Cada uno por separado: si Contabilidad rechaza uno,
--        queda RECHAZADO con el motivo y los demás siguen. Una fila por comprobante
--        con el resultado (ENVIADO, RECHAZADO o FUERA_PERIODO).
--   fun_revertir_comprobante_tescxp(num, tipo, motivo, usuario)
--        Uno ENVIADO: Contabilidad crea la reversión espejo (REV-<doc>) y aquí queda REVERTIDO.
--   fun_regenerar_comprobante_tescxp(num, tipo)
--        Uno REVERTIDO: vuelve a generar el de su lote con las cuentas
--        actuales y la fecha de hoy (Contabilidad lo recibirá como <doc>/R1).
-- Módulo con que Tesorería se identifica ante Contabilidad: 'tescxp'.
-- Clave de advisory lock en uso: 930027 (envío de comprobantes de Tesorería).
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 0. fun_sincronizar_comprobantes_tescxp
--    Contabilidad crea REV-<doc> con num_comp_revertido / id_tipcomp_revertido =
--    el comprobante original. Devuelve cuántos actualizó.
-- -----------------------------------------------------------------------------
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

-- -----------------------------------------------------------------------------
-- 1. fun_enviar_comprobantes_tescxp
-- -----------------------------------------------------------------------------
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

-- -----------------------------------------------------------------------------
-- 2. fun_revertir_comprobante_tescxp
-- -----------------------------------------------------------------------------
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

-- -----------------------------------------------------------------------------
-- 3. fun_regenerar_comprobante_tescxp
-- -----------------------------------------------------------------------------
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

-- #####################################################################
-- 8. MENÚ TESORERÍA › COMPROBANTES CONTABLES (paso 6)
--    (igual que comprobantes/07_menu_comprobantes_tescxp_v1.0.sql)
-- #####################################################################
-- =============================================================================
-- MENÚ: Tesorería › Comprobantes Contables                           (2026-12-04)
-- Archivo: tescxp/scripts/comprobantes/07_menu_comprobantes_tescxp_v1.0.sql
-- Pantalla: modules/tescxp/comprobantes_tescxp.php
--
-- Paso 6 de la guía (C9). No toca el menú principal del núcleo: agrega la opción
-- en el MISMO grupo donde está «Historial de pagos» (pagos_tescxp.php), con el
-- código siguiente libre de ese grupo.
-- Se puede correr varias veces: si el menú ya existe no se vuelve a crear y la
-- asignación no se repite.
--
-- A quién se le asigna:
--   - admin: lo hace el trigger de menús del núcleo al crearlo.
--   - Los usuarios que ya tienen «Historial de pagos»: son quienes importan la
--     respuesta del banco (el momento en que se generan los comprobantes).
--   - A los demás, desde la pantalla Menús de usuario.
-- =============================================================================
DO $$
DECLARE
    wwpadre     tab_menus.ind_id_padre%TYPE;
    wwprograma  tab_menus.nom_programa%TYPE;
    wwcodigo    INTEGER;
BEGIN
    -- ¿Ya existe?
    IF EXISTS (SELECT 1 FROM tab_menus AS m WHERE m.nom_programa LIKE '%tescxp/comprobantes_tescxp.php') THEN
        RAISE NOTICE 'El menú Comprobantes Contables de Tesorería ya existe.';
        RETURN;
    END IF;

    -- Grupo de «Historial de pagos» (o, si no está, el de cualquier pantalla de Tesorería)
    -- La ruta se toma de la de «Historial de pagos» (misma carpeta), así queda igual a las demás
    SELECT m.ind_id_padre, REPLACE(m.nom_programa, 'pagos_tescxp.php', 'comprobantes_tescxp.php')
      INTO wwpadre, wwprograma
    FROM tab_menus AS m
    WHERE m.nom_programa LIKE '%tescxp/pagos_tescxp.php'
    ORDER BY m.id_menu
    LIMIT 1;
    IF wwpadre IS NULL THEN
        SELECT m.ind_id_padre INTO wwpadre
        FROM tab_menus AS m
        WHERE m.nom_programa LIKE '%modules/tescxp/%'
        ORDER BY m.id_menu
        LIMIT 1;
    END IF;
    IF wwpadre IS NULL THEN
        RAISE EXCEPTION 'No se encontraron los menús de Tesorería (ninguna opción apunta a modules/tescxp/). Corra primero los menús del módulo.';
    END IF;

    -- Código siguiente del grupo (último tramo del id: 4.41.415 → 415)
    SELECT COALESCE(MAX(SUBSTRING(m.id_menu FROM '([0-9]+)$')::INTEGER), 0) + 1 INTO wwcodigo
    FROM tab_menus AS m
    WHERE m.ind_id_padre = wwpadre AND m.id_menu ~ '[0-9]+$';

    PERFORM fun_insert_menu(wwcodigo::VARCHAR, 'Comprobantes Contables'::VARCHAR, wwpadre::VARCHAR,
                            COALESCE(wwprograma, 'modules/tescxp/comprobantes_tescxp.php')::VARCHAR);
    RAISE NOTICE 'Menú creado: %.% → %', wwpadre, wwcodigo, COALESCE(wwprograma, 'modules/tescxp/comprobantes_tescxp.php');
END;
$$;

-- Asignarlo a quienes tienen «Historial de pagos» (fun_insert_menu_usuario asigna también los padres)
SELECT fun_insert_menu_usuario(mu.id_usuario, nuevo.id_menu)
  FROM tab_menu_usuarios AS mu
  JOIN tab_menus AS pag ON pag.id_menu = mu.id_menu AND pag.nom_programa LIKE '%tescxp/pagos_tescxp.php'
  JOIN tab_usuarios AS u ON u.id_usuario = mu.id_usuario AND u.ind_borrado = FALSE
 CROSS JOIN (SELECT m.id_menu FROM tab_menus AS m WHERE m.nom_programa LIKE '%tescxp/comprobantes_tescxp.php' LIMIT 1) AS nuevo
 WHERE NOT EXISTS (SELECT 1 FROM tab_menu_usuarios AS ya WHERE ya.id_usuario = mu.id_usuario AND ya.id_menu = nuevo.id_menu);

-- Verificación: el menú y quién lo tiene
SELECT m.id_menu, m.nom_menu, m.nom_programa,
       (SELECT STRING_AGG(mu.id_usuario, ', ' ORDER BY mu.id_usuario)
          FROM tab_menu_usuarios AS mu WHERE mu.id_menu = m.id_menu) AS usuarios
  FROM tab_menus AS m
 WHERE m.nom_programa LIKE '%tescxp/comprobantes_tescxp.php';

-- #####################################################################
-- 9. RESUMEN
-- #####################################################################
SELECT 'Tablas'    AS que, COUNT(*)::TEXT AS cuantas
  FROM pg_class c WHERE c.relname IN ('tab_cuentas_contab_tescxp', 'tab_ctas_empresa_contab_tescxp', 'tab_tipos_pago_contab_tescxp',
                                      'tab_pagos_contab_tescxp', 'tab_enc_comprobantes_tescxp', 'tab_det_comprobantes_tescxp')
UNION ALL
SELECT 'Funciones', COUNT(*)::TEXT FROM pg_proc p WHERE p.proname LIKE 'fun\_%tescxp' AND (p.proname LIKE '%contab%' OR p.proname LIKE '%comprobante%' OR p.proname LIKE '%pago%tescxp')
UNION ALL
SELECT 'Triggers',  COUNT(*)::TEXT FROM pg_trigger t WHERE t.tgname LIKE 'tri\_%tescxp' OR t.tgname LIKE 'tri\_encolar\_pago\_%'
UNION ALL
SELECT 'Menú',      COALESCE((SELECT m.id_menu FROM tab_menus m WHERE m.nom_programa LIKE '%tescxp/comprobantes_tescxp.php' LIMIT 1), 'NO CREADO')
UNION ALL
SELECT 'Cuentas configuradas', (SELECT COUNT(*) FILTER (WHERE a.id_cod_puc IS NOT NULL) || ' de ' || COUNT(*) FROM tab_cuentas_contab_tescxp a)
UNION ALL
SELECT 'Pagos que se contabilizan', (SELECT STRING_AGG(a.nom_tipo || CASE WHEN a.ind_genera THEN ' (sí)' ELSE ' (no)' END, ', ' ORDER BY a.val_orden) FROM tab_tipos_pago_contab_tescxp a);

COMMIT;
