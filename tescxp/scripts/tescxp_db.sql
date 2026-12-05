-- (04-dic) Comprobantes contables: dependen de las tablas de abajo, se borran primero
DROP TABLE IF EXISTS tab_det_comprobantes_tescxp;
DROP TABLE IF EXISTS tab_enc_comprobantes_tescxp;
DROP TABLE IF EXISTS tab_pagos_contab_tescxp;
DROP TABLE IF EXISTS tab_tipos_pago_contab_tescxp;
DROP TABLE IF EXISTS tab_ctas_empresa_contab_tescxp;
DROP TABLE IF EXISTS tab_cuentas_contab_tescxp;

DROP TABLE IF EXISTS tab_inconsistencias_respuesta;
DROP TABLE IF EXISTS tab_descargas_archivo_plano;

DROP TABLE IF EXISTS tab_pagos_inversion;
DROP TABLE IF EXISTS tab_pagos_nomina;
DROP TABLE IF EXISTS tab_pagos_cxp;

DROP TABLE IF EXISTS tab_codigos_respuesta_banco;

DROP TABLE IF EXISTS tab_det_archivo_inversion;
DROP TABLE IF EXISTS tab_det_archivo_nomina;
DROP TABLE IF EXISTS tab_det_archivo_plano;

DROP TABLE IF EXISTS tab_enc_archivo_plano;

DROP TABLE IF EXISTS tab_det_cronopagos_nomina;
DROP TABLE IF EXISTS tab_det_cronopagos;
DROP TABLE IF EXISTS tab_enc_cronopagos;
DROP TABLE IF EXISTS tab_det_cxp_nomina;
DROP TABLE IF EXISTS tab_enc_cxp_nomina;

DROP TABLE IF EXISTS tab_cuotasxfactura;
DROP TABLE IF EXISTS tab_cuentasxpagar;
DROP TABLE IF EXISTS tab_bancoxprov;
DROP TABLE IF EXISTS tab_ctas_empresa;
DROP TABLE IF EXISTS tab_det_caja_menor;
DROP TABLE IF EXISTS tab_enc_caja_menor;
DROP TABLE IF EXISTS tab_pmtros_tescxp;


----------------------------------------------
-- MÓDULO DE TESORERIA
----------------------------------------------
--------------------------------------------
-- TABLA DE PARÁMETROS DE TESORERÍA Y CXP --
--------------------------------------------
-- TABLA 1: Parámetros de Tesorería
CREATE TABLE tab_pmtros_tescxp
(
    id_empresa	        VARCHAR(10)		    NOT NULL,													                                    -- Identificador de la empresa
    fec_diapago1        DECIMAL(1,0)        NOT NULL CHECK((fec_diapago1) >= 1 AND (fec_diapago1) <= 6) DEFAULT 1,                          -- Día #1 en el que la empresa decide pagar
    fec_diapago2        DECIMAL(1,0)        NOT NULL CHECK((fec_diapago2) >= 1 AND (fec_diapago2) <= 6) DEFAULT 3,                          -- Día #2 en el que la empresa decide pagar
    fec_diapago3        DECIMAL(1,0)        NOT NULL CHECK((fec_diapago3) >= 1 AND (fec_diapago3) <= 6) DEFAULT 5,                          -- Día #3 en el que la empresa decide pagar
    val_min_reembolso   DECIMAL(8,0)        NOT NULL CHECK((val_min_reembolso >= 0) AND (val_min_reembolso <= 99999999)) DEFAULT 0,         -- Valor mínimo de reembolso para crear otra caja menor
    ind_borrado         BOOLEAN             NOT NULL DEFAULT FALSE,                                                                         -- TRUE: Borrado lógico (Inactivo) / FALSE: Activo

    PRIMARY KEY         (id_empresa),
    FOREIGN KEY         (id_empresa)        REFERENCES tab_pmtros_grales(id_empresa)                                                                                                   
);

-------------------------
-- TABLA DE CAJA MENOR --
-------------------------
-- TABLA 2: Cajas Menores (fondos fijos asignados)
CREATE TABLE tab_enc_caja_menor
(
    id_caja_menor 		DECIMAL(10,0)		NOT NULL CHECK(id_caja_menor > 0 AND id_caja_menor <= 9999999999),				                    -- ID de caja (hasta 9,999,999,999)
    nom_caja_menor 		VARCHAR(50) 		NOT NULL CHECK(LENGTH(nom_caja_menor) >= 3 AND LENGTH(nom_caja_menor) <= 50) DEFAULT 'Caja Menor',  -- Nombre descriptivo
    monto_asignado 		DECIMAL(8,0) 		NOT NULL CHECK(monto_asignado >= 0 AND monto_asignado <= 99999999) DEFAULT 0,				        -- Fondo fijo asignado
    monto_disponible 	DECIMAL(8,0) 		NOT NULL CHECK(monto_disponible >= 0 AND monto_disponible <= 99999999),			                    -- Saldo disponible
    fecha_apertura 		DATE 				NOT NULL DEFAULT CURRENT_DATE,                                      								-- Fecha de creación (la app valida que no sea futura al abrir la caja)
    fecha_cierre 		DATE,																									                -- Fecha de cierre (NULL si está activa)
    ind_estado_caja_m 	BOOLEAN 			NOT NULL DEFAULT TRUE,																                -- TRUE = Activa / FALSE = Cerrada
	ind_borrado         BOOLEAN             NOT NULL DEFAULT FALSE,                                                                             -- TRUE: Borrado lógico (Inactivo) / FALSE: Activo
	
    PRIMARY KEY         (id_caja_menor),
	
    CONSTRAINT chk_caja_fechas              CHECK(fecha_cierre IS NULL OR fecha_cierre >= fecha_apertura),
    CONSTRAINT chk_caja_disponible          CHECK(monto_disponible <= monto_asignado)
);

----------------------------------------
-- TABLA DE MOVIMIENTOS DE CAJA MENOR --
----------------------------------------
-- TABLA 3: Movimientos de Caja Menor (ingresos y egresos)
CREATE TABLE tab_det_caja_menor
(
    id_caja_menor 		DECIMAL(10,0) 		NOT NULL CHECK(id_caja_menor > 0 AND id_caja_menor <= 9999999999),                          -- ID de caja (hasta 9,999,999,999)
    id_movimiento 		DECIMAL(10,0) 		NOT NULL CHECK(id_movimiento > 0 AND id_movimiento <= 9999999999),                          -- ID del movimiento hecho en la caja
    concepto 			VARCHAR(200) 		NOT NULL CHECK(LENGTH(concepto) > 0 AND LENGTH(concepto) <= 200) DEFAULT 'Sin especificar', -- Descripción del movimiento
    val_movimiento 		DECIMAL(8,0) 		NOT NULL CHECK(val_movimiento >= 1 AND val_movimiento <= 99999999) DEFAULT 1,               -- Valor del movimiento
    fecha_movimiento 	DATE 				NOT NULL DEFAULT CURRENT_DATE,                                                              -- Fecha del movimiento (se permite registro retroactivo: el soporte llega después del gasto)
    ind_estado 			DECIMAL(1,0) 		NOT NULL DEFAULT 1 CHECK((ind_estado >= 1) AND (ind_estado <= 3)),                          -- 1 = Pendiente, 2 = Aprobado, 3 = Reembolsado

    PRIMARY KEY         (id_caja_menor, id_movimiento),
    FOREIGN KEY         (id_caja_menor)     REFERENCES tab_enc_caja_menor(id_caja_menor)
);
-- Consultas tipo: "fecha es la que se realizó un movimiento en la caja menor"
CREATE INDEX IF NOT EXISTS idx_mov_caja_fecha ON tab_det_caja_menor(fecha_movimiento);

-- Consultas tipo: "movimientos que se hayan realizado en una caja menor en específico"
CREATE INDEX IF NOT EXISTS idx_mov_caja_caja ON tab_det_caja_menor(id_caja_menor);

------------------------------------
-- TABLA DE CUENTAS DE LA EMPRESA --
------------------------------------
-- TABLA 4: Cuentas de la empresa
CREATE TABLE tab_ctas_empresa
(
    id_empresa	        VARCHAR(10)		    NOT NULL,													                                    -- Identificador de la empresa                                              -- Identificador (NIT) de la empresa
    cta_empresa         VARCHAR(16)         NOT NULL CHECK(LENGTH(cta_empresa) >= 10 AND LENGTH(cta_empresa) <= 16) DEFAULT '0000000000',   -- Número de cuenta bancaria de la empresa
    id_banco            VARCHAR             NOT NULL,                                                                                           -- Identificador del banco
    ind_tipocuenta      BOOLEAN             NOT NULL DEFAULT FALSE,                                                                         -- TRUE = Corriente / FALSE = Ahorros
    ind_borrado         BOOLEAN             NOT NULL DEFAULT FALSE,                                                                         -- TRUE: Borrado lógico (Inactivo) / FALSE: Activo

    PRIMARY KEY         (id_empresa,cta_empresa),         
    FOREIGN KEY         (id_empresa)        REFERENCES tab_pmtros_grales(id_empresa),   
    FOREIGN KEY         (id_banco)          REFERENCES tab_bancos(id_banco)                                                                             
);

