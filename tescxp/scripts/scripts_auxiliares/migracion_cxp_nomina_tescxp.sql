--------------------------------------------------------------------------------------------------------------------------------------
-- MIGRACIÓN (cxp-nomina 30-nov): LA NÓMINA LLEGA A TESORERÍA COMO CUENTA POR PAGAR
--------------------------------------------------------------------------------------------------------------------------------------
-- SOLO para una base que ya está en uso (en una base nueva no hace falta:
-- tescxp_db.sql y script_bd_erpadso_ejecutable ya crean todo).
-- Se puede correr más de una vez: no borra datos ni falla si ya se corrió.
--
-- ORDEN:
--   1) este archivo
--   2) triggers_tescxp.sql
--   3) fun_inserts_tescxp.sql
--   4) fun_updates_tescxp.sql
--   5) fun_deletes_tescxp.sql
--
-- Qué hace:
--   - Crea tab_enc_cxp_nomina, tab_det_cxp_nomina y tab_det_cronopagos_nomina.
--   - Agrega id_cronograma e id_cxp_nomina a tab_det_archivo_nomina.
--   - Los archivos de nómina que ya existían (enviados directo por Nómina)
--     quedan con esas dos columnas en NULL y siguen funcionando: se pueden
--     descargar, recibir la respuesta del banco y, si no se han descargado,
--     anular (los empleados vuelven a Nómina como antes).
--------------------------------------------------------------------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS tab_enc_cxp_nomina
(
    id_cxp_nomina           DECIMAL(10,0)   NOT NULL CHECK(id_cxp_nomina > 0 AND id_cxp_nomina <= 9999999999),
    nom_cxp_nomina          VARCHAR(30)     NOT NULL CHECK(LENGTH(nom_cxp_nomina) >= 3),
    ano_nomina              DECIMAL(4,0)    NOT NULL,
    mes_nomina              DECIMAL(2,0)    NOT NULL CHECK(mes_nomina BETWEEN 1 AND 12),
    val_periodo             DECIMAL(1,0)    NOT NULL CHECK(val_periodo IN (1, 2)),
    num_envio               DECIMAL(2,0)    NOT NULL DEFAULT 1 CHECK(num_envio >= 1),
    cant_empleados          DECIMAL(5,0)    NOT NULL CHECK(cant_empleados > 0),
    val_total               DECIMAL(10,0)   NOT NULL CHECK(val_total > 0 AND val_total <= 9999999999),
    fec_envio               TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    id_usuario_envio        VARCHAR,
    ind_devuelta            BOOLEAN         NOT NULL DEFAULT FALSE,
    fec_devolucion          TIMESTAMP WITHOUT TIME ZONE,
    id_usuario_devolucion   VARCHAR,
    obs_devolucion          VARCHAR(200),

    PRIMARY KEY (id_cxp_nomina),
    CONSTRAINT chk_cxp_nomina_devolucion CHECK (ind_devuelta = FALSE OR (fec_devolucion IS NOT NULL AND obs_devolucion IS NOT NULL))
);
CREATE INDEX IF NOT EXISTS idx_cxp_nomina_periodo ON tab_enc_cxp_nomina(ano_nomina, mes_nomina, val_periodo);

CREATE TABLE IF NOT EXISTS tab_det_cxp_nomina
(
    id_cxp_nomina       DECIMAL(10,0)   NOT NULL,
    id_empleado         VARCHAR(10)     NOT NULL,
    id_tipo             VARCHAR(5)      NOT NULL CHECK(id_tipo ~ '^[A-Z]{2,5}$'),
    nom_empleado        VARCHAR(100)    NOT NULL CHECK(LENGTH(nom_empleado) >= 3),
    id_banco            VARCHAR         NOT NULL,
    ind_tipocuenta      BOOLEAN         NOT NULL DEFAULT FALSE,
    num_cuenta          VARCHAR(20)     NOT NULL CHECK(num_cuenta ~ '^[0-9]{6,20}$'),
    val_a_pagar         NUMERIC(10,0)   NOT NULL CHECK(val_a_pagar > 0),

    PRIMARY KEY (id_cxp_nomina, id_empleado),
    FOREIGN KEY (id_cxp_nomina)  REFERENCES tab_enc_cxp_nomina(id_cxp_nomina),
    FOREIGN KEY (id_empleado)    REFERENCES tab_empleados(id_empleado),
    FOREIGN KEY (id_banco)       REFERENCES tab_bancos(id_banco)
);
CREATE INDEX IF NOT EXISTS idx_detcxpnom_empleado ON tab_det_cxp_nomina(id_empleado);

