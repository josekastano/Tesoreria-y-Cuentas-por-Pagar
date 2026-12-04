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

-----------------------------------------------------------------
-- CREACIÓN DE TRIGGERS PARA AUDITORIAS TABLAS TESORERÍA Y CXP --
-----------------------------------------------------------------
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