--------------------------------------------------
--        TABLA DE BANCOS POR PROVEEDORES       --
--------------------------------------------------
-- TABLA 5: Tabla de bancos por proveedores
CREATE TABLE IF NOT EXISTS tab_bancoxprov
(
    id_proveedor        VARCHAR(10)         NOT NULL CHECK(id_proveedor ~ '^[1-9][0-9]{7,9}$') DEFAULT '2222222222',                            -- Identificador (NIT) del proveedor
    cta_proveedor       VARCHAR(16)         NOT NULL CHECK(LENGTH(cta_proveedor) >= 10 AND LENGTH(cta_proveedor) <= 16) DEFAULT '0000000000',   -- Número de cuenta bancaria del proveedor
    id_banco            VARCHAR             NOT NULL,                                                                                           -- Identificador del banco 
    ind_tipocuenta      BOOLEAN             NOT NULL DEFAULT FALSE,                                                                             -- TRUE = Corriente / FALSE = Ahorros
    ind_borrado         BOOLEAN             NOT NULL DEFAULT FALSE,                                                                             -- TRUE: Borrado lógico (Inactivo) / FALSE: Activo

    PRIMARY KEY         (id_proveedor,cta_proveedor),                                                                                 
    FOREIGN KEY         (id_proveedor)      REFERENCES tab_proveedores(id_proveedor),
    FOREIGN KEY         (id_banco)          REFERENCES tab_bancos(id_banco)
);

--------------------------------
-- TABLA DE CUENTAS POR PAGAR --
--------------------------------
-- TABLA 6: Tabla de Cuentas por pagar
CREATE TABLE tab_cuentasxpagar
(
    id_factura          DECIMAL(8,0)        NOT NULL CHECK((id_factura) >= 1 AND (id_factura) <= 99999999),                                     -- Identificador de la factura
    id_proveedor        VARCHAR(10)         NOT NULL CHECK(id_proveedor ~ '^[1-9][0-9]{7,9}$') DEFAULT '2222222222',                            -- Identificador (NIT) del proveedor
    id_ordencompra      DECIMAL(6,0)        NOT NULL CHECK (id_ordencompra > 0),                                                                -- Orden de compra de la que viene la factura (obligatoria desde 04-dic-2026)
    fec_emision         DATE                NOT NULL DEFAULT CURRENT_DATE,                                                                      -- Fecha de emisión de la factura
    fec_vencimiento     DATE                NOT NULL CHECK (fec_vencimiento > fec_emision),                                                     -- FECHA DE PAGO FACTURA (FECHA EMISIÓN + DIAS DE PAGO)
    val_factura         DECIMAL(10,0)       NOT NULL CHECK((val_factura) >= 0 AND (val_factura) <= 9999999999),                                 -- Monto total de la factura
    val_saldo           DECIMAL(10,0)       NOT NULL CHECK((val_saldo >= 0) AND (val_saldo <= 9999999999)),                                     -- Valor restante para terminar de pagar la factura
    num_cuotas          DECIMAL(2,0)        NOT NULL CHECK((num_cuotas) >= 1 AND (num_cuotas) <= 99),                                           -- Número de cuotas totales en las que se acordó la factura
    ind_estado          BOOLEAN             NOT NULL DEFAULT FALSE,                                                                             -- TRUE = Pagado O FALSE = En deuda

    PRIMARY KEY         (id_factura),                                                                                           
    FOREIGN KEY         (id_proveedor)      REFERENCES tab_proveedores(id_proveedor),
    FOREIGN KEY         (id_ordencompra)    REFERENCES tab_enc_ordcomp(id_ordencompra)  
);
-- Consultas tipo: "facturas pendientes de un proveedor"
CREATE INDEX idx_facturas_proveedor         ON tab_cuentasxpagar(id_proveedor);

-- Consultas tipo: "cuánto se ha facturado contra esta orden de compra"
CREATE INDEX idx_facturas_ordencompra      ON tab_cuentasxpagar(id_ordencompra);

-- Consultas tipo: "facturas vencidas hoy"
CREATE INDEX idx_facturas_vencimiento       ON tab_cuentasxpagar(fec_vencimiento);

-- Consultas tipo: "todas las facturas pendientes"
CREATE INDEX idx_facturas_estado            ON tab_cuentasxpagar(ind_estado);

------------------------------
-- TABLA DE CUOTAS FACTURAS --
------------------------------
-- TABLA 7: Tabla de cuotas por facturas
CREATE TABLE tab_cuotasxfactura
(
    id_factura          DECIMAL(8,0)        NOT NULL CHECK((id_factura) >= 1 AND (id_factura) <= 99999999),                     -- Identificador de la factura
    id_cuota            DECIMAL(2,0)        NOT NULL CHECK((id_cuota) >= 1 AND (id_cuota) <= 99),                               -- Número de cuota de la factura
    fec_vencimiento     DATE 				NOT NULL,                                                                           -- Fecha en la que vence cada cuota
    val_cuota           DECIMAL(10,0)       NOT NULL CHECK((val_cuota) >= 0 AND (val_cuota) <= 9999999999),                     -- Monto total de la factura
    ind_pagada          BOOLEAN             NOT NULL DEFAULT FALSE,                                                             -- TRUE = Pagado / FALSE = Pendiente

    PRIMARY KEY(id_factura,id_cuota),
    FOREIGN KEY(id_factura)                 REFERENCES tab_cuentasxpagar(id_factura)  
);
-- Consultas tipo: "cuotas pendientes de esta factura"
CREATE INDEX idx_cuotas_pagada ON tab_cuotasxfactura(ind_pagada);

-- Consultas tipo: "cuotas que vencen esta semana"
CREATE INDEX idx_cuotas_vencimiento ON tab_cuotasxfactura(fec_vencimiento);

--------------------------------------------------------------------------------------------------------------------------------------
-- INTEGRACIÓN CON NÓMINA (modules/gehnom → Liquidar Nómina → "Enviar a Tesorería")
-- Requiere las columnas estado_pago, fec_pago e id_archivo_plano en tab_nomina
--
-- (cxp-nomina 30-nov) FLUJO NUEVO
--   1. Gestión Humana pulsa "Enviar a Tesorería" (fun_enviar_nomina_tesoreria):
--      se crea una CUENTA POR PAGAR DE NÓMINA (tablas 8 y 9), ya no un
--      archivo plano.
--   2. Tesorería la revisa en Cuentas por pagar → Nómina. Si algo está mal la
--      devuelve a Gestión Humana con un motivo (fun_devolver_cxp_nomina).
--   3. Tesorería la incluye en un cronograma de pagos (tabla 12).
--   4. Desde el cronograma se genera el archivo plano de esa nómina
--      (fun_crear_archivo_nomina): sus líneas van en tab_det_archivo_nomina
--      (tabla 15), igual que antes, y la respuesta del banco en tab_pagos_nomina.
--------------------------------------------------------------------------------------------------------------------------------------
-- TABLA 8: ENCABEZADO DE LA CUENTA POR PAGAR DE NÓMINA
--------------------------------------------------------------------------------------------------------------------------------------
-- Un registro por cada envío de Gestión Humana. Un periodo puede tener varios:
-- el primero (num_envio = 1) y los reenvíos de empleados que el banco rechazó o
-- de una cuenta por pagar que Tesorería devolvió.
-- El estado NO se guarda: lo calcula fun_estado_cxp_nomina a partir del
-- cronograma, el archivo plano y la respuesta del banco. Solo la devolución
-- se guarda aquí (con quién, cuándo y por qué).
CREATE TABLE tab_enc_cxp_nomina
(
    id_cxp_nomina           DECIMAL(10,0)   NOT NULL CHECK(id_cxp_nomina > 0 AND id_cxp_nomina <= 9999999999),          -- Identificador de la cuenta por pagar de nómina
    nom_cxp_nomina          VARCHAR(30)     NOT NULL CHECK(LENGTH(nom_cxp_nomina) >= 3),                                -- NOMINA_2026_11_P2 (y _R2, _R3... en los reenvíos)
    ano_nomina              DECIMAL(4,0)    NOT NULL,                                                                   -- Periodo de nómina
    mes_nomina              DECIMAL(2,0)    NOT NULL CHECK(mes_nomina BETWEEN 1 AND 12),
    val_periodo             DECIMAL(1,0)    NOT NULL CHECK(val_periodo IN (1, 2)),                                      -- 1 = primera quincena, 2 = segunda
    num_envio               DECIMAL(2,0)    NOT NULL DEFAULT 1 CHECK(num_envio >= 1),                                   -- 1 = primer envío del periodo, 2, 3... = reenvíos
    cant_empleados          DECIMAL(5,0)    NOT NULL CHECK(cant_empleados > 0),                                         -- "Foto" del envío: empleados
    val_total               DECIMAL(10,0)   NOT NULL CHECK(val_total > 0 AND val_total <= 9999999999),                  -- "Foto" del envío: suma de los netos
    fec_envio               TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,                             -- Cuándo la envió Gestión Humana
    id_usuario_envio        VARCHAR,                                                                                    -- Quién la envió (fun_usuario_erp)
    ind_devuelta            BOOLEAN         NOT NULL DEFAULT FALSE,                                                     -- TRUE: Tesorería la devolvió a Gestión Humana
    fec_devolucion          TIMESTAMP WITHOUT TIME ZONE,                                                                -- Cuándo se devolvió
    id_usuario_devolucion   VARCHAR,                                                                                    -- Quién la devolvió
    obs_devolucion          VARCHAR(200),                                                                               -- Motivo de la devolución

    PRIMARY KEY (id_cxp_nomina),
    CONSTRAINT chk_cxp_nomina_devolucion CHECK (ind_devuelta = FALSE OR (fec_devolucion IS NOT NULL AND obs_devolucion IS NOT NULL))
);
-- Consultas tipo: "¿qué envíos tiene esta quincena?"
CREATE INDEX idx_cxp_nomina_periodo ON tab_enc_cxp_nomina(ano_nomina, mes_nomina, val_periodo);