-- (modelo 07-dic) Bases que ya corrieron la versión anterior de este script:
-- el periodo (año, mes, quincena) ya NO se repite en el detalle; vive solo en
-- el encabezado. Antes de quitarlo se verifica que ninguna línea tenga un
-- periodo distinto al de su encabezado (si lo hay, se detiene sin cambiar nada).
DO $$
DECLARE wcant INTEGER;
BEGIN
    IF EXISTS (SELECT 1 FROM information_schema.columns
                WHERE table_name = 'tab_det_cxp_nomina' AND column_name = 'ano_nomina') THEN

        SELECT COUNT(*) INTO wcant
          FROM tab_det_cxp_nomina d
          JOIN tab_enc_cxp_nomina e ON e.id_cxp_nomina = d.id_cxp_nomina
         WHERE (d.ano_nomina, d.mes_nomina, d.val_periodo) IS DISTINCT FROM (e.ano_nomina, e.mes_nomina, e.val_periodo);

        IF wcant > 0 THEN
            RAISE EXCEPTION 'Migración detenida: % línea(s) de tab_det_cxp_nomina tienen un periodo distinto al de su encabezado. Corríjalas y vuelva a correr.', wcant;
        END IF;

        -- Al quitar las columnas desaparecen también su llave foránea a tab_nomina y su índice
        ALTER TABLE tab_det_cxp_nomina DROP COLUMN ano_nomina, DROP COLUMN mes_nomina, DROP COLUMN val_periodo;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'tab_det_cxp_nomina_id_empleado_fkey') THEN
        ALTER TABLE tab_det_cxp_nomina
            ADD CONSTRAINT tab_det_cxp_nomina_id_empleado_fkey FOREIGN KEY (id_empleado) REFERENCES tab_empleados(id_empleado);
    END IF;
END $$;
DROP INDEX IF EXISTS idx_detcxpnom_empleado;
CREATE INDEX idx_detcxpnom_empleado ON tab_det_cxp_nomina(id_empleado);

CREATE TABLE IF NOT EXISTS tab_det_cronopagos_nomina
(
    id_cronograma       DECIMAL(10,0)   NOT NULL CHECK(id_cronograma >= 0 AND id_cronograma <= 9999999999),
    id_cxp_nomina       DECIMAL(10,0)   NOT NULL,
    val_a_pagar         DECIMAL(10,0)   NOT NULL CHECK(val_a_pagar > 0 AND val_a_pagar <= 9999999999),

    PRIMARY KEY (id_cronograma, id_cxp_nomina),
    CONSTRAINT uq_cxp_nomina_programada UNIQUE (id_cxp_nomina),
    FOREIGN KEY (id_cronograma)  REFERENCES tab_enc_cronopagos(id_cronograma),
    FOREIGN KEY (id_cxp_nomina)  REFERENCES tab_enc_cxp_nomina(id_cxp_nomina)
);

-- tab_det_archivo_nomina: de qué cronograma y de qué cuenta por pagar sale cada línea
ALTER TABLE tab_det_archivo_nomina ADD COLUMN IF NOT EXISTS id_cronograma DECIMAL(10,0);
ALTER TABLE tab_det_archivo_nomina ADD COLUMN IF NOT EXISTS id_cxp_nomina DECIMAL(10,0);

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_detnom_cronograma_nomina') THEN
        ALTER TABLE tab_det_archivo_nomina
            ADD CONSTRAINT fk_detnom_cronograma_nomina FOREIGN KEY (id_cronograma, id_cxp_nomina)
                REFERENCES tab_det_cronopagos_nomina(id_cronograma, id_cxp_nomina);
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_detnom_det_cxp_nomina') THEN
        ALTER TABLE tab_det_archivo_nomina
            ADD CONSTRAINT fk_detnom_det_cxp_nomina FOREIGN KEY (id_cxp_nomina, id_empleado)
                REFERENCES tab_det_cxp_nomina(id_cxp_nomina, id_empleado);
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'chk_detnom_origen') THEN
        ALTER TABLE tab_det_archivo_nomina
            ADD CONSTRAINT chk_detnom_origen CHECK ((id_cronograma IS NULL) = (id_cxp_nomina IS NULL));
    END IF;
END $$;

CREATE INDEX IF NOT EXISTS idx_detnom_cxp ON tab_det_archivo_nomina(id_cxp_nomina);

-- Auditoría (fun_audit_trail ya existe en la base)
CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_det_cronopagos_nomina
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();

CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_det_cxp_nomina
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();

CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_enc_cxp_nomina
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();