--------------------------------------------------------------------------------------------------------------------------------------
-- TABLA 9: DETALLE DE LA CUENTA POR PAGAR DE NÓMINA (un empleado por línea)
--------------------------------------------------------------------------------------------------------------------------------------
-- Guarda una COPIA de los datos bancarios del día del envío (igual que
-- tab_det_archivo_nomina): el archivo plano se arma con esta copia, así lo que
-- se paga es exactamente lo que envió Gestión Humana.
-- Si Tesorería devuelve la cuenta por pagar, sus líneas se borran (el
-- encabezado queda con la foto, el motivo y la auditoría): así Gestión Humana
-- puede volver a liquidar el periodo.
CREATE TABLE tab_det_cxp_nomina
(
    id_cxp_nomina       DECIMAL(10,0)   NOT NULL,
    ano_nomina          DECIMAL(4,0)    NOT NULL,
    mes_nomina          DECIMAL(2,0)    NOT NULL CHECK(mes_nomina BETWEEN 1 AND 12),
    val_periodo         DECIMAL(1,0)    NOT NULL CHECK(val_periodo IN (1, 2)),
    id_empleado         VARCHAR(10)     NOT NULL,
    id_tipo             VARCHAR(5)      NOT NULL CHECK(id_tipo ~ '^[A-Z]{2,5}$'),                       -- Tipo de documento del empleado
    nom_empleado        VARCHAR(100)    NOT NULL CHECK(LENGTH(nom_empleado) >= 3),                      -- Nombres + apellidos
    id_banco            VARCHAR         NOT NULL,                                                       -- Banco de destino
    ind_tipocuenta      BOOLEAN         NOT NULL DEFAULT FALSE,                                         -- TRUE = Corriente / FALSE = Ahorros
    num_cuenta          VARCHAR(20)     NOT NULL CHECK(num_cuenta ~ '^[0-9]{6,20}$'),                   -- Cuenta de destino
    val_a_pagar         NUMERIC(10,0)   NOT NULL CHECK(val_a_pagar > 0),                                -- val_neto de tab_nomina

    PRIMARY KEY (id_cxp_nomina, id_empleado),
    FOREIGN KEY (id_cxp_nomina)                                     REFERENCES tab_enc_cxp_nomina(id_cxp_nomina),
    FOREIGN KEY (ano_nomina, mes_nomina, val_periodo, id_empleado)  REFERENCES tab_nomina(ano_nomina, mes_nomina, val_periodo, id_empleado),
    FOREIGN KEY (id_banco)                                          REFERENCES tab_bancos(id_banco)
);
-- Consultas tipo: "¿en qué cuentas por pagar ha ido este empleado en esta quincena?"
CREATE INDEX idx_detcxpnom_empleado ON tab_det_cxp_nomina(ano_nomina, mes_nomina, val_periodo, id_empleado);

------------------------------------------------
-- TABLA DE ENCABEZADO DE CRONOGRAMA DE PAGOS --
------------------------------------------------
-- TABLA 10: Tabla de encabezado cronograma de pagos
CREATE TABLE tab_enc_cronopagos
(
    id_cronograma       DECIMAL(10,0) 		NOT NULL CHECK((id_cronograma) >= 0 AND (id_cronograma) <= 9999999999),             -- Identificador del cronograma
    nom_cronograma      VARCHAR(30)         NOT NULL CHECK(LENGTH(nom_cronograma) >= 3 AND (LENGTH(nom_cronograma) <= 30)) DEFAULT 'Cronograma de pago',   -- Nombre del cronograma de pago
    fec_programacion    DATE                NOT NULL,                                                                           -- Fecha para la cual se planificó pagar dicho cronograma (la app valida que sea futura al crearlo)
    total_a_pagar       DECIMAL(10,0)       NOT NULL CHECK((total_a_pagar) >= 0 AND (total_a_pagar) <= 9999999999),             -- Monto total a pagar por ese cronograma
    ind_estado          BOOLEAN             NOT NULL DEFAULT FALSE,                                                             -- TRUE = Pagado / FALSE = Pendiente
	ind_borrado         BOOLEAN             NOT NULL DEFAULT FALSE,                                                             -- TRUE: Borrado lógico (Inactivo) / FALSE: Activo

    PRIMARY KEY(id_cronograma)
);
-- Consultas tipo: "fecha en las que se va a realizar un cronograma"
CREATE INDEX idx_crono_fec_prog ON tab_enc_cronopagos(fec_programacion);

-- Consultas tipo: "cronogramas pendientes o pagados"
CREATE INDEX idx_crono_estado   ON tab_enc_cronopagos(ind_estado);

---------------------------------------------
-- TABLA DE DETALLE DE CRONOGRAMA DE PAGOS --
---------------------------------------------
-- TABLA 11: Tabla de detalle de cronograma de pagos
CREATE TABLE tab_det_cronopagos
(
    id_cronograma       DECIMAL(10,0) 		NOT NULL CHECK((id_cronograma) >= 0 AND (id_cronograma) <= 9999999999),             						   -- Identificador del cronograma
	id_factura          DECIMAL(8,0)        NOT NULL CHECK((id_factura) >= 1 AND (id_factura) <= 99999999),                     						   -- Identificador de la factura
    id_cuota            DECIMAL(2,0)        NOT NULL CHECK((id_cuota) >= 1 AND (id_cuota) <= 99),                              						       -- Número de cuota que se va a pagar en el cronograma
    val_a_pagar         DECIMAL(10,0)       NOT NULL CHECK((val_a_pagar) >= 0 AND (val_a_pagar) <= 9999999999),                                            -- Monto a pagar por cada cuota factura

    PRIMARY KEY(id_cronograma,id_factura,id_cuota),
    FOREIGN KEY(id_cronograma)              REFERENCES tab_enc_cronopagos(id_cronograma),
    FOREIGN KEY(id_factura,id_cuota)        REFERENCES tab_cuotasxfactura(id_factura,id_cuota)
    -- Sin UNIQUE (id_factura, id_cuota): una cuota que el banco RECHAZÓ se
    -- programa en un cronograma nuevo. fun_insert_det_cronopagos valida que no
    -- esté en otro cronograma salvo que allí haya sido rechazada.
);
-- Consultas tipo: "¿en qué cronogramas ha estado esta cuota?"
CREATE INDEX idx_det_cronopagos_cuota ON tab_det_cronopagos(id_factura, id_cuota);

--------------------------------------------------------------------------------------------------------------------------------------
-- TABLA 12: NÓMINAS PROGRAMADAS EN UN CRONOGRAMA DE PAGOS
--------------------------------------------------------------------------------------------------------------------------------------
-- Una cuenta por pagar de nómina entra completa a un cronograma (no por
-- empleado) y a uno solo (UNIQUE). Los empleados que el banco rechace no se
-- reprograman: Gestión Humana corrige la cuenta y los reenvía, y eso crea una
-- cuenta por pagar nueva (_R2) que va en otro cronograma.
-- total_a_pagar del cronograma suma tab_det_cronopagos + esta tabla
-- (trg_calcular_total_cronograma).
CREATE TABLE tab_det_cronopagos_nomina
(
    id_cronograma       DECIMAL(10,0)   NOT NULL CHECK(id_cronograma >= 0 AND id_cronograma <= 9999999999),
    id_cxp_nomina       DECIMAL(10,0)   NOT NULL,
    val_a_pagar         DECIMAL(10,0)   NOT NULL CHECK(val_a_pagar > 0 AND val_a_pagar <= 9999999999),          -- val_total de la cuenta por pagar

    PRIMARY KEY (id_cronograma, id_cxp_nomina),
    FOREIGN KEY (id_cronograma)  REFERENCES tab_enc_cronopagos(id_cronograma),
    FOREIGN KEY (id_cxp_nomina)  REFERENCES tab_enc_cxp_nomina(id_cxp_nomina),

    CONSTRAINT uq_cxp_nomina_programada UNIQUE (id_cxp_nomina)
);

------------------------------------------
-- TABLA DE ENCABEZADO DE ARCHIVO PLANO --
------------------------------------------
-- TABLA 13: Tabla de encabezado de archivo plano
CREATE TABLE tab_enc_archivo_plano 
(
    id_archivo_plano      DECIMAL(10,0) NOT NULL CHECK((id_archivo_plano) >= 0 AND (id_archivo_plano) <= 9999999999),                       -- Identificador del archivo plano
    nom_archivo           VARCHAR(30)   NOT NULL CHECK(LENGTH(nom_archivo) >= 3 AND (LENGTH(nom_archivo) <= 30)) DEFAULT 'archivo_plano',   -- Nombre del archivo plano
    id_empresa	          VARCHAR(10)	NOT NULL,													                                        -- Identificador de la empresa
    nom_empresa	          VARCHAR       NOT NULL CHECK(LENGTH(nom_empresa) >= 5 AND LENGTH(nom_empresa) <= 60),                             -- Nombre de la empresa
    id_banco              VARCHAR       NOT NULL,                                                                                           -- Identificador del banco
    ind_tipocuenta        BOOLEAN       NOT NULL DEFAULT FALSE,                                                                             -- TRUE = Corriente / FALSE = Ahorros
    cta_empresa           VARCHAR(16)   NOT NULL CHECK(LENGTH(cta_empresa) >= 10 AND LENGTH(cta_empresa) <= 16),                            -- Número de cuenta bancaria de la empresa de la cuál va a salir el dinero
    fecha_aplicacion      DATE          NOT NULL DEFAULT CURRENT_DATE,
    fec_generacion        DATE,                                                                                                             -- Fecha de generación del archivo(NULL Si no se ha creado)
    ind_generado          BOOLEAN       NOT NULL DEFAULT FALSE,                                                                             -- Indicador de generado del archivo
    cant_lineas_gen       DECIMAL(5,0),                                                                                                     -- "Foto": cantidad de pagos en la primera descarga (NULL si no se ha descargado)
    val_total_gen         DECIMAL(14,0),                                                                                                    -- "Foto": suma de los pagos en la primera descarga (se compara con el portal del banco)

    PRIMARY KEY(id_archivo_plano),
    FOREIGN KEY(id_empresa,cta_empresa)     REFERENCES tab_ctas_empresa(id_empresa,cta_empresa),
    FOREIGN KEY(id_banco)                   REFERENCES tab_bancos(id_banco)
);
-- Consultas tipo: "archivos planos que se hayan generado o no"
CREATE INDEX idx_archplano_generado ON tab_enc_archivo_plano(ind_generado);

------------------------------------
-- TABLA DE DETALLE ARCHIVO PLANO --
------------------------------------
-- TABLA 14: Tabla de detalle de archivo plano
CREATE TABLE tab_det_archivo_plano 
(
    id_archivo_plano            DECIMAL(10,0)  NOT NULL CHECK((id_archivo_plano) >= 0 AND (id_archivo_plano) <= 9999999999),    -- Identificador del archivo plano
    id_cronograma               DECIMAL(10,0)  NOT NULL CHECK((id_cronograma) >= 0 AND (id_cronograma) <= 9999999999),          -- Identificador del cronograma
    id_factura                  DECIMAL(8,0)   NOT NULL CHECK((id_factura) >= 1 AND (id_factura) <= 99999999),                  -- Identificador de la factura
    id_cuota                    DECIMAL(2,0)   NOT NULL CHECK((id_cuota) >= 1 AND (id_cuota) <= 99),                            -- Número de cuota que se va a pagar en el cronograma
    -- ID FACTURA E ID CUOTA NO SE VE REFLEJADO EN EL ARCHIVO PLANO PORQUE AL BANCO NO LE INTERESA SABER ESTO PARA PAGAR, SOLO ESTÁ AGREGADO
    -- PODER TENER EL CONTROL DE LAS FACTURAS AÑADIDAS AL ARCHIVO PLANO.

    id_tipo        		        VARCHAR(5)     NOT NULL CHECK(id_tipo ~ '^[A-Z]{2,5}$'),                                   --  tipo de documento
    id_proveedor                VARCHAR(10)    NOT NULL CHECK(id_proveedor ~ '^[A-Z0-9]{7,10}$'),                                                                               -- Identificador del proveedor (ID empresa)
    nom_tercero			        VARCHAR	       NOT NULL CHECK(LENGTH(nom_tercero) >= 4 AND LENGTH(nom_tercero) <= 50),	    --  nombre del tercero
    id_banco                    VARCHAR        NOT NULL,                                                                                           -- Identificador del banco
    ind_tipocuenta              BOOLEAN        NOT NULL DEFAULT FALSE,                                                                             -- TRUE = Corriente / FALSE = Ahorros
    cta_proveedor               VARCHAR(16)    NOT NULL CHECK(LENGTH(cta_proveedor) >= 10 AND LENGTH(cta_proveedor) <= 16),   -- Número de cuenta de destino para pagar
    val_a_pagar                 NUMERIC(10,0)  NOT NULL CHECK((val_a_pagar) > 0 ),  
    concepto                    VARCHAR(80),

    PRIMARY KEY(id_archivo_plano,id_cronograma,id_factura,id_cuota),
    FOREIGN KEY(id_archivo_plano)                   REFERENCES tab_enc_archivo_plano(id_archivo_plano),
    FOREIGN KEY(id_cronograma,id_factura,id_cuota)  REFERENCES tab_det_cronopagos(id_cronograma,id_factura,id_cuota),
    FOREIGN KEY(id_proveedor,cta_proveedor)         REFERENCES tab_bancoxprov(id_proveedor,cta_proveedor),
    FOREIGN KEY(id_banco)                           REFERENCES tab_bancos(id_banco)
    -- Sin UNIQUE (id_factura, id_cuota): una cuota RECHAZADA puede ir a otro archivo
    -- plano. fun_insert_det_archivo_plano valida que no esté en otro archivo vigente.
);
-- Consultas tipo: "¿en qué archivos planos ha estado esta cuota?"
CREATE INDEX idx_detarch_cuota ON tab_det_archivo_plano(id_factura, id_cuota);

--------------------------------------------------------------------------------------------------------------------------------------
-- TABLA 15: DETALLE DEL ARCHIVO PLANO DE NÓMINA
--------------------------------------------------------------------------------------------------------------------------------------
-- Una línea por empleado. Igual que tab_det_archivo_plano, guarda una COPIA
-- de los datos bancarios (sale de tab_det_cxp_nomina, la copia del día del
-- envío): si después cambian en tab_empleados, el archivo sigue reflejando lo
-- que se mandó al banco.
-- (cxp-nomina 30-nov) id_cronograma e id_cxp_nomina: de qué cronograma y de
-- qué cuenta por pagar sale cada línea. Solo quedan en NULL en los archivos
-- que Nómina enviaba directo antes de este cambio.
CREATE TABLE tab_det_archivo_nomina
(
    id_archivo_plano    DECIMAL(10,0)   NOT NULL CHECK(id_archivo_plano >= 0 AND id_archivo_plano <= 9999999999),
    ano_nomina          DECIMAL(4,0)    NOT NULL,
    mes_nomina          DECIMAL(2,0)    NOT NULL CHECK(mes_nomina BETWEEN 1 AND 12),
    val_periodo         DECIMAL(1,0)    NOT NULL CHECK(val_periodo IN (1, 2)),
    id_empleado         VARCHAR(10)     NOT NULL,
    id_tipo             VARCHAR(5)      NOT NULL CHECK(id_tipo ~ '^[A-Z]{2,5}$'),                       -- Tipo de documento del empleado
    nom_empleado        VARCHAR(100)    NOT NULL CHECK(LENGTH(nom_empleado) >= 3),                      -- Nombres + apellidos
    id_banco            VARCHAR         NOT NULL,                                                       -- Banco de destino
    ind_tipocuenta      BOOLEAN         NOT NULL DEFAULT FALSE,                                         -- TRUE = Corriente / FALSE = Ahorros
    num_cuenta          VARCHAR(20)     NOT NULL CHECK(num_cuenta ~ '^[0-9]{6,20}$'),                   -- Cuenta de destino
    val_a_pagar         NUMERIC(10,0)   NOT NULL CHECK(val_a_pagar > 0),                                -- val_neto de tab_nomina
    concepto            VARCHAR(80),
    id_cronograma       DECIMAL(10,0),                                                                  -- (cxp-nomina 30-nov) Cronograma del que sale
    id_cxp_nomina       DECIMAL(10,0),                                                                  -- (cxp-nomina 30-nov) Cuenta por pagar de nómina

    PRIMARY KEY (id_archivo_plano, ano_nomina, mes_nomina, val_periodo, id_empleado),
    FOREIGN KEY (id_archivo_plano)                                  REFERENCES tab_enc_archivo_plano(id_archivo_plano),
    FOREIGN KEY (ano_nomina, mes_nomina, val_periodo, id_empleado)  REFERENCES tab_nomina(ano_nomina, mes_nomina, val_periodo, id_empleado),
    FOREIGN KEY (id_banco)                                          REFERENCES tab_bancos(id_banco),
    FOREIGN KEY (id_cronograma, id_cxp_nomina)                      REFERENCES tab_det_cronopagos_nomina(id_cronograma, id_cxp_nomina),
    FOREIGN KEY (id_cxp_nomina, id_empleado)                        REFERENCES tab_det_cxp_nomina(id_cxp_nomina, id_empleado),
    CONSTRAINT chk_detnom_origen CHECK ((id_cronograma IS NULL) = (id_cxp_nomina IS NULL))
);
-- Consultas tipo: "¿en qué archivos ha ido este empleado en esta quincena?"
CREATE INDEX idx_detnom_empleado ON tab_det_archivo_nomina(ano_nomina, mes_nomina, val_periodo, id_empleado);
-- Consultas tipo: "¿en qué archivo está esta cuenta por pagar de nómina?"
CREATE INDEX idx_detnom_cxp ON tab_det_archivo_nomina(id_cxp_nomina);

--------------------------------------------------------------------------------------------------------------------------------------
-- INTEGRACIÓN CON EL ÁREA FINANCIERA (pago de inversiones)
-- Financiero envía sus cuotas aprobadas con fun_enviar_inversiones_tesoreria.
-- El ENCABEZADO es el normal (tab_enc_archivo_plano, sin columnas extra): lo
-- que distingue un archivo de inversiones es que sus líneas están aquí.
-- Requiere tab_cuotas_inversion (módulo Financiero, con estado_pago, fec_pago
-- e id_archivo_plano) y los datos bancarios en tab_inversores: este script se
-- corre DESPUÉS del de Financiero.
--------------------------------------------------------------------------------------------------------------------------------------
-- TABLA 16: DETALLE DEL ARCHIVO PLANO DE INVERSIONES
--------------------------------------------------------------------------------------------------------------------------------------
-- Una línea por cuota. Igual que tab_det_archivo_nomina, guarda una COPIA de
-- los datos bancarios del día del envío: si después cambian en
-- tab_inversores, el archivo sigue reflejando lo que se mandó al banco.
CREATE TABLE tab_det_archivo_inversion
(
    id_archivo_plano    DECIMAL(10,0)   NOT NULL CHECK(id_archivo_plano >= 0 AND id_archivo_plano <= 9999999999),
    id_proyecto         VARCHAR         NOT NULL,
    id_inversor         VARCHAR(10)     NOT NULL,
    id_cuota            DECIMAL(3,0)    NOT NULL,
    id_tipo             VARCHAR(5)      NOT NULL CHECK(id_tipo ~ '^[A-Z]{2,5}$'),                       -- Tipo de documento del inversor
    nom_inversor        VARCHAR(100)    NOT NULL CHECK(LENGTH(nom_inversor) >= 3),
    id_banco            VARCHAR         NOT NULL,                                                       -- Banco de destino
    ind_tipocuenta      BOOLEAN         NOT NULL DEFAULT FALSE,                                         -- TRUE = Corriente / FALSE = Ahorros
    num_cuenta          VARCHAR(20)     NOT NULL CHECK(num_cuenta ~ '^[0-9]{6,20}$'),                   -- Cuenta de destino
    val_a_pagar         NUMERIC(10,0)   NOT NULL CHECK(val_a_pagar > 0),                                -- val_neto de tab_cuotas_inversion
    concepto            VARCHAR(80),

    PRIMARY KEY (id_archivo_plano, id_proyecto, id_inversor, id_cuota),
    FOREIGN KEY (id_archivo_plano)                      REFERENCES tab_enc_archivo_plano(id_archivo_plano),
    FOREIGN KEY (id_proyecto, id_inversor, id_cuota)    REFERENCES tab_cuotas_inversion(id_proyecto, id_inversor, id_cuota),
    FOREIGN KEY (id_banco)                              REFERENCES tab_bancos(id_banco)
);
-- Consultas tipo: "¿en qué archivos ha ido esta cuota?"
CREATE INDEX idx_detinv_cuota ON tab_det_archivo_inversion(id_proyecto, id_inversor, id_cuota);

-------------------------------------
-- TABLA DE MOTIVOS DE RECHAZO     --
-------------------------------------
-- TABLA 17: Catálogo de respuestas de bancos. Lo usa tab_pagos
-- ind_borrado permite dar de baja un motivo sin romper los registros históricos.
CREATE TABLE tab_codigos_respuesta_banco
(
    id_codigo       		VARCHAR(10)  NOT NULL CHECK(LENGTH(id_codigo) >= 1 AND LENGTH(id_codigo) <= 10),   -- Código que devuelve el banco
	id_banco                VARCHAR      NOT NULL,
    des_motivo              VARCHAR(100) NOT NULL CHECK(LENGTH(des_motivo) >= 3),               -- Descripción del motivo
    ind_borrado             BOOLEAN      NOT NULL DEFAULT FALSE,                                -- TRUE: Borrado lógico (Inactivo) / FALSE: Activo

    PRIMARY KEY (id_codigo,id_banco),
	FOREIGN KEY (id_banco)                REFERENCES tab_bancos(id_banco)
);

-----------------------
-- TABLA DE PAGOS    --
-----------------------
-- TABLA 18: registra cada intento de pago de una CUOTA DE FACTURA (aprobado o
-- rechazado). 
-- Nunca se borra un intento rechazado.
-- Alcance: aquí van únicamente los pagos de cuotas. Caja menor y sus
-- reembolsos NO entran a esta tabla (ver tab_det_caja_menor).
-- estado_pago: 1 = PENDIENTE, 2 = APROBADO, 3 = RECHAZADO.
-- Al aprobar, fun_insert_pagos_cxp / fun_update_pagos_cxp marcan la cuota como
-- pagada y cierran el cronograma; los triggers descuentan los saldos.
CREATE TABLE tab_pagos_cxp
(
    id_pago             DECIMAL(10,0) NOT NULL CHECK(id_pago >= 1 AND id_pago <= 9999999999),
    id_factura          DECIMAL(8,0)  NOT NULL,
    id_cuota            DECIMAL(2,0)  NOT NULL,
    id_archivo_plano    DECIMAL(10,0) NOT NULL,
	id_cronograma       DECIMAL(10,0) NOT NULL,
    fec_pago            DATE          NOT NULL DEFAULT CURRENT_DATE,                                    -- un pago se registra cuando ya ocurrió; la app valida que no sea futura al registrarlo
    val_pago            DECIMAL(10,0) NOT NULL CHECK(val_pago > 0 AND val_pago <= 9999999999),
    estado_pago         DECIMAL(1,0)  NOT NULL DEFAULT 1 CHECK(estado_pago IN (1,2,3)),
    id_codigo       	VARCHAR(10)   NOT NULL CHECK(LENGTH(id_codigo) >= 1 AND LENGTH(id_codigo) <= 10),   -- Código que devuelve el banco
	id_banco            VARCHAR       NOT NULL,                                                         -- Banco que respondió (el de la cuenta de origen del archivo plano)

    PRIMARY KEY (id_pago),
    FOREIGN KEY (id_factura, id_cuota)                                  REFERENCES tab_cuotasxfactura(id_factura, id_cuota),
    FOREIGN KEY (id_archivo_plano,id_cronograma,id_factura,id_cuota)    REFERENCES tab_det_archivo_plano(id_archivo_plano,id_cronograma,id_factura,id_cuota),
    FOREIGN KEY (id_codigo, id_banco)                                   REFERENCES tab_codigos_respuesta_banco(id_codigo, id_banco)
);
-- Una cuota solo puede tener UN pago APROBADO. El índice es parcial a propósito:
-- los intentos RECHAZADOS no cuentan, así una cuota se puede reintentar las veces
-- que haga falta, pero aprobarse una sola vez.
CREATE UNIQUE INDEX uq_pago_aprobado_cuota ON tab_pagos_cxp(id_factura, id_cuota) WHERE estado_pago = 2;

--------------------------------------------------------------------------------------------------------------------------------------
-- TABLA 19: PAGOS DE NÓMINA (respuesta del banco por empleado)
--------------------------------------------------------------------------------------------------------------------------------------
-- Mismo modelo que tab_pagos_cxp: cada intento queda registrado (aprobado o
-- rechazado) y nunca se borra un rechazo.
-- estado_pago: 1 = PENDIENTE, 2 = APROBADO, 3 = RECHAZADO.
CREATE TABLE tab_pagos_nomina
(
    id_pago_nomina      DECIMAL(10,0)   NOT NULL CHECK(id_pago_nomina >= 1 AND id_pago_nomina <= 9999999999),
    id_archivo_plano    DECIMAL(10,0)   NOT NULL,
    ano_nomina          DECIMAL(4,0)    NOT NULL,
    mes_nomina          DECIMAL(2,0)    NOT NULL,
    val_periodo         DECIMAL(1,0)    NOT NULL,
    id_empleado         VARCHAR(10)     NOT NULL,
    fec_pago            DATE            NOT NULL DEFAULT CURRENT_DATE,
    val_pago            DECIMAL(10,0)   NOT NULL CHECK(val_pago > 0 AND val_pago <= 9999999999),
    estado_pago         DECIMAL(1,0)    NOT NULL DEFAULT 1 CHECK(estado_pago IN (1, 2, 3)),
    id_codigo           VARCHAR(10)     NOT NULL CHECK(LENGTH(id_codigo) >= 1 AND LENGTH(id_codigo) <= 10),
    id_banco            VARCHAR         NOT NULL,                                                       -- Banco que respondió (el de la cuenta de origen)

    PRIMARY KEY (id_pago_nomina),
    FOREIGN KEY (id_archivo_plano, ano_nomina, mes_nomina, val_periodo, id_empleado)
                REFERENCES tab_det_archivo_nomina(id_archivo_plano, ano_nomina, mes_nomina, val_periodo, id_empleado),
    FOREIGN KEY (id_codigo, id_banco) REFERENCES tab_codigos_respuesta_banco(id_codigo, id_banco)
);
-- Un empleado solo puede tener UN pago APROBADO por periodo (los rechazos no cuentan).
CREATE UNIQUE INDEX uq_pago_nomina_aprobado
    ON tab_pagos_nomina(ano_nomina, mes_nomina, val_periodo, id_empleado) WHERE estado_pago = 2;

--------------------------------------------------------------------------------------------------------------------------------------
-- TABLA 20: PAGOS DE INVERSIONES (respuesta del banco por cuota)
--------------------------------------------------------------------------------------------------------------------------------------
-- Mismo modelo que tab_pagos_cxp y tab_pagos_nomina: cada intento queda
-- registrado (aprobado o rechazado) y nunca se borra un rechazo.
-- estado_pago: 1 = PENDIENTE, 2 = APROBADO, 3 = RECHAZADO.
CREATE TABLE tab_pagos_inversion
(
    id_pago_inversion   DECIMAL(10,0)   NOT NULL CHECK(id_pago_inversion >= 1 AND id_pago_inversion <= 9999999999),
    id_archivo_plano    DECIMAL(10,0)   NOT NULL,
    id_proyecto         VARCHAR         NOT NULL,
    id_inversor         VARCHAR(10)     NOT NULL,
    id_cuota            DECIMAL(3,0)    NOT NULL,
    fec_pago            DATE            NOT NULL DEFAULT CURRENT_DATE,
    val_pago            DECIMAL(10,0)   NOT NULL CHECK(val_pago > 0 AND val_pago <= 9999999999),
    estado_pago         DECIMAL(1,0)    NOT NULL DEFAULT 1 CHECK(estado_pago IN (1, 2, 3)),
    id_codigo           VARCHAR(10)     NOT NULL CHECK(LENGTH(id_codigo) >= 1 AND LENGTH(id_codigo) <= 10),
    id_banco            VARCHAR         NOT NULL,                                                       -- Banco que respondió (el de la cuenta de origen)

    PRIMARY KEY (id_pago_inversion),
    FOREIGN KEY (id_archivo_plano, id_proyecto, id_inversor, id_cuota)
                REFERENCES tab_det_archivo_inversion(id_archivo_plano, id_proyecto, id_inversor, id_cuota),
    FOREIGN KEY (id_codigo, id_banco) REFERENCES tab_codigos_respuesta_banco(id_codigo, id_banco)
);
-- Una cuota solo puede tener UN pago APROBADO (los rechazos no cuentan).
CREATE UNIQUE INDEX uq_pago_inversion_aprobado
    ON tab_pagos_inversion(id_proyecto, id_inversor, id_cuota) WHERE estado_pago = 2;

--------------------------------------------------------------------------------------------------------------------------------------
-- TABLA 21: BITÁCORA DE DESCARGAS DEL ARCHIVO PLANO
--------------------------------------------------------------------------------------------------------------------------------------
-- Cada descarga queda registrada (la primera y las siguientes) con usuario,
-- IP, fecha y hora. La llena fun_registrar_descarga_archivo; no se puede
-- modificar ni borrar (trg_descargas_solo_insert en triggers_tescxp.sql).
CREATE TABLE tab_descargas_archivo_plano
(
    id_descarga         BIGSERIAL       NOT NULL,                                                       -- Identificador de la descarga
    id_archivo_plano    DECIMAL(10,0)   NOT NULL,                                                       -- Archivo descargado
    num_descarga        DECIMAL(5,0)    NOT NULL CHECK(num_descarga >= 1),                              -- 1 = primera descarga, 2 = segunda...
    id_usuario          VARCHAR,                                                                        -- Usuario del ERP que lo descargó
    ip_conexion         VARCHAR(45),                                                                    -- IP desde donde se descargó
    fec_descarga        TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,                 -- Fecha y hora de la descarga
    cant_lineas         DECIMAL(5,0)    NOT NULL,                                                       -- Cantidad de pagos en ESTA descarga
    val_total           DECIMAL(14,0)   NOT NULL,                                                       -- Suma de los pagos en ESTA descarga
    ind_coincide        BOOLEAN         NOT NULL DEFAULT TRUE,                                          -- FALSE si no coincide con la "foto" de la primera descarga

    PRIMARY KEY (id_descarga),
    FOREIGN KEY (id_archivo_plano) REFERENCES tab_enc_archivo_plano(id_archivo_plano)
);
CREATE INDEX idx_descargas_archivo ON tab_descargas_archivo_plano(id_archivo_plano, fec_descarga);

--------------------------------------------------------------------------------------------------------------------------------------
-- TABLA 22: INCONSISTENCIAS EN LA RESPUESTA DEL BANCO
--------------------------------------------------------------------------------------------------------------------------------------
-- Una fila por línea de la respuesta del banco cuya cuenta, valor o documento
-- no coincide con lo registrado en el ERP (o por archivo, si el total que
-- respondió el banco supera la "foto"). Esa línea NO se da por pagada: es la
-- "alerta roja" de Historial de pagos. No se puede modificar ni borrar.
CREATE TABLE tab_inconsistencias_respuesta
(
    id_inconsistencia   BIGSERIAL       NOT NULL,                                                       -- Identificador de la inconsistencia
    id_archivo_plano    DECIMAL(10,0)   NOT NULL,                                                       -- Archivo al que pertenece la línea
    num_linea           DECIMAL(5,0)    NOT NULL,                                                       -- Consecutivo de la línea (0 = todo el archivo)
    nom_beneficiario    VARCHAR(80),                                                                    -- Proveedor, empleado o inversor de esa línea
    nom_campo           VARCHAR(20)     NOT NULL CHECK(nom_campo IN ('CUENTA', 'VALOR', 'DOCUMENTO', 'TOTAL')),  -- Dato que no coincide
    val_banco           VARCHAR(40),                                                                    -- Lo que dice la respuesta del banco
    val_erp             VARCHAR(40),                                                                    -- Lo que tenía registrado el ERP
    estado_respuesta    VARCHAR(10),                                                                    -- APROBADO / RECHAZADO según el banco
    id_usuario          VARCHAR,                                                                        -- Usuario que importó la respuesta (lo pone la BD)
    fec_registro        TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,                 -- Fecha y hora de la importación

    PRIMARY KEY (id_inconsistencia),
    FOREIGN KEY (id_archivo_plano) REFERENCES tab_enc_archivo_plano(id_archivo_plano)
);
CREATE INDEX idx_inconsistencias_archivo ON tab_inconsistencias_respuesta(id_archivo_plano);

--------------------------------------------------------------------------------------------------------------------------------------
-- COMPROBANTES CONTABLES DE TESORERÍA (04-dic-2026)
--------------------------------------------------------------------------------------------------------------------------------------
-- Guía «Comprobantes contables de cada módulo». Cuando el banco APRUEBA un pago
-- (estado_pago = 2 en tab_pagos_cxp / tab_pagos_nomina / tab_pagos_inversion),
-- Tesorería genera su comprobante y el jefe lo envía a Contabilidad.
--   Pago a proveedores  tipo 3  (Comprobante de egreso)   D 220505 proveedor  / C banco
--   Pago de nómina      tipo 26 (Pago de nómina)          D 250505 empleado   / C banco
--   Pago a inversores   tipo 3  (Comprobante de egreso)   D capital + interés / C retención + banco
-- Las funciones están en fun_inserts_tescxp.sql y fun_updates_tescxp.sql y los
-- triggers en triggers_tescxp.sql. Las cuentas sugeridas se llenan solo si el PUC
-- ya está cargado (datos iniciales de Contabilidad); si no, quedan vacías y se
-- eligen en Parámetros de Tesorería › Cuentas PUC.

--------------------------------------------------------------------------------------------------------------------------------------
-- TABLA 23: CUENTAS CONTABLES DEL COMPROBANTE (una por concepto)
--------------------------------------------------------------------------------------------------------------------------------------
--   BANCO        Bancos (cuenta general): sale el dinero          naturaleza débito  · 111005
--   PROVEEDOR    Proveedores por pagar (con el NIT)               naturaleza crédito · 220505
--   NOMINA       Salarios por pagar (con el documento)            naturaleza crédito · 250505
--   INV_CAPITAL  Capital que se le devuelve al inversor           naturaleza crédito · 219505
--   INV_INTERES  Intereses del inversor (gasto o por pagar)       débito 5305 / crédito 2335 · 530520
--   INV_RETEFTE  Retención en la fuente sobre los intereses       naturaleza crédito · 236535
CREATE TABLE tab_cuentas_contab_tescxp
(
    id_concepto         VARCHAR(12)     NOT NULL,                                                       -- Concepto del comprobante (regla: chk_concepto_contab_tescxp)
    nom_concepto        VARCHAR(60)     NOT NULL CHECK(LENGTH(TRIM(nom_concepto)) >= 3),                -- Nombre que se muestra en Parámetros
    val_orden           DECIMAL(2,0)    NOT NULL CHECK(val_orden >= 1 AND val_orden <= 99),             -- Orden en pantalla
    ind_natura          BOOLEAN         NOT NULL,                                                       -- Naturaleza esperada de la cuenta: TRUE = débito / FALSE = crédito
    id_nivel            DECIMAL(1,0)    NULL,                                                           -- Nivel de la cuenta en el PUC (parte de su llave)
    id_cod_puc          VARCHAR(20)     NULL,                                                           -- Cuenta del PUC (NULL = sin configurar)

    PRIMARY KEY (id_concepto),
    CONSTRAINT chk_concepto_contab_tescxp CHECK(id_concepto IN ('BANCO','PROVEEDOR','NOMINA','INV_CAPITAL','INV_INTERES','INV_RETEFTE')),
    CONSTRAINT chk_cuenta_completa_tescxp CHECK((id_nivel IS NULL) = (id_cod_puc IS NULL)),
    CONSTRAINT fk_cuenta_contab_tescxp FOREIGN KEY (id_nivel, id_cod_puc) REFERENCES tab_puc(id_nivel, id_cod_puc)
);

-- Las 6 filas, con la cuenta sugerida solo si ya existe en el PUC y se puede usar
-- (activa, sin borrar y sin subcuentas). PROVEEDOR sugiere la que usa Compras.
DO $$
DECLARE
    wwcta_compras   VARCHAR(20);
BEGIN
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
                          AND NOT EXISTS (SELECT 1 FROM tab_puc AS c WHERE c.cod_superior = b.id_cod_puc AND c.ind_borrado = FALSE);
END $$;

--------------------------------------------------------------------------------------------------------------------------------------
-- TABLA 24: CUENTA DEL PUC DE CADA CUENTA BANCARIA DE LA EMPRESA (opcional)
--------------------------------------------------------------------------------------------------------------------------------------
-- Sin fila: se usa la cuenta general BANCO. Sirve para que la conciliación bancaria
-- de Contabilidad (que es por cuenta del PUC) cuadre cuenta por cuenta.
CREATE TABLE tab_ctas_empresa_contab_tescxp
(
    id_empresa          VARCHAR(10)     NOT NULL,                                                       -- Empresa (tab_ctas_empresa)
    cta_empresa         VARCHAR(16)     NOT NULL,                                                       -- Cuenta bancaria de la empresa
    id_nivel            DECIMAL(1,0)    NOT NULL,                                                       -- Nivel de la cuenta en el PUC
    id_cod_puc          VARCHAR(20)     NOT NULL,                                                       -- Cuenta del PUC (1110 o 1120) de esa cuenta bancaria

    PRIMARY KEY (id_empresa, cta_empresa),
    CONSTRAINT fk_cta_empresa_contab_tescxp FOREIGN KEY (id_empresa, cta_empresa) REFERENCES tab_ctas_empresa(id_empresa, cta_empresa),
    CONSTRAINT fk_cta_empresa_puc_tescxp    FOREIGN KEY (id_nivel, id_cod_puc)     REFERENCES tab_puc(id_nivel, id_cod_puc)
);

--------------------------------------------------------------------------------------------------------------------------------------
-- TABLA 25: QUÉ PAGOS CONTABILIZA TESORERÍA Y CON QUÉ TIPO DE COMPROBANTE
--------------------------------------------------------------------------------------------------------------------------------------
-- El tipo es fijo (lo valida la regla). Sin llave foránea a tab_tip_comprobantes a
-- propósito: así este archivo corre aunque Contabilidad aún no haya cargado sus tipos
-- (la llave está en tab_enc_comprobantes_tescxp, que se llena después).
-- ind_genera = FALSE: otro módulo ya registra ese pago en Contabilidad.
CREATE TABLE tab_tipos_pago_contab_tescxp
(
    tip_pago            CHAR(3)         NOT NULL,                                                       -- CXP proveedores · NOM nómina · INV inversores
    nom_tipo            VARCHAR(40)     NOT NULL CHECK(LENGTH(TRIM(nom_tipo)) >= 3),                    -- Nombre en pantalla
    val_orden           DECIMAL(1,0)    NOT NULL,                                                       -- Orden en pantalla
    id_tipcomprobante   SMALLINT        NOT NULL,                                                       -- Tipo de comprobante de Contabilidad
    ind_genera          BOOLEAN         NOT NULL DEFAULT TRUE,                                          -- TRUE: Tesorería genera el comprobante al aprobarse el pago

    PRIMARY KEY (tip_pago),
    CONSTRAINT chk_tip_pago_contab_tescxp CHECK(tip_pago IN ('CXP', 'NOM', 'INV')),
    CONSTRAINT chk_tipo_comp_pago_tescxp  CHECK((tip_pago = 'NOM' AND id_tipcomprobante = 26) OR
                                                (tip_pago IN ('CXP', 'INV') AND id_tipcomprobante = 3))
);

INSERT INTO tab_tipos_pago_contab_tescxp (tip_pago, nom_tipo, val_orden, id_tipcomprobante, ind_genera)
VALUES ('CXP', 'Pagos a proveedores', 1, 3,  TRUE),
       ('NOM', 'Pagos de nómina',     2, 26, TRUE),
       ('INV', 'Pagos a inversores',  3, 3,  TRUE);

--------------------------------------------------------------------------------------------------------------------------------------
-- TABLA 26: PAGOS QUE VAN A CONTABILIDAD (cola y lote)
--------------------------------------------------------------------------------------------------------------------------------------
-- La llena un trigger cuando un pago queda APROBADO. Al final de esa transacción se le
-- asigna su lote y se genera el comprobante (num_lote deja de ser NULL). Un LOTE = los
-- pagos de un archivo plano aprobados en una misma importación = un comprobante
-- (PAG-<archivo>-<lote>). No se borra ni se cambia después.
-- id_pago es el de tab_pagos_cxp (CXP), tab_pagos_nomina (NOM) o tab_pagos_inversion (INV).
CREATE TABLE tab_pagos_contab_tescxp
(
    tip_pago            CHAR(3)         NOT NULL CHECK(tip_pago IN ('CXP', 'NOM', 'INV')),              -- Tabla de pagos de origen
    id_pago             DECIMAL(10,0)   NOT NULL CHECK(id_pago > 0),                                    -- Pago aprobado
    id_archivo_plano    DECIMAL(10,0)   NOT NULL,                                                       -- Archivo plano del pago
    num_lote            DECIMAL(3,0)    NULL CHECK(num_lote IS NULL OR num_lote > 0),                   -- Lote (NULL solo dentro de la transacción que lo aprobó)
    fec_registro        TIMESTAMPTZ     NOT NULL DEFAULT CURRENT_TIMESTAMP,                             -- Cuándo se aprobó

    PRIMARY KEY (tip_pago, id_pago),
    FOREIGN KEY (id_archivo_plano) REFERENCES tab_enc_archivo_plano(id_archivo_plano)
);
CREATE INDEX idx_pagos_contab_tescxp_lote ON tab_pagos_contab_tescxp (id_archivo_plano, num_lote);

--------------------------------------------------------------------------------------------------------------------------------------
-- TABLA 27: ENCABEZADO DE LOS COMPROBANTES DE TESORERÍA
--------------------------------------------------------------------------------------------------------------------------------------
-- Estados:  PENDIENTE → ENVIADO | RECHAZADO ; RECHAZADO → ENVIADO (reenvío) ;
--           ENVIADO → REVERTIDO. No se anulan. REVERTIDO es final (se puede generar
--           uno nuevo del mismo lote). Nada se borra (lo impiden los triggers).
CREATE TABLE tab_enc_comprobantes_tescxp
(
    num_comprobante     DECIMAL(10,0)   NOT NULL CHECK(num_comprobante > 0),                            -- Numeración propia de Tesorería, por tipo
    id_tipcomprobante   SMALLINT        NOT NULL CHECK(id_tipcomprobante IN (3, 26)),                   -- 3 Comprobante de egreso / 26 Pago de nómina
    val_doc_origen      VARCHAR(40)     NOT NULL CHECK(val_doc_origen ~ '^PAG-[0-9]{6,10}-[0-9]{2,3}$'),-- Documento: PAG-000045-01 (archivo plano 45, lote 1)
    tip_pago            CHAR(3)         NOT NULL CHECK(tip_pago IN ('CXP', 'NOM', 'INV')),              -- Qué se pagó: proveedores, nómina o inversores
    id_archivo_plano    DECIMAL(10,0)   NOT NULL,                                                       -- Archivo plano de origen
    num_lote            DECIMAL(3,0)    NOT NULL CHECK(num_lote > 0),                                   -- Lote del archivo
    id_empresa          VARCHAR(10)     NOT NULL,                                                       -- Cuenta bancaria de la que salió el dinero
    cta_empresa         VARCHAR(16)     NOT NULL,
    val_beneficiario    VARCHAR(120)    NOT NULL CHECK(LENGTH(TRIM(val_beneficiario)) >= 3),            -- «Proveedor X» o «12 empleados» (para la lista)
    cant_pagos          DECIMAL(5,0)    NOT NULL CHECK(cant_pagos > 0),                                 -- Pagos del lote
    fecha_comprobante   DATE            NOT NULL,                                                       -- Fecha contable (fecha de pago del banco)
    val_concepto        VARCHAR(200)    NOT NULL CHECK(LENGTH(TRIM(val_concepto)) >= 5),                -- Descripción
    total_debe          DECIMAL(15,0)   NOT NULL CHECK(total_debe > 0),                                 -- Suma de débitos
    total_haber         DECIMAL(15,0)   NOT NULL CHECK(total_haber > 0),                                -- Suma de créditos
    ind_estado          VARCHAR(10)     NOT NULL DEFAULT 'PENDIENTE'
                        CHECK(ind_estado IN ('PENDIENTE', 'ENVIADO', 'RECHAZADO', 'REVERTIDO')),-- Estado frente a Contabilidad
    txt_motivo          VARCHAR(500)    NOT NULL DEFAULT '',                                            -- Motivo del rechazo o de la reversión
    num_comp_contab     DECIMAL(10,0)   NULL,                                                           -- Número interno que asignó Contabilidad
    num_oficial_contab  DECIMAL(10,0)   NULL,                                                           -- Número oficial que asignó Contabilidad
    fec_envio           TIMESTAMPTZ     NULL,                                                           -- Cuándo se envió
    usuario_envio       VARCHAR(50)     NULL,                                                           -- Quién lo envió
    id_area             DECIMAL(5,0)    NULL,                                                           -- Área que elabora (la del usuario que lo generó)
    usuario_crea        VARCHAR(50)     NOT NULL,                                                       -- Quién lo generó (quien importó la respuesta del banco)
    fec_crea            TIMESTAMPTZ     NOT NULL DEFAULT CURRENT_TIMESTAMP,                             -- Cuándo se generó

    PRIMARY KEY (num_comprobante, id_tipcomprobante),
    FOREIGN KEY (id_tipcomprobante) REFERENCES tab_tip_comprobantes(id_tipcomprobante),
    FOREIGN KEY (id_archivo_plano)  REFERENCES tab_enc_archivo_plano(id_archivo_plano),
    FOREIGN KEY (id_area)           REFERENCES tab_areas(id_area),
    FOREIGN KEY (usuario_crea)      REFERENCES tab_usuarios(id_usuario),
    FOREIGN KEY (usuario_envio)     REFERENCES tab_usuarios(id_usuario),
    CONSTRAINT chk_comp_tescxp_cuadre CHECK(total_debe = total_haber),                                  -- Débitos = créditos
    CONSTRAINT chk_comp_tescxp_tipo CHECK(                                                              -- Nómina 26; proveedores e inversores 3
        (tip_pago = 'NOM' AND id_tipcomprobante = 26) OR (tip_pago IN ('CXP', 'INV') AND id_tipcomprobante = 3)),
    CONSTRAINT chk_comp_tescxp_envio CHECK(                                                             -- Datos del envío solo si se envió
        (ind_estado IN ('ENVIADO', 'REVERTIDO')) =
        (num_comp_contab IS NOT NULL AND num_oficial_contab IS NOT NULL AND fec_envio IS NOT NULL AND usuario_envio IS NOT NULL)),
    CONSTRAINT chk_comp_tescxp_motivo CHECK(                                                            -- Rechazado y revertido dicen por qué
        ind_estado NOT IN ('RECHAZADO', 'REVERTIDO') OR LENGTH(TRIM(txt_motivo)) >= 5)
);
-- Un documento (lote) tiene a lo sumo un comprobante vigente
CREATE UNIQUE INDEX uq_comp_tescxp_doc_vigente ON tab_enc_comprobantes_tescxp (val_doc_origen)
    WHERE ind_estado <> 'REVERTIDO';
CREATE INDEX idx_comp_tescxp_estado_fecha ON tab_enc_comprobantes_tescxp (ind_estado, fecha_comprobante);
CREATE INDEX idx_comp_tescxp_archivo      ON tab_enc_comprobantes_tescxp (id_archivo_plano, num_lote);

--------------------------------------------------------------------------------------------------------------------------------------
-- TABLA 28: LÍNEAS DE LOS COMPROBANTES DE TESORERÍA
--------------------------------------------------------------------------------------------------------------------------------------
CREATE TABLE tab_det_comprobantes_tescxp
(
    num_comprobante     DECIMAL(10,0)   NOT NULL,                                                       -- Comprobante
    id_tipcomprobante   SMALLINT        NOT NULL,                                                       -- Tipo
    num_linea           SMALLINT        NOT NULL CHECK(num_linea > 0),                                  -- Número de línea
    id_nivel            DECIMAL(1,0)    NOT NULL,                                                       -- Nivel de la cuenta (parte de la llave del PUC)
    id_cod_puc          VARCHAR(20)     NOT NULL,                                                       -- Cuenta auxiliar del PUC
    descrip_det_comp    VARCHAR(200)    NOT NULL DEFAULT '',                                            -- Descripción de la línea
    valor_debito        DECIMAL(15,0)   NOT NULL DEFAULT 0 CHECK(valor_debito >= 0),                    -- Débito
    valor_credito       DECIMAL(15,0)   NOT NULL DEFAULT 0 CHECK(valor_credito >= 0),                   -- Crédito
    id_tercero          VARCHAR(10)     NULL,                                                           -- Tercero (obligatorio si la cuenta lo pide)
    id_area             DECIMAL(5,0)    NULL,                                                           -- Área (en las líneas de gasto)

    PRIMARY KEY (num_comprobante, id_tipcomprobante, num_linea),
    FOREIGN KEY (num_comprobante, id_tipcomprobante) REFERENCES tab_enc_comprobantes_tescxp(num_comprobante, id_tipcomprobante),
    FOREIGN KEY (id_nivel, id_cod_puc) REFERENCES tab_puc(id_nivel, id_cod_puc),
    FOREIGN KEY (id_tercero)           REFERENCES tab_terceros(id_tercero),
    FOREIGN KEY (id_area)              REFERENCES tab_areas(id_area),
    CONSTRAINT chk_det_comp_tescxp_valor CHECK(                                                         -- Débito o crédito, nunca las dos ni ninguna
        (valor_debito > 0 AND valor_credito = 0) OR (valor_debito = 0 AND valor_credito > 0))
);

-----------------------------------------------------------------
-- CREACIÓN DE TRIGGERS PARA AUDITORIAS TABLAS TESORERÍA Y CXP --
-----------------------------------------------------------------
-- (04-dic) Comprobantes contables
CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_det_comprobantes_tescxp
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();

CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_enc_comprobantes_tescxp
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();

CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_pagos_contab_tescxp
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();

CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_tipos_pago_contab_tescxp
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();

CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_ctas_empresa_contab_tescxp
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();

CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_cuentas_contab_tescxp
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();

CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_inconsistencias_respuesta
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();

CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_descargas_archivo_plano
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();

CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_pagos_inversion
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();

CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_pagos_nomina
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();

CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_pagos_cxp
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();

CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_codigos_respuesta_banco
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();

CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_det_archivo_inversion
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();

CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_det_archivo_nomina
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();

CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_det_archivo_plano
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();

CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_enc_archivo_plano
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();

CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_det_cronopagos_nomina
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();

CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_det_cronopagos
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();

CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_enc_cronopagos
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();

CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_det_cxp_nomina
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();

CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_enc_cxp_nomina
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();

CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_cuotasxfactura
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();

CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_cuentasxpagar
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();

CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_bancoxprov
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();

CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_ctas_empresa
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();

CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_det_caja_menor
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();

CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_enc_caja_menor
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();

CREATE OR REPLACE TRIGGER tri_audit_trail AFTER INSERT OR UPDATE OR DELETE ON tab_pmtros_tescxp
FOR EACH ROW EXECUTE FUNCTION fun_audit_trail();
