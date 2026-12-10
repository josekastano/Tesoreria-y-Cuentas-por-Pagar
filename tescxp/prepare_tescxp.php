<?php
/**
 * CENTRAL DE INSTRUCCIONES PREPARADAS - Módulo Tesorería y CxP
 * Versión: 3.1 — Alineada a script_BD_tesore_cxp.sql (modelo con
 *                tab_codigos_respuesta_banco y estado_pago numérico),
 *                fun_inserts / fun_updates / fun_deletes_tescxp.sql y
 *                triggers_tescxp.sql
 *
 * Orden de los bloques: igual al orden de creación de tablas en el script SQL.
 *
 *   1.  tab_pmtros_tescxp (+ tab_pmtros_grales, solo lectura)   (Tabla 1)
 *   2.  tab_festivos                                            (Tabla 2)
 *   3.  tab_enc_caja_menor / tab_det_caja_menor                 (Tablas 3 y 4)
 *   4.  tab_ctas_empresa                                        (Tabla 5)
 *   5.  tab_bancoxprov                                          (Tabla 6)
 *   6.  tab_cuentasxpagar / tab_cuotasxfactura                  (Tablas 7 y 8)
 *   7.  tab_enc_cronopagos / tab_det_cronopagos                 (Tablas 9 y 10)
 *   8.  (tab_tipos_pago: eliminada; el tipo sale del detalle)   (Tabla 11)
 *   9.  tab_enc_archivo_plano / tab_det_archivo_plano           (Tablas 12 y 13)
 *  10.  tab_codigos_respuesta_banco                             (Tabla 14)
 *  11.  tab_pagos_cxp                                           (Tabla 15)
 *  12.  tab_bancos  (catálogo compartido con otros módulos)
 *  13.  Nómina: cuentas por pagar de nómina (tab_enc_cxp_nomina /
 *       tab_det_cxp_nomina), su programación (tab_det_cronopagos_nomina),
 *       tab_det_archivo_nomina / tab_pagos_nomina      (Tablas 11.1-11.3, 12 y 16)
 *  14.  Inversiones: tab_det_archivo_inversion / tab_pagos_inversion (Tablas 18 y 19)
 *  15.  Consultas que estaban escritas en las páginas (22-nov-2026)
 *  16.  Comprobantes contables (04-dic-2026): cuentas PUC de Parámetros y
 *       pantalla comprobantes_tescxp.php (tab_*_comprobantes_tescxp)
 *
 * ---------------------------------------------------------------------------
 * CONVENCIÓN DE ESTADOS DE PAGO (tab_pagos_cxp.estado_pago)
 * ---------------------------------------------------------------------------
 *     1 = PENDIENTE     2 = APROBADO     3 = RECHAZADO
 *  Las consultas devuelven además nom_estado_pago con el texto.
 *
 * ---------------------------------------------------------------------------
 * MARCAS EN LOS COMENTARIOS
 * ---------------------------------------------------------------------------
 *  >>> NUEVO              Consulta que no existía y que el módulo necesita.
 *  >>> CAMBIA             Diferencia respecto a la versión anterior.
 *
 * ---------------------------------------------------------------------------
 * QUÉ SE QUITÓ
 * ---------------------------------------------------------------------------
 *  - $del_pmtros_tescxp           fun_delete_pmtros_tescxp no existe.
 *  - $recalc_saldo_factura        Lo hace trg_actualizar_saldo_factura (9.2).
 *  - $list_cuotas_pagables        Todo pago sale de un archivo plano.
 *  - $get_cronograma_de_cuota     tab_pagos_cxp ya guarda id_cronograma.
 *  - $mark_cuota_pagada y
 *    $cerrar_cronograma_si_pagado Ahora los hacen fun_insert_pagos_cxp y
 *                                 fun_update_pagos_cxp al aprobar, en la misma
 *                                 operación (ya no hace falta transacción en PHP).
 *  - Todo lo de tab_motivos_rechazo y referencia_bancaria.
 *
 * ---------------------------------------------------------------------------
 * CAMBIOS EN script_BD_tesore_cxp.sql (versión adjunta)
 * ---------------------------------------------------------------------------
 *  - tab_pagos_cxp: la FK a códigos ahora es (id_codigo, id_banco), igual que
 *    la PK de tab_codigos_respuesta_banco. Con la FK de una sola columna la
 *    tabla no se creaba.
 *  - uq_pago_aprobado_cuota: WHERE estado_pago = 2 (comparaba con 'APROBADO'
 *    y no compilaba).
 *  - tab_det_archivo_plano: sin UNIQUE (id_factura, id_cuota), para poder
 *    reintentar cuotas rechazadas; en su lugar un índice normal.
 *  - id_codigo e id_banco son NOT NULL en tab_pagos_cxp: el pago se registra
 *    cuando llega la respuesta del banco, con su código.
 *
 * ---------------------------------------------------------------------------
 * ORDEN PARA MONTAR LA BD
 * ---------------------------------------------------------------------------
 *  1) script_BD_tesore_cxp.sql
 *  2) triggers_tescxp.sql
 *  3) fun_inserts_tescxp.sql
 *  4) fun_updates_tescxp.sql
 *  5) fun_deletes_tescxp.sql
 *  6) migracion_nomina_tescxp.sql  SOLO en una base que ya está en uso, UNA vez
 *     y ANTES de 2) a 5): agrega las columnas de nómina (tab_nomina y
 *     tab_enc_archivo_plano) y crea las tablas 16 y 17.
 *  7) migracion_cxp_nomina_tescxp.sql  (cxp-nomina 30-nov) SOLO en una base
 *     que ya está en uso, ANTES de 2) a 5): crea las cuentas por pagar de
 *     nómina y su programación en cronogramas.
 *  Cada archivo de funciones empieza borrando las versiones viejas que
 *  cambiaron de parámetros (archivo plano, pagos) o que ya no existen
 *  (motivos de rechazo).

 *  PENDIENTE: fun_update_enc_archivo_plano deja cambiar id_banco sin cambiar
 *  la cuenta, y entonces el banco ya no coincide con cta_empresa. Conviene que
 *  solo cambie el nombre.
 * ---------------------------------------------------------------------------
 *  REINTENTO DE PAGOS RECHAZADOS (v3.2):
 *  Un cronograma se envía al banco UNA sola vez. Cuando el banco responde
 *  todas sus cuotas (aprobadas o rechazadas) el cronograma queda cerrado
 *  ("pagado") y ya no aparece en Archivo Plano.
 *  Las cuotas rechazadas vuelven a "Cuotas pendientes" en Cronograma de
 *  Pagos para incluirlas en un cronograma NUEVO, y desde ese cronograma
 *  nuevo van a un archivo plano nuevo.
 *  - Una cuota no puede ir dos veces al banco desde el mismo cronograma.
 *  - Una cuota puede estar en varios cronogramas solo si en todos los
 *    anteriores el banco la rechazó.
 *  Lo validan fun_insert_det_cronopagos y fun_insert_det_archivo_plano, y
 *  lo reflejan $list_cuotas_pendientes y $list_cuotas_de_cronograma.
 *  Requiere migracion_reintentos_tescxp.sql (quita uq_cuota_programada).
 * ---------------------------------------------------------------------------
 */

require_once('config.php');
require_once __DIR__ . '/../../../lib/erp_lib.php';   // Librería común del ERP (erpadso/lib/)

try {
    $pdo = getDBConnection();

    // =========================================================================
    // 1. TAB_PMTROS_TESCXP (+ TAB_PMTROS_GRALES, solo lectura)       (Tabla 1)
    // =========================================================================

    // ---- PARÁMETROS GENERALES DE LA EMPRESA (solo lectura) ----
    $list_pmtros_grales = $pdo->prepare(
        "SELECT  id_empresa
           FROM  tab_pmtros_grales
          LIMIT  1"
    );

    // ---- PARÁMETROS DE TESORERÍA Y CXP (caso mono-empresa) ----
    // fec_diapago1..3 son días de la semana (1 = lunes ... 6 = sábado).
    // trg_validar_fecha_cronograma usa este mismo registro.
    $list_pmtros_tescxp = $pdo->prepare(
        "SELECT  id_empresa,
                 fec_diapago1,
                 fec_diapago2,
                 fec_diapago3,
                 val_min_reembolso,
                 ind_nc_manual                              -- (09-dic) elegir notas crédito a mano
           FROM  tab_pmtros_tescxp
          WHERE  ind_borrado = FALSE
          LIMIT  1"
    );

    // ---- PARÁMETROS DE UNA EMPRESA ESPECÍFICA ----
    $get_pmtros_tescxp = $pdo->prepare(
        "SELECT  id_empresa,
                 fec_diapago1,
                 fec_diapago2,
                 fec_diapago3,
                 val_min_reembolso,
                 ind_nc_manual                              -- (09-dic) elegir notas crédito a mano
           FROM  tab_pmtros_tescxp
          WHERE  id_empresa  = :wid_empresa
            AND  ind_borrado = FALSE"
    );

    // ---- INSERT — fun_insert_pmtros_tescxp (5 params) ----
    $ins_pmtros_tescxp = $pdo->prepare(
        "SELECT fun_insert_pmtros_tescxp(
            :wid_empresa,
            :wfec_diapago1,
            :wfec_diapago2,
            :wfec_diapago3,
            :wval_min_reembolso
        )"
    );

    // ---- UPDATE — fun_update_pmtros_tescxp (5 params) ----
    $upd_pmtros_tescxp = $pdo->prepare(
        "SELECT fun_update_pmtros_tescxp(
            :wid_empresa,
            :wfec_diapago1,
            :wfec_diapago2,
            :wfec_diapago3,
            :wval_min_reembolso
        )"
    );

    // =========================================================================
    // 2. TAB_FESTIVOS                                                (Tabla 2)
    // =========================================================================

    // ---- LISTADO PRINCIPAL ----
    $list_festivos = $pdo->prepare(
        "SELECT  id_festivo,
                 fecha,
                 nom_festivo
           FROM  tab_festivos
          WHERE  ind_borrado = FALSE
          ORDER BY fecha"
    );

    // ---- UN FESTIVO (formulario de edición) ----
    $get_festivo = $pdo->prepare(
        "SELECT  id_festivo,
                 fecha,
                 nom_festivo
           FROM  tab_festivos
          WHERE  id_festivo  = :wid_festivo
            AND  ind_borrado = FALSE"
    );

    // ---- VALIDACIÓN — ¿YA HAY UN FESTIVO ACTIVO EN ESA FECHA? ----
    // >>> NUEVO. fun_update_festivos valida la fecha repetida, pero
    //     fun_insert_festivos no; esto evita crear dos festivos el mismo día.
    $check_festivo_fecha = $pdo->prepare(
        "SELECT  EXISTS (
                    SELECT 1
                      FROM tab_festivos
                     WHERE fecha       = :wfecha
                       AND ind_borrado = FALSE
                 ) AS existe"
    );

    // ---- INSERT — fun_insert_festivos (2 params) ----
    // fecha, nom_festivo (id_festivo se autogenera)
    $ins_festivo = $pdo->prepare(
        "SELECT fun_insert_festivos(
            :wfecha,
            :wnom_festivo
        )"
    );

    // ---- UPDATE — fun_update_festivos (3 params) ----
    $upd_festivo = $pdo->prepare(
        "SELECT fun_update_festivos(
            :wid_festivo,
            :wfecha,
            :wnom_festivo
        )"
    );

    // ---- DELETE — fun_delete_festivos (1 param) — borrado lógico ----
    $del_festivo = $pdo->prepare(
        "SELECT fun_delete_festivos(:wid_festivo)"
    );

    // =========================================================================
    // 3. TAB_ENC_CAJA_MENOR / TAB_DET_CAJA_MENOR                (Tablas 3 y 4)
    // =========================================================================

    // ---- LISTADO DE CAJAS MENORES ----
    $list_enc_caja_menor = $pdo->prepare(
        "SELECT  id_caja_menor,
                 nom_caja_menor,
                 monto_asignado,
                 monto_disponible,
                 fecha_apertura,
                 fecha_cierre,
                 ind_estado_caja_m
           FROM  tab_enc_caja_menor
          WHERE  ind_borrado = FALSE
          ORDER BY fecha_apertura DESC, id_caja_menor DESC"
    );

    // ---- CAJAS ABIERTAS (para selects) ----
    $list_cajas_activas = $pdo->prepare(
        "SELECT  id_caja_menor,
                 nom_caja_menor,
                 monto_disponible
           FROM  tab_enc_caja_menor
          WHERE  ind_borrado       = FALSE
            AND  ind_estado_caja_m = TRUE
          ORDER BY nom_caja_menor"
    );

    // ---- UNA CAJA MENOR ----
    $get_enc_caja_menor = $pdo->prepare(
        "SELECT  id_caja_menor,
                 nom_caja_menor,
                 monto_asignado,
                 monto_disponible,
                 fecha_apertura,
                 fecha_cierre,
                 ind_estado_caja_m
           FROM  tab_enc_caja_menor
          WHERE  id_caja_menor = :wid_caja_menor
            AND  ind_borrado   = FALSE"
    );

    // ---- MOVIMIENTOS DE UNA CAJA ----
    $list_det_caja_menor = $pdo->prepare(
        "SELECT  id_caja_menor,
                 id_movimiento,
                 concepto,
                 val_movimiento,
                 fecha_movimiento,
                 ind_estado
           FROM  tab_det_caja_menor
          WHERE  id_caja_menor = :wid_caja_menor
          ORDER BY id_movimiento DESC"
    );

    // ---- UN MOVIMIENTO (PK compuesta) ----
    $get_det_caja_menor = $pdo->prepare(
        "SELECT  id_caja_menor,
                 id_movimiento,
                 concepto,
                 val_movimiento,
                 fecha_movimiento,
                 ind_estado
           FROM  tab_det_caja_menor
          WHERE  id_caja_menor = :wid_caja_menor
            AND  id_movimiento = :wid_movimiento"
    );

    // ---- MOVIMIENTOS POR ESTADO (1 = Pendiente, 2 = Aprobado, 3 = Reembolsado) ----
    $list_mov_caja_por_estado = $pdo->prepare(
        "SELECT  d.id_caja_menor,
                 e.nom_caja_menor,
                 d.id_movimiento,
                 d.concepto,
                 d.val_movimiento,
                 d.fecha_movimiento,
                 d.ind_estado
           FROM  tab_det_caja_menor  d
           JOIN  tab_enc_caja_menor  e ON e.id_caja_menor = d.id_caja_menor
          WHERE  e.ind_borrado = FALSE
            AND  d.ind_estado  = :wind_estado
          ORDER BY d.fecha_movimiento DESC, d.id_movimiento DESC"
    );

    // ---- TOTALES POR ESTADO DE UNA CAJA ----
    // fun_delete_enc_caja_menor falla si quedan movimientos en estado 1 o 2.
    $sum_det_caja_menor = $pdo->prepare(
        "SELECT  ind_estado,
                 COUNT(id_movimiento)              AS cant_movimientos,
                 SUM(val_movimiento)   AS total_movimientos
           FROM  tab_det_caja_menor
          WHERE  id_caja_menor = :wid_caja_menor
          GROUP BY ind_estado
          ORDER BY ind_estado"
    );

    // ---- ¿LA CAJA YA ALCANZÓ EL MÍNIMO PARA PEDIR REEMBOLSO? ----
    // Compara lo aprobado sin reembolsar (estado 2) contra val_min_reembolso.
    // (El trigger 2.2 tiene esto como PENDIENTE; mientras tanto lo valida la app.)
    $check_min_reembolso = $pdo->prepare(
        "SELECT  COALESCE(SUM(d.val_movimiento), 0)      AS total_aprobado,
                 p.val_min_reembolso,
                 COALESCE(SUM(d.val_movimiento), 0) >= p.val_min_reembolso
                                                         AS alcanza_minimo
           FROM  tab_pmtros_tescxp p
           LEFT JOIN tab_det_caja_menor d
                  ON d.id_caja_menor = :wid_caja_menor
                 AND d.ind_estado    = 2
          WHERE  p.ind_borrado = FALSE
          GROUP BY p.val_min_reembolso"
    );

    // ---- INSERT — fun_insert_enc_caja_menor (2 params) ----
    // nom_caja_menor, monto_asignado
    // (trg_monto_disponible_caja_menor iguala monto_disponible = monto_asignado)
    $ins_enc_caja_menor = $pdo->prepare(
        "SELECT fun_insert_enc_caja_menor(
            :wnom_caja_menor,
            :wmonto_asignado
        )"
    );

    // ---- UPDATE — fun_update_enc_caja_menor (2 params) — solo renombra ----
    $upd_enc_caja_menor = $pdo->prepare(
        "SELECT fun_update_enc_caja_menor(
            :wid_caja_menor,
            :wnom_caja_menor
        )"
    );

    // ---- INSERT — fun_insert_det_caja_menor (4 params) ----
    // id_caja_menor, concepto, val_movimiento, fecha_movimiento
    // >>> CAMBIA (comentario): el movimiento entra en Pendiente y NO descuenta
    //     nada al insertarse. trg_actualizar_disponible_caja_menor descuenta
    //     al pasar a Aprobado (1->2) y repone al pasar a Reembolsado (2->3).
    //     Además trg_fecha_movimiento_caja_menor fuerza fecha_movimiento =
    //     CURRENT_DATE, así que el valor que se mande aquí se ignora.
    $ins_det_caja_menor = $pdo->prepare(
        "SELECT fun_insert_det_caja_menor(
            :wid_caja_menor,
            :wconcepto,
            :wval_movimiento,
            :wfecha_movimiento
        )"
    );

    // ---- UPDATE — fun_update_det_caja_menor (3 params) ----
    // id_caja_menor, id_movimiento, ind_estado (solo avanza: 1 -> 2 -> 3)
    $upd_det_caja_menor = $pdo->prepare(
        "SELECT fun_update_det_caja_menor(
            :wid_caja_menor,
            :wid_movimiento,
            :wind_estado
        )"
    );

    // ---- CIERRE DE CAJA — fun_delete_enc_caja_menor (1 param) ----
    // Falla si quedan movimientos en estado 1 o 2.
    $del_enc_caja_menor = $pdo->prepare(
        "SELECT fun_delete_enc_caja_menor(:wid_caja_menor)"
    );

    // ---- BORRADO LÓGICO DE UNA CAJA YA CERRADA ----
    // No hay función para esto (fun_delete_enc_caja_menor solo cierra).
    // El WHERE impide borrar una caja abierta o con movimientos sin reembolsar.
    $borrar_enc_caja_menor = $pdo->prepare(
        "UPDATE tab_enc_caja_menor e
            SET ind_borrado = TRUE
          WHERE e.id_caja_menor     = :wid_caja_menor
            AND e.ind_borrado       = FALSE
            AND e.ind_estado_caja_m = FALSE
            AND NOT EXISTS (
                    SELECT 1
                      FROM tab_det_caja_menor d
                     WHERE d.id_caja_menor = e.id_caja_menor
                       AND d.ind_estado   IN (1, 2)
                 )"
    );

    // =========================================================================
    // 4. TAB_CTAS_EMPRESA                                            (Tabla 5)
    // =========================================================================

    // ---- BANCOS ACTIVOS (catálogo para selects) ----
    $list_bancos = $pdo->prepare(
        "SELECT  id_banco, nom_banco
           FROM  tab_bancos
          WHERE  ind_borrado = FALSE
            AND  ind_estado  = TRUE
          ORDER BY nom_banco"
    );

    // ---- LISTADO DE CUENTAS DE LA EMPRESA ----
    // También es el select de cuenta de origen del archivo plano.
    // >>> CAMBIA: trae también nom_empresa (tab_pmtros_grales), que el
    //     archivo plano copia en su encabezado.
    $list_ctas_empresa = $pdo->prepare(
        "SELECT  c.id_empresa,
                 g.nom_empresa,
                 c.cta_empresa,
                 c.id_banco,
                 b.nom_banco,
                 c.ind_tipocuenta
           FROM  tab_ctas_empresa  c
           JOIN  tab_bancos        b ON b.id_banco   = c.id_banco
           JOIN  tab_pmtros_grales g ON g.id_empresa = c.id_empresa
          WHERE  c.ind_borrado = FALSE
          ORDER BY b.nom_banco, c.cta_empresa"
    );

    // ---- UNA CUENTA DE LA EMPRESA ----
    // Al armar el encabezado del archivo plano, de aquí salen id_banco e
    // ind_tipocuenta de la cuenta elegida.
    $get_cta_empresa = $pdo->prepare(
        "SELECT  c.id_empresa,
                 c.cta_empresa,
                 c.id_banco,
                 b.nom_banco,
                 c.ind_tipocuenta
           FROM  tab_ctas_empresa  c
           JOIN  tab_bancos        b ON b.id_banco = c.id_banco
          WHERE  c.id_empresa  = :wid_empresa
            AND  c.cta_empresa = :wcta_empresa
            AND  c.ind_borrado = FALSE"
    );

    // ---- CUENTAS DE LA EMPRESA EN UN BANCO ----
    $list_ctas_empresa_banco = $pdo->prepare(
        "SELECT  c.id_empresa,
                 c.cta_empresa,
                 c.ind_tipocuenta
           FROM  tab_ctas_empresa  c
          WHERE  c.ind_borrado = FALSE
            AND  c.id_banco    = :wid_banco
          ORDER BY c.cta_empresa"
    );

    // ---- INSERT — fun_insert_ctas_empresa (4 params) ----
    $ins_cta_empresa = $pdo->prepare(
        "SELECT fun_insert_ctas_empresa(
            :wid_empresa,
            :wcta_empresa,
            :wid_banco,
            :wind_tipocuenta
        )"
    );

    // ---- UPDATE — fun_update_ctas_empresa (4 params) ----
    $upd_cta_empresa = $pdo->prepare(
        "SELECT fun_update_ctas_empresa(
            :wid_empresa,
            :wcta_empresa,
            :wid_banco,
            :wind_tipocuenta
        )"
    );

    // ---- DELETE — fun_delete_ctas_empresa (2 params) — borrado lógico ----
    // (en fun_deletes_tescxp.sql)
    $del_cta_empresa = $pdo->prepare(
        "SELECT fun_delete_ctas_empresa(
            :wid_empresa,
            :wcta_empresa
        )"
    );

    // =========================================================================
    // 5. TAB_BANCOXPROV                                              (Tabla 6)
    // =========================================================================

    // ---- PROVEEDORES (catálogo para selects) ----
    $list_proveedores_select = $pdo->prepare(
        "SELECT  p.id_proveedor,
                 t.nom_tercero
           FROM  tab_proveedores p
           JOIN  tab_terceros    t ON t.id_tercero = p.id_proveedor
          WHERE  p.ind_borrado = FALSE
            AND  t.ind_borrado = FALSE
          ORDER BY t.nom_tercero"
    );

    // ---- LISTADO DE CUENTAS DE PROVEEDORES ----
    $list_bancoxprov = $pdo->prepare(
        "SELECT  bp.id_proveedor,
                 t.nom_tercero,
                 bp.cta_proveedor,
                 bp.id_banco,
                 b.nom_banco,
                 bp.ind_tipocuenta
           FROM  tab_bancoxprov  bp
           JOIN  tab_terceros    t ON t.id_tercero = bp.id_proveedor
           JOIN  tab_bancos      b ON b.id_banco   = bp.id_banco
          WHERE  bp.ind_borrado = FALSE
          ORDER BY t.nom_tercero, bp.cta_proveedor"
    );

    // ---- UNA CUENTA DE PROVEEDOR ----
    $get_bancoxprov = $pdo->prepare(
        "SELECT  bp.id_proveedor,
                 t.nom_tercero,
                 bp.cta_proveedor,
                 bp.id_banco,
                 b.nom_banco,
                 bp.ind_tipocuenta
           FROM  tab_bancoxprov  bp
           JOIN  tab_terceros    t ON t.id_tercero = bp.id_proveedor
           JOIN  tab_bancos      b ON b.id_banco   = bp.id_banco
          WHERE  bp.id_proveedor  = :wid_proveedor
            AND  bp.cta_proveedor = :wcta_proveedor
            AND  bp.ind_borrado   = FALSE"
    );

    // ---- CUENTAS ACTIVAS DE UN PROVEEDOR (en bancos activos) ----
    $list_ctas_de_proveedor = $pdo->prepare(
        "SELECT  bp.id_proveedor,
                 bp.cta_proveedor,
                 bp.id_banco,
                 b.nom_banco,
                 bp.ind_tipocuenta
           FROM  tab_bancoxprov  bp
           JOIN  tab_bancos      b ON b.id_banco = bp.id_banco
          WHERE  bp.ind_borrado   = FALSE
            AND  b.ind_borrado    = FALSE
            AND  b.ind_estado     = TRUE
            AND  bp.id_proveedor  = :wid_proveedor
          ORDER BY b.nom_banco, bp.cta_proveedor"
    );

    // ---- INSERT — fun_insert_bancoxprov (4 params) ----
    $ins_bancoxprov = $pdo->prepare(
        "SELECT fun_insert_bancoxprov(
            :wid_proveedor,
            :wcta_proveedor,
            :wid_banco,
            :wind_tipocuenta
        )"
    );

    // ---- UPDATE — fun_update_bancoxprov (4 params) ----
    $upd_bancoxprov = $pdo->prepare(
        "SELECT fun_update_bancoxprov(
            :wid_proveedor,
            :wcta_proveedor,
            :wid_banco,
            :wind_tipocuenta
        )"
    );

    // ---- ¿EL USUARIO ES EL LÍDER DE TESORERÍA? ----
    // Igual que Gestión Humana: responsable del área que dirige el módulo
    // (tab_areas.id_responsable + tab_area_modulo) o administrador.
    // Solo él entra a Archivo plano, Historial de pagos y Bancos por
    // proveedor (ver acceso_tesoreria.php).
    // Devuelve una fila (1) solo si puede entrar, igual que Gestión Humana
    // ($wp_br_es_lider_gh): un booleano de PostgreSQL puede llegar como 't'/'f'
    // (texto) y en PHP (bool)'f' es VERDADERO; con "SELECT 1 WHERE ..." el que
    // no es líder no recibe ninguna fila y fetchColumn() devuelve false.
    $es_lider_tesoreria = $pdo->prepare(
        "SELECT 1 WHERE fun_es_lider_tesoreria(CAST(:wid_usuario AS VARCHAR))"
    );

    // ---- DELETE — fun_delete_bancoxprov (2 params) — borrado lógico ----
    // Siempre lógico: tab_det_archivo_plano tiene FK a (id_proveedor, cta_proveedor).
    $del_bancoxprov = $pdo->prepare(
        "SELECT fun_delete_bancoxprov(
            :wid_proveedor,
            :wcta_proveedor
        )"
    );

    // =========================================================================
    // 6. TAB_CUENTASXPAGAR / TAB_CUOTASXFACTURA                 (Tablas 7 y 8)
    // =========================================================================

    // ---- PROVEEDORES CON DÍAS DE PAGO Y CONDICIONES DE CRÉDITO ----
    // (fec_vencimiento = fec_emision + ind_dias_pago)
    // >>> CAMBIA: trae también ind_credito e ind_num_cuotas (definidos en
    //     Proveedores). Cuentas por Pagar los usa para decidir si la factura
    //     es de contado (1 cuota fija) o a crédito (1..ind_num_cuotas).
    $list_proveedores_dias_pago = $pdo->prepare(
        "SELECT  p.id_proveedor,
                 t.nom_tercero,
                 p.ind_dias_pago,
                 p.ind_credito,
                 p.ind_num_cuotas
           FROM  tab_proveedores p
           JOIN  tab_terceros    t ON t.id_tercero = p.id_proveedor
          WHERE  p.ind_borrado = FALSE
            AND  t.ind_borrado = FALSE
          ORDER BY t.nom_tercero"
    );

    // ---- ÓRDENES DE COMPRA FACTURABLES DE UN PROVEEDOR ----
    // >>> NUEVO. fun_insert_cuentasxpagar exige que la OC sea del mismo
    //     proveedor, esté aprobada (ind_estado = 1) y tenga saldo. Este select
    //     solo ofrece las que cumplen, con el saldo disponible para mostrarlo.
    $list_ordenes_facturables = $pdo->prepare(
        "SELECT  o.id_ordencompra,
                 o.val_total,
                 COALESCE(SUM(f.val_factura), 0)                AS val_facturado,
                 o.val_total - COALESCE(SUM(f.val_factura), 0)  AS saldo_disponible
           FROM  tab_enc_ordcomp   o
           LEFT JOIN tab_cuentasxpagar f ON f.id_ordencompra = o.id_ordencompra
          WHERE  o.id_proveedor = :wid_proveedor
            AND  o.ind_estado   = 1
          GROUP BY o.id_ordencompra, o.val_total
         HAVING  o.val_total - COALESCE(SUM(f.val_factura), 0) > 0
          ORDER BY o.id_ordencompra"
    );

    // ---- LISTADO DE FACTURAS ----
    $list_cuentasxpagar = $pdo->prepare(
        "SELECT  f.id_factura,
                 f.id_proveedor,
                 f.id_ordencompra,
                 t.nom_tercero,
                 f.fec_emision,
                 f.fec_vencimiento,
                 f.val_factura,
                 f.val_saldo,
                 f.num_cuotas,
                 f.ind_estado
           FROM  tab_cuentasxpagar f
           JOIN  tab_terceros      t ON t.id_tercero = f.id_proveedor
          ORDER BY f.fec_vencimiento"
    );

    // ---- UNA FACTURA ----
    $get_cuentasxpagar = $pdo->prepare(
        "SELECT  f.id_factura,
                 f.id_proveedor,
                 f.id_ordencompra,
                 t.nom_tercero,
                 f.fec_emision,
                 f.fec_vencimiento,
                 f.val_factura,
                 f.val_saldo,
                 f.num_cuotas,
                 f.ind_estado
           FROM  tab_cuentasxpagar f
           JOIN  tab_terceros      t ON t.id_tercero = f.id_proveedor
          WHERE  f.id_factura = :wid_factura"
    );

    // ---- VALIDACIÓN — ¿YA EXISTE ESA FACTURA? ----
    $check_factura_existe = $pdo->prepare(
        "SELECT  EXISTS (
                    SELECT 1
                      FROM tab_cuentasxpagar
                     WHERE id_factura = :wid_factura
                 ) AS existe"
    );

    // ---- FACTURAS DE UN PROVEEDOR ----
    $list_facturas_proveedor = $pdo->prepare(
        "SELECT  f.id_factura,
                 f.id_ordencompra,
                 f.fec_emision,
                 f.fec_vencimiento,
                 f.val_factura,
                 f.val_saldo,
                 f.num_cuotas,
                 f.ind_estado
           FROM  tab_cuentasxpagar f
          WHERE  f.id_proveedor = :wid_proveedor
          ORDER BY f.fec_vencimiento"
    );

    // ---- FACTURAS PENDIENTES (tablero) ----
    $list_facturas_pendientes = $pdo->prepare(
        "SELECT  f.id_factura,
                 f.id_proveedor,
                 t.nom_tercero,
                 f.fec_vencimiento,
                 f.val_factura,
                 f.val_saldo,
                 f.fec_vencimiento < CURRENT_DATE AS esta_vencida
           FROM  tab_cuentasxpagar f
           JOIN  tab_terceros      t ON t.id_tercero = f.id_proveedor
          WHERE  f.ind_estado = FALSE
          ORDER BY f.fec_vencimiento"
    );

    // ---- CUOTAS DE UNA FACTURA (las genera trg_generar_cuotas_factura) ----
    // (detalle-factura 01-dic) Además de la cuota, trae dónde va en el flujo,
    // igual que el detalle de la nómina:
    //   - el ÚLTIMO cronograma en que se programó (una cuota rechazada se
    //     vuelve a programar en otro cronograma: manda el más reciente),
    //   - el archivo plano de ese cronograma y si ya se descargó,
    //   - la respuesta del banco a ese intento (con el motivo si la rechazó),
    //   - cuántas veces la ha rechazado el banco en total.
    $list_cuotasxfactura = $pdo->prepare(
        "SELECT  c.id_factura,
                 c.id_cuota,
                 c.fec_vencimiento,
                 c.val_cuota,
                 c.ind_pagada,
                 u.id_cronograma,
                 u.nom_cronograma,
                 u.fec_programacion,
                 u.id_archivo_plano,
                 u.nom_archivo,
                 u.archivo_generado,
                 u.fec_generacion,
                 u.estado_pago,
                 u.fec_pago,
                 u.id_codigo,
                 u.des_motivo,
                 COALESCE(r.cant_rechazos, 0)                      AS cant_rechazos
           FROM  tab_cuotasxfactura c
           LEFT JOIN LATERAL (
                 SELECT dc.id_cronograma,
                        ec.nom_cronograma,
                        ec.fec_programacion,
                        ap.id_archivo_plano,
                        ap.nom_archivo,
                        ap.ind_generado                            AS archivo_generado,
                        ap.fec_generacion,
                        pg.estado_pago,
                        pg.fec_pago,
                        pg.id_codigo,
                        pg.des_motivo
                   FROM tab_det_cronopagos dc
                   JOIN tab_enc_cronopagos ec ON ec.id_cronograma = dc.id_cronograma
                   LEFT JOIN LATERAL (
                        SELECT a.id_archivo_plano, a.nom_archivo, a.ind_generado, a.fec_generacion
                          FROM tab_det_archivo_plano da
                          JOIN tab_enc_archivo_plano a ON a.id_archivo_plano = da.id_archivo_plano
                         WHERE da.id_cronograma = dc.id_cronograma
                           AND da.id_factura    = dc.id_factura
                           AND da.id_cuota      = dc.id_cuota
                         ORDER BY a.id_archivo_plano DESC
                         LIMIT 1
                   ) ap ON TRUE
                   LEFT JOIN LATERAL (
                        SELECT p.estado_pago, p.fec_pago, p.id_codigo, cr.des_motivo
                          FROM tab_pagos_cxp p
                          LEFT JOIN tab_codigos_respuesta_banco cr ON cr.id_codigo = p.id_codigo
                                                                  AND cr.id_banco  = p.id_banco
                         WHERE p.id_factura    = dc.id_factura
                           AND p.id_cuota      = dc.id_cuota
                           AND p.id_cronograma = dc.id_cronograma
                         ORDER BY p.id_pago DESC
                         LIMIT 1
                   ) pg ON TRUE
                  WHERE dc.id_factura   = c.id_factura
                    AND dc.id_cuota     = c.id_cuota
                    AND ec.ind_borrado  = FALSE
                  ORDER BY dc.id_cronograma DESC
                  LIMIT 1
           ) u ON TRUE
           LEFT JOIN LATERAL (
                 SELECT COUNT(p.id_pago) AS cant_rechazos
                   FROM tab_pagos_cxp p
                  WHERE p.id_factura  = c.id_factura
                    AND p.id_cuota    = c.id_cuota
                    AND p.estado_pago = 3
           ) r ON TRUE
          WHERE  c.id_factura = :wid_factura
          ORDER BY c.id_cuota"
    );

    // ---- INSERT — fun_insert_cuentasxpagar (7 params) ----
    // >>> CAMBIA (comentario): son 7 parámetros, no 6.
    // id_factura, id_proveedor, id_ordencompra (OBLIGATORIA desde 04-dic-2026:
    // toda factura viene de una orden de compra aprobada),
    // fec_emision, fec_vencimiento, val_factura, num_cuotas
    // (val_saldo y las cuotas los ponen los triggers 3.1 y 4.1.
    //  La factura no se actualiza ni se borra.)
    // OJO: la tabla exige fec_vencimiento > fec_emision (estricto) aunque la
    // función deja pasar fechas iguales; validar en pantalla que sea mayor.
    $ins_cuentasxpagar = $pdo->prepare(
        "SELECT fun_insert_cuentasxpagar(
            :wid_factura,
            :wid_proveedor,
            :wid_ordencompra,
            :wfec_emision,
            :wfec_vencimiento,
            :wval_factura,
            :wnum_cuotas
        )"
    );

    // =========================================================================
    // 7. TAB_ENC_CRONOPAGOS / TAB_DET_CRONOPAGOS               (Tablas 9 y 10)
    // =========================================================================

    // ---- LISTADO DE CRONOGRAMAS ----
    // Trae cuántas cuotas tiene, cuántas pagó el banco DESDE ESTE cronograma
    // y cuántas rechazó. Un cronograma "pagado" puede tener rechazadas: se
    // cerró porque el banco ya respondió todo. Las rechazadas se reintentan
    // en otro cronograma, así que aquí siguen contando como rechazadas aunque
    // después se paguen desde el cronograma nuevo.
    $list_enc_cronopagos = $pdo->prepare(
        "SELECT  e.id_cronograma,
                 e.nom_cronograma,
                 e.fec_programacion,
                 e.total_a_pagar,
                 e.ind_estado,
                 (SELECT COUNT(d.id_cronograma)
                    FROM tab_det_cronopagos d
                   WHERE d.id_cronograma = e.id_cronograma)        AS cant_cuotas,
                 (SELECT COUNT(d.id_cronograma)
                    FROM tab_det_cronopagos d
                   WHERE d.id_cronograma = e.id_cronograma
                     AND EXISTS (SELECT 1
                                   FROM tab_pagos_cxp p
                                  WHERE p.id_cronograma = d.id_cronograma
                                    AND p.id_factura    = d.id_factura
                                    AND p.id_cuota      = d.id_cuota
                                    AND p.estado_pago   = 2)
                          -- (09-dic) La nota crédito cubrió toda la cuota: quedó pagada sin ir al banco
                          OR (d.val_a_pagar = 0 AND d.val_nota_credito > 0)) AS cant_pagadas,
                 (SELECT COUNT(d.id_cronograma)
                    FROM tab_det_cronopagos d
                   WHERE d.id_cronograma    = e.id_cronograma
                     AND d.val_a_pagar      = 0
                     AND d.val_nota_credito > 0)                   AS cant_pagadas_nc,
                 (SELECT COUNT(d.id_cronograma)
                    FROM tab_det_cronopagos d
                   WHERE d.id_cronograma = e.id_cronograma
                     AND EXISTS (SELECT 1
                                   FROM tab_pagos_cxp p
                                  WHERE p.id_cronograma = d.id_cronograma
                                    AND p.id_factura    = d.id_factura
                                    AND p.id_cuota      = d.id_cuota
                                    AND p.estado_pago   = 3)
                     AND NOT EXISTS (SELECT 1
                                       FROM tab_pagos_cxp p
                                      WHERE p.id_cronograma = d.id_cronograma
                                        AND p.id_factura    = d.id_factura
                                        AND p.id_cuota      = d.id_cuota
                                        AND p.estado_pago   = 2))  AS cant_rechazadas,
                 -- Proveedores distintos a los que paga el cronograma
                 (SELECT COUNT(DISTINCT c.id_proveedor)
                    FROM tab_det_cronopagos d
                    JOIN tab_cuentasxpagar  c ON c.id_factura = d.id_factura
                   WHERE d.id_cronograma = e.id_cronograma)        AS cant_proveedores,
                 -- (cxp-nomina 30-nov) Nóminas programadas: cuántas, cuántos
                 -- empleados y cuántos pagó o rechazó el banco DESDE ESTE cronograma
                 COALESCE(nom.cant_nominas, 0)                     AS cant_nominas,
                 COALESCE(nom.cant_empleados, 0)                   AS cant_empleados,
                 COALESCE(nom.emp_pagados, 0)                      AS emp_pagados,
                 COALESCE(nom.emp_rechazados, 0)                   AS emp_rechazados,
                 -- Archivo plano más reciente de este cronograma, de cuotas o de
                 -- nómina (y cuántos hay). Se llega por las cuotas del cronograma
                 -- para usar idx_detarch_cuota.
                 ap.id_archivo_plano,
                 ap.nom_archivo,
                 ap.ind_generado                                   AS archivo_generado,
                 COALESCE(ap.cant_archivos, 0)                     AS cant_archivos
           FROM  tab_enc_cronopagos e
           LEFT JOIN LATERAL (
                 SELECT a.id_archivo_plano,
                        a.nom_archivo,
                        a.ind_generado,
                        COUNT(a.id_archivo_plano) OVER () AS cant_archivos
                   FROM tab_enc_archivo_plano a
                  WHERE a.id_archivo_plano IN (SELECT da.id_archivo_plano
                                                 FROM tab_det_cronopagos    d
                                                 JOIN tab_det_archivo_plano da ON da.id_factura    = d.id_factura
                                                                              AND da.id_cuota      = d.id_cuota
                                                                              AND da.id_cronograma = d.id_cronograma
                                                WHERE d.id_cronograma = e.id_cronograma
                                               UNION
                                               SELECT dn.id_archivo_plano
                                                 FROM tab_det_archivo_nomina dn
                                                WHERE dn.id_cronograma = e.id_cronograma)
                  ORDER BY a.id_archivo_plano DESC
                  LIMIT 1
           ) ap ON TRUE
           LEFT JOIN LATERAL (
                 SELECT COUNT(DISTINCT n.id_cxp_nomina)                       AS cant_nominas,
                        COUNT(dc.id_empleado)                                 AS cant_empleados,
                        COUNT(n.id_cxp_nomina) FILTER (WHERE rp.estado_pago = 2)            AS emp_pagados,
                        COUNT(n.id_cxp_nomina) FILTER (WHERE rp.estado_pago = 3)            AS emp_rechazados
                   FROM tab_det_cronopagos_nomina n
                   JOIN tab_det_cxp_nomina        dc ON dc.id_cxp_nomina = n.id_cxp_nomina
                   LEFT JOIN LATERAL (
                         SELECT p.estado_pago
                           FROM tab_det_archivo_nomina da
                           JOIN tab_pagos_nomina       p  ON p.id_archivo_plano = da.id_archivo_plano
                                                         AND p.ano_nomina       = da.ano_nomina
                                                         AND p.mes_nomina       = da.mes_nomina
                                                         AND p.val_periodo      = da.val_periodo
                                                         AND p.id_empleado      = da.id_empleado
                          WHERE da.id_cronograma = n.id_cronograma
                            AND da.id_cxp_nomina = n.id_cxp_nomina
                            AND da.id_empleado   = dc.id_empleado
                          LIMIT 1
                   ) rp ON TRUE
                  WHERE n.id_cronograma = e.id_cronograma
           ) nom ON TRUE
          WHERE  e.ind_borrado = FALSE
          ORDER BY e.fec_programacion DESC, e.id_cronograma DESC"
    );

    // ---- UN CRONOGRAMA ----
    $get_enc_cronopagos = $pdo->prepare(
        "SELECT  id_cronograma,
                 nom_cronograma,
                 fec_programacion,
                 total_a_pagar,
                 ind_estado
           FROM  tab_enc_cronopagos
          WHERE  id_cronograma = :wid_cronograma
            AND  ind_borrado   = FALSE"
    );

    // ---- DETALLE DE UN CRONOGRAMA ----
    // Trae el estado de pago de cada cuota (estado_cuota) según lo que pasó
    // DESDE ESTE cronograma (una cuota rechazada aquí se paga en otro
    // cronograma, y aquí debe seguir viéndose como rechazada):
    //       PAGADA      el banco la aprobó desde este cronograma
    //       EN_ARCHIVO  está en un archivo plano sin respuesta del banco
    //       PENDIENTE   el banco respondió PENDIENTE (1)
    //       RECHAZADA   el banco la rechazó (3): se reprograma en otro cronograma
    //       SIN_ENVIAR  todavía no ha ido en ningún archivo plano
    $list_det_cronopagos = $pdo->prepare(
        "SELECT  d.id_cronograma,
                 d.id_factura,
                 d.id_cuota,
                 d.val_a_pagar,
                 d.val_nota_credito,                       -- (09-dic) notas crédito descontadas
                 c.val_cuota,
                 f.id_ordencompra,
                 c.fec_vencimiento,
                 c.ind_pagada,
                 f.id_proveedor,
                 t.nom_tercero,
                 ult.id_pago,
                 ult.estado_pago,
                 ult.fec_pago,
                 ult.id_archivo_plano,
                 ult.id_codigo,
                 ult.des_motivo,
                 (SELECT COUNT(p2.id_pago)
                    FROM tab_pagos_cxp p2
                   WHERE p2.id_cronograma = d.id_cronograma
                     AND p2.id_factura    = d.id_factura
                     AND p2.id_cuota      = d.id_cuota
                     AND p2.estado_pago   = 3)  AS cant_rechazos,
                 CASE
                     WHEN ult.estado_pago = 2 THEN 'PAGADA'
                     WHEN ult.estado_pago = 3 THEN 'RECHAZADA'
                     WHEN EXISTS (SELECT 1
                                    FROM tab_det_archivo_plano ap
                                   WHERE ap.id_cronograma = d.id_cronograma
                                     AND ap.id_factura    = d.id_factura
                                     AND ap.id_cuota      = d.id_cuota
                                     AND NOT EXISTS (SELECT 1
                                                       FROM tab_pagos_cxp p3
                                                      WHERE p3.id_archivo_plano = ap.id_archivo_plano
                                                        AND p3.id_factura       = ap.id_factura
                                                        AND p3.id_cuota         = ap.id_cuota))
                          THEN 'EN_ARCHIVO'
                     WHEN ult.estado_pago = 1 THEN 'PENDIENTE'
                     WHEN c.ind_pagada        THEN 'PAGADA'
                     ELSE 'SIN_ENVIAR'
                 END AS estado_cuota
           FROM  tab_det_cronopagos  d
           JOIN  tab_cuotasxfactura  c ON c.id_factura = d.id_factura AND c.id_cuota = d.id_cuota
           JOIN  tab_cuentasxpagar   f ON f.id_factura = d.id_factura
           JOIN  tab_terceros        t ON t.id_tercero = f.id_proveedor
           LEFT JOIN LATERAL (
                 SELECT  p.id_pago,
                         p.estado_pago,
                         p.fec_pago,
                         p.id_archivo_plano,
                         p.id_codigo,
                         cr.des_motivo
                   FROM  tab_pagos_cxp p
                   LEFT JOIN tab_codigos_respuesta_banco cr ON cr.id_codigo = p.id_codigo
                                                           AND cr.id_banco  = p.id_banco
                  WHERE  p.id_cronograma = d.id_cronograma
                    AND  p.id_factura    = d.id_factura
                    AND  p.id_cuota      = d.id_cuota
                  ORDER BY p.id_pago DESC
                  LIMIT 1
           ) ult ON TRUE
          WHERE  d.id_cronograma = :wid_cronograma
          ORDER BY t.nom_tercero, d.id_factura, d.id_cuota"
    );

    // ---- CUOTAS DISPONIBLES PARA ARMAR UN CRONOGRAMA ----
    // Primera cuota pendiente de cada factura que no esté programada en otro
    // cronograma. >>> CAMBIA: una cuota que el banco RECHAZÓ en su cronograma
    // vuelve a estar disponible para un cronograma nuevo (fue_rechazada = TRUE).
    // Misma regla que fun_insert_det_cronopagos.
    $list_cuotas_pendientes = $pdo->prepare(
        "SELECT  c.id_factura,
                 c.id_cuota,
                 c.fec_vencimiento,
                 c.val_cuota,
                 f.id_proveedor,
                 f.id_ordencompra,                         -- (09-dic) prioridad de las notas crédito
                 t.nom_tercero,
                 EXISTS (SELECT 1
                           FROM tab_pagos_cxp p
                          WHERE p.id_factura  = c.id_factura
                            AND p.id_cuota    = c.id_cuota
                            AND p.estado_pago = 3) AS fue_rechazada
           FROM  tab_cuotasxfactura  c
           JOIN  tab_cuentasxpagar   f ON f.id_factura = c.id_factura
           JOIN  tab_terceros        t ON t.id_tercero = f.id_proveedor
          WHERE  c.ind_pagada = FALSE
            AND  NOT EXISTS (
                    SELECT 1
                      FROM tab_cuotasxfactura c2
                     WHERE c2.id_factura = c.id_factura
                       AND c2.ind_pagada = FALSE
                       AND c2.id_cuota   < c.id_cuota
                 )
            AND  NOT EXISTS (
                    SELECT 1
                      FROM tab_det_cronopagos dc
                     WHERE dc.id_factura = c.id_factura
                       AND dc.id_cuota   = c.id_cuota
                       AND NOT EXISTS (SELECT 1
                                         FROM tab_pagos_cxp p
                                        WHERE p.id_cronograma = dc.id_cronograma
                                          AND p.id_factura    = dc.id_factura
                                          AND p.id_cuota      = dc.id_cuota
                                          AND p.estado_pago   = 3)
                 )
          ORDER BY c.fec_vencimiento"
    );

    // ---- VENCIMIENTO DE UNA CUOTA (validación en pantalla) ----
    $get_venc_cuota = $pdo->prepare(
        "SELECT  fec_vencimiento
           FROM  tab_cuotasxfactura
          WHERE  id_factura = :wid_factura
            AND  id_cuota   = :wid_cuota"
    );

    // ---- VENCIMIENTO MÁS LEJANO DE LAS CUOTAS DE UN CRONOGRAMA ----
    $get_max_venc_cronograma = $pdo->prepare(
        "SELECT  MAX(c.fec_vencimiento)
           FROM  tab_det_cronopagos  d
           JOIN  tab_cuotasxfactura  c ON c.id_factura = d.id_factura
                                      AND c.id_cuota   = d.id_cuota
          WHERE  d.id_cronograma = :wid_cronograma"
    );

    // ---- INSERT — fun_insert_enc_cronopagos (2 params) ----
    // nom_cronograma, fec_programacion
    // (trg_validar_fecha_cronograma rechaza días que no sean de pago y festivos)
    // fun_crear_cronograma (3 params): encabezado + todas sus cuotas en UNA
    // llamada; la base de datos deshace todo si una cuota falla.
    // :wcuotas es un arreglo JSON [{"id_factura":..,"id_cuota":..}, ...].
    // >>> CAMBIA (cxp-nomina 30-nov): 4 params. :wnominas es un arreglo JSON
    //     [{"id_cxp_nomina":..}, ...] con las nóminas a programar. Debe ir al
    //     menos una cuota o una nómina.
    $crear_cronograma = $pdo->prepare(
        "SELECT fun_crear_cronograma(
            :wnom_cronograma,
            :wfec_programacion,
            CAST(:wcuotas AS JSONB),
            CAST(:wnominas AS JSONB)
        )"
    );

    // =====================================================================
    // (09-dic) NOTAS CRÉDITO DEL PROVEEDOR (son de Compras: vw_notas_credito_compro
    // y tab_aplica_nc_compro; Tesorería solo las lee y usa sus funciones)
    // =====================================================================
    // Notas con saldo por aplicar (para sugerir y elegir al programar)
    $list_notas_credito_por_aplicar = $pdo->prepare(
        "SELECT  v.id_devolucion,
                 v.id_conformidad,
                 v.id_proveedor,
                 v.id_ordencompra,
                 v.num_nota_credito,
                 v.fec_resolucion,
                 v.val_nota,
                 v.val_saldo
           FROM  vw_notas_credito_compro v
          WHERE  v.val_saldo > 0
          ORDER  BY v.id_proveedor, v.fec_resolucion, v.id_devolucion, v.id_conformidad"
    );

    // Notas aplicadas en las cuotas de un cronograma (sin las liberadas)
    $list_nc_de_cronograma = $pdo->prepare(
        "SELECT  a.id_factura,
                 a.id_cuota,
                 a.id_devolucion,
                 a.id_conformidad,
                 v.num_nota_credito,
                 v.id_ordencompra,
                 v.fec_resolucion,
                 v.val_saldo,
                 a.val_aplicado,
                 a.ind_modo,
                 a.ind_estado
           FROM  tab_aplica_nc_compro a
           JOIN  vw_notas_credito_compro v ON v.id_devolucion  = a.id_devolucion
                                          AND v.id_conformidad = a.id_conformidad
          WHERE  a.id_cronograma = :wid_cronograma
            AND  a.ind_estado   <> 3
          ORDER  BY a.id_factura, a.id_cuota, a.id_aplicacion"
    );

    // Cambiar las notas de una cuota de un cronograma pendiente (fun_cambiar_nc_cronograma)
    // :wnotas es un arreglo JSON [{"id_devolucion":..,"id_conformidad":..,"valor":..}]
    $cambiar_nc_cronograma = $pdo->prepare(
        "SELECT fun_cambiar_nc_cronograma(
            :wid_cronograma,
            :wid_factura,
            :wid_cuota,
            CAST(:wmodo AS CHAR(1)),
            CAST(:wnotas AS JSONB)
        )"
    );

    // ¿Se pueden elegir las notas a mano? (Parámetros de Tesorería)
    $get_nc_manual = $pdo->prepare(
        "SELECT  COALESCE(p.ind_nc_manual, TRUE) AS ind_nc_manual
           FROM  tab_pmtros_tescxp p
          WHERE  p.ind_borrado = FALSE
          ORDER  BY p.id_empresa
          LIMIT  1"
    );

    // Cambiar el parámetro (fun_update_nc_manual_tescxp)
    $upd_nc_manual = $pdo->prepare(
        "SELECT fun_update_nc_manual_tescxp(:wid_empresa, CAST(:wind_nc_manual AS BOOLEAN))"
    );

    // ---- INSERT — fun_insert_det_cronopagos (3 params) ----
    // id_cronograma, id_factura, id_cuota
    // (val_a_pagar lo pone trg_val_a_pagar_cronograma y total_a_pagar
    //  lo recalcula trg_calcular_total_cronograma)

    // ---- UPDATE — fun_update_enc_cronopagos (3 params) ----
    $upd_enc_cronopagos = $pdo->prepare(
        "SELECT fun_update_enc_cronopagos(
            :wid_cronograma,
            :wnom_cronograma,
            :wfec_programacion
        )"
    );

    // ---- DELETE — fun_delete_enc_cronopagos (1 param) — borrado lógico ----
    // Solo cronogramas vacíos. (en fun_deletes_tescxp.sql)
    $del_enc_cronopagos = $pdo->prepare(
        "SELECT fun_delete_enc_cronopagos(:wid_cronograma)"
    );

    // ---- DELETE — fun_delete_det_cronopagos (3 params) — borrado físico ----
    // No deja borrar la última cuota del cronograma ni una cuota que esté en
    // un archivo plano. (en fun_deletes_tescxp.sql)
    $del_det_cronopagos = $pdo->prepare(
        "SELECT fun_delete_det_cronopagos(
            :wid_cronograma,
            :wid_factura,
            :wid_cuota
        )"
    );

    // ---- CRONOGRAMAS PARA GENERAR ARCHIVO PLANO ----
    // >>> CAMBIA: solo los PENDIENTES (ind_estado = FALSE). Un cronograma que
    //     el banco ya respondió queda cerrado aunque tenga cuotas rechazadas;
    //     esas cuotas se reprograman en un cronograma nuevo.
    $list_cronogramas_pendientes = $pdo->prepare(
        "SELECT  e.id_cronograma,
                 e.nom_cronograma,
                 e.fec_programacion,
                 e.total_a_pagar
           FROM  tab_enc_cronopagos e
          WHERE  e.ind_borrado = FALSE
            AND  e.ind_estado  = FALSE
          ORDER BY e.fec_programacion"
    );

    // ---- ¿EL CRONOGRAMA YA TIENE LÍNEAS EN ARCHIVOS PLANOS? ----
    // >>> CAMBIA: id_cronograma ya no está en el encabezado del archivo plano,
    //     ahora está en el detalle. Devuelve si tiene líneas y si alguna está
    //     en un archivo ya generado (que es lo que bloquea editar el detalle).
    $check_crono_con_archivo = $pdo->prepare(
        "SELECT  EXISTS (
                    SELECT 1
                      FROM tab_det_archivo_plano d
                     WHERE d.id_cronograma = :wid_cronograma
                 ) AS tiene_archivo,
                 EXISTS (
                    SELECT 1
                      FROM tab_det_archivo_plano d
                      JOIN tab_enc_archivo_plano e ON e.id_archivo_plano = d.id_archivo_plano
                     WHERE d.id_cronograma = :wid_cronograma2
                       AND e.ind_generado  = TRUE
                 ) AS tiene_archivo_generado"
    );
    // (PDO_PGSQL no permite repetir un placeholder: mandar el mismo valor en
    //  :wid_cronograma y :wid_cronograma2)

    // =========================================================================
    // 8. TAB_TIPOS_PAGO                                             (Tabla 11)
    // =========================================================================
    // ELIMINADA: el encabezado del archivo plano es el mismo para todos los
    // pagos. Si un archivo es de PROVEEDORES, NÓMINA o INVERSIONES se sabe por
    // su tabla de detalle (ver tipo_archivo en $list_enc_archivo_plano).

    // =========================================================================
    // 9. TAB_ENC_ARCHIVO_PLANO / TAB_DET_ARCHIVO_PLANO        (Tablas 12 y 13)
    // =========================================================================
    // >>> CAMBIA todo el bloque. Con el modelo nuevo:
    //     - El ENCABEZADO guarda la cuenta de origen (id_empresa, cta_empresa,
    //       id_banco, ind_tipocuenta), nom_empresa y fecha_aplicacion. Ya no
    //       está atado a un cronograma. Es el mismo para todos los archivos.
    //     - El DETALLE guarda id_cronograma y una copia de los datos del
    //       beneficiario (id_tipo, nom_tercero, id_banco, ind_tipocuenta,
    //       cta_proveedor), para que el archivo conserve lo que se envió.
    //     - Un mismo archivo puede llevar cuotas de varios cronogramas.
    //     - Una cuota puede estar en varios archivos solo como reintento: cada
    //       archivo anterior debe tener su pago RECHAZADO.

    // ---- CUOTAS DE UN CRONOGRAMA DISPONIBLES PARA UN ARCHIVO PLANO ----
    // (una fila por cuota; las cuentas del proveedor se traen aparte)
    // id_tipo (NIT, CC...) sale de tab_terceros y se copia al detalle del archivo.
    // >>> CAMBIA: una cuota está disponible si no ha ido al banco desde ESTE
    //     cronograma y, si fue en otro cronograma, el banco la rechazó allí
    //     (es_reintento = TRUE). Si está en un archivo sin respuesta, PENDIENTE
    //     o APROBADO, no sale. Misma regla que fun_insert_det_archivo_plano.
    $list_cuotas_de_cronograma = $pdo->prepare(
        "SELECT  d.id_cronograma,
                 d.id_factura,
                 d.id_cuota,
                 d.val_a_pagar,
                 c.fec_vencimiento,          -- (01-dic) para ver todas las cuotas del proveedor en Nuevo archivo plano
                 f.id_proveedor,
                 t.id_tipo,
                 t.nom_tercero,
                 -- TRUE si la cuota ya estuvo en otro archivo y el banco la
                 -- rechazó (por el filtro de abajo, todas sus líneas previas
                 -- están rechazadas): es un reintento.
                 EXISTS (
                    SELECT 1
                      FROM tab_det_archivo_plano ap2
                     WHERE ap2.id_factura = d.id_factura
                       AND ap2.id_cuota   = d.id_cuota
                 ) AS es_reintento
           FROM  tab_det_cronopagos  d
           JOIN  tab_cuentasxpagar   f ON f.id_factura = d.id_factura
           JOIN  tab_terceros        t ON t.id_tercero = f.id_proveedor
           JOIN  tab_cuotasxfactura  c ON c.id_factura = d.id_factura
                                      AND c.id_cuota   = d.id_cuota
          WHERE  d.id_cronograma = :wid_cronograma
            AND  c.ind_pagada    = FALSE
            AND  NOT EXISTS (
                    SELECT 1
                      FROM tab_det_archivo_plano ap0
                     WHERE ap0.id_cronograma = d.id_cronograma
                       AND ap0.id_factura    = d.id_factura
                       AND ap0.id_cuota      = d.id_cuota
                 )
            AND  NOT EXISTS (
                    SELECT 1
                      FROM tab_det_archivo_plano ap
                     WHERE ap.id_factura = d.id_factura
                       AND ap.id_cuota   = d.id_cuota
                       AND NOT EXISTS (
                               SELECT 1
                                 FROM tab_pagos_cxp p
                                WHERE p.id_archivo_plano = ap.id_archivo_plano
                                  AND p.id_cronograma    = ap.id_cronograma
                                  AND p.id_factura       = ap.id_factura
                                  AND p.id_cuota         = ap.id_cuota
                                  AND p.estado_pago      = 3
                           )
                 )
          ORDER BY t.nom_tercero, d.id_factura, d.id_cuota"
    );

    // ---- CUENTAS ACTIVAS DE LOS PROVEEDORES DE UN CRONOGRAMA ----
    // (se agrupa en PHP por id_proveedor para pintar un select por proveedor)
    $list_ctas_prov_de_cronograma = $pdo->prepare(
        "SELECT DISTINCT
                 bp.id_proveedor,
                 bp.cta_proveedor,
                 bp.id_banco,
                 b.nom_banco,
                 bp.ind_tipocuenta
           FROM  tab_det_cronopagos  d
           JOIN  tab_cuentasxpagar   f  ON f.id_factura    = d.id_factura
           JOIN  tab_bancoxprov      bp ON bp.id_proveedor = f.id_proveedor
           JOIN  tab_bancos          b  ON b.id_banco      = bp.id_banco
          WHERE  d.id_cronograma = :wid_cronograma
            AND  bp.ind_borrado  = FALSE
            AND  b.ind_borrado   = FALSE
            AND  b.ind_estado    = TRUE
          ORDER BY bp.id_proveedor, b.nom_banco, bp.cta_proveedor"
    );

    // ---- PROVEEDORES DE UN CRONOGRAMA SIN CUENTA UTILIZABLE ----
    // >>> CAMBIA: ahora también cuenta como "sin cuenta" el proveedor cuyas
    //     cuentas están todas en bancos borrados o inactivos, igual que el
    //     filtro de $list_ctas_prov_de_cronograma.
    $list_prov_sin_cuenta = $pdo->prepare(
        "SELECT DISTINCT
                 f.id_proveedor,
                 t.nom_tercero
           FROM  tab_det_cronopagos  d
           JOIN  tab_cuentasxpagar   f ON f.id_factura = d.id_factura
           JOIN  tab_terceros        t ON t.id_tercero = f.id_proveedor
          WHERE  d.id_cronograma = :wid_cronograma
            AND  NOT EXISTS (
                    SELECT 1
                      FROM tab_bancoxprov bp
                      JOIN tab_bancos     b ON b.id_banco = bp.id_banco
                     WHERE bp.id_proveedor = f.id_proveedor
                       AND bp.ind_borrado  = FALSE
                       AND b.ind_borrado   = FALSE
                       AND b.ind_estado    = TRUE
                 )
          ORDER BY t.nom_tercero"
    );

    // ---- LISTADO DE ARCHIVOS PLANOS (ENCABEZADO) ----
    // tipo_archivo: PROVEEDORES / NOMINA / INVERSION, según la tabla de detalle.
    // cant_lineas / total: cuotas (proveedores), empleados (nómina) o cuotas de
    // inversión. nom_aprobados / nom_rechazados: respuesta del banco en los
    // archivos de nómina e inversiones (sus secciones en Archivo Plano muestran
    // "Esperando banco", "Pagado"...).
    $list_enc_archivo_plano = $pdo->prepare(
        "SELECT  a.id_archivo_plano,
                 a.nom_archivo,
                 a.id_empresa,
                 a.nom_empresa,
                 a.cta_empresa,
                 a.id_banco,
                 b.nom_banco,
                 a.ind_tipocuenta,
                 a.fecha_aplicacion,
                 a.fec_generacion,
                 a.ind_generado,
                 -- Foto de la primera descarga y cuántas veces se ha descargado
                 -- (tescxp_db.sql)
                 a.cant_lineas_gen,
                 a.val_total_gen,
                 (SELECT COUNT(dd.id_descarga) FROM tab_descargas_archivo_plano dd WHERE dd.id_archivo_plano = a.id_archivo_plano) AS cant_descargas,
                 -- Alertas de seguridad para la lista: descargas distintas a la foto e
                 -- inconsistencias de la respuesta del banco. La misma inconsistencia
                 -- registrada en varios intentos de importar cuenta una sola vez (igual
                 -- que en el detalle).
                 (SELECT COUNT(dd.id_descarga) FROM tab_descargas_archivo_plano dd
                   WHERE dd.id_archivo_plano = a.id_archivo_plano AND dd.ind_coincide = FALSE) AS cant_desc_distintas,
                 (SELECT COUNT(x.num_linea) FROM (SELECT DISTINCT ir.num_linea, ir.nom_campo, ir.val_banco, ir.val_erp
                                          FROM tab_inconsistencias_respuesta ir
                                         WHERE ir.id_archivo_plano = a.id_archivo_plano) x) AS cant_inconsistencias,
                 -- Líneas con respuesta del banco (aprobada o rechazada), de cualquier
                 -- tipo de archivo. Si ya respondió todas, las alertas quedan resueltas
                 -- (la importación es todo o nada: una inconsistencia deja líneas sin respuesta).
                 (SELECT COUNT(p.id_pago) FROM tab_pagos_cxp       p WHERE p.id_archivo_plano = a.id_archivo_plano AND p.estado_pago IN (2, 3))
               + (SELECT COUNT(p.id_pago_nomina) FROM tab_pagos_nomina    p WHERE p.id_archivo_plano = a.id_archivo_plano AND p.estado_pago IN (2, 3))
               + (SELECT COUNT(p.id_pago_inversion) FROM tab_pagos_inversion p WHERE p.id_archivo_plano = a.id_archivo_plano AND p.estado_pago IN (2, 3)) AS cant_con_respuesta,
                 -- El encabezado no guarda el tipo: sale de la tabla de detalle
                 -- que tiene sus líneas (mismo criterio que fun_tipo_archivo_plano).
                 t.tipo_archivo,
                 CASE t.tipo_archivo WHEN 'NOMINA'    THEN 'NÓMINA'
                                     WHEN 'INVERSION' THEN 'INVERSIONES'
                                     ELSE 'PROVEEDORES' END        AS nom_tipo_pago,
                 (t.tipo_archivo = 'NOMINA')                       AS ind_nomina,
                 (t.tipo_archivo = 'INVERSION')                    AS ind_inversion,
                 -- Periodo de nómina: el de sus líneas (un archivo de nómina es de un solo periodo)
                 pn.ano_nomina,
                 pn.mes_nomina,
                 pn.val_periodo,
                 -- (cxp-nomina 30-nov) Cronograma y cuenta por pagar de la que salió
                 -- (NULL en los archivos que Nómina enviaba directo)
                 pn.id_cronograma,
                 pn.id_cxp_nomina,
                 cpn.nom_cronograma,
                 cxn.nom_cxp_nomina,
                 -- Inversiones: cuántos inversores / proyectos y hasta qué vencimiento
                 vi.cant_inversores,
                 vi.cant_proyectos,
                 vi.max_vencimiento,
                 CASE t.tipo_archivo
                      WHEN 'NOMINA'    THEN (SELECT COUNT(n.id_empleado) FROM tab_det_archivo_nomina    n WHERE n.id_archivo_plano = a.id_archivo_plano)
                      WHEN 'INVERSION' THEN (SELECT COUNT(i.id_inversor) FROM tab_det_archivo_inversion i WHERE i.id_archivo_plano = a.id_archivo_plano)
                      ELSE                  (SELECT COUNT(d.id_factura) FROM tab_det_archivo_plano     d WHERE d.id_archivo_plano = a.id_archivo_plano)
                 END AS cant_lineas,
                 CASE t.tipo_archivo
                      WHEN 'NOMINA'    THEN (SELECT COALESCE(SUM(n.val_a_pagar), 0) FROM tab_det_archivo_nomina    n WHERE n.id_archivo_plano = a.id_archivo_plano)
                      WHEN 'INVERSION' THEN (SELECT COALESCE(SUM(i.val_a_pagar), 0) FROM tab_det_archivo_inversion i WHERE i.id_archivo_plano = a.id_archivo_plano)
                      ELSE                  (SELECT COALESCE(SUM(d.val_a_pagar), 0) FROM tab_det_archivo_plano     d WHERE d.id_archivo_plano = a.id_archivo_plano)
                 END AS total,
                 -- Respuestas del banco en archivos de nómina o de inversiones
                 (SELECT COUNT(p.id_pago_nomina) FROM tab_pagos_nomina    p WHERE p.id_archivo_plano = a.id_archivo_plano AND p.estado_pago = 2)
               + (SELECT COUNT(p.id_pago_inversion) FROM tab_pagos_inversion p WHERE p.id_archivo_plano = a.id_archivo_plano AND p.estado_pago = 2) AS nom_aprobados,
                 (SELECT COUNT(p.id_pago_nomina) FROM tab_pagos_nomina    p WHERE p.id_archivo_plano = a.id_archivo_plano AND p.estado_pago = 3)
               + (SELECT COUNT(p.id_pago_inversion) FROM tab_pagos_inversion p WHERE p.id_archivo_plano = a.id_archivo_plano AND p.estado_pago = 3) AS nom_rechazados
           FROM  tab_enc_archivo_plano a
           JOIN  tab_bancos            b  ON b.id_banco = a.id_banco
           CROSS JOIN LATERAL (
                 SELECT CASE WHEN EXISTS (SELECT 1 FROM tab_det_archivo_nomina    n WHERE n.id_archivo_plano = a.id_archivo_plano) THEN 'NOMINA'
                             WHEN EXISTS (SELECT 1 FROM tab_det_archivo_inversion i WHERE i.id_archivo_plano = a.id_archivo_plano) THEN 'INVERSION'
                             ELSE 'PROVEEDORES' END AS tipo_archivo
           ) t
           LEFT JOIN LATERAL (
                 SELECT n.ano_nomina, n.mes_nomina, n.val_periodo, n.id_cronograma, n.id_cxp_nomina
                   FROM tab_det_archivo_nomina n
                  WHERE n.id_archivo_plano = a.id_archivo_plano
                  LIMIT 1
           ) pn ON TRUE
           LEFT JOIN tab_enc_cronopagos cpn ON cpn.id_cronograma = pn.id_cronograma
           LEFT JOIN tab_enc_cxp_nomina cxn ON cxn.id_cxp_nomina = pn.id_cxp_nomina
           LEFT JOIN LATERAL (
                 SELECT COUNT(DISTINCT i.id_inversor) AS cant_inversores,
                        COUNT(DISTINCT i.id_proyecto) AS cant_proyectos,
                        MAX(c.fec_vencimiento)        AS max_vencimiento
                   FROM tab_det_archivo_inversion i
                   JOIN tab_cuotas_inversion      c ON c.id_proyecto = i.id_proyecto
                                                   AND c.id_inversor = i.id_inversor
                                                   AND c.id_cuota    = i.id_cuota
                  WHERE i.id_archivo_plano = a.id_archivo_plano
                 HAVING COUNT(i.id_inversor) > 0
           ) vi ON TRUE
          ORDER BY a.id_archivo_plano DESC"
    );

    // ---- REGISTRAR UNA DESCARGA (foto + bitácora) ----
    // La primera descarga guarda cantidad y total en el encabezado;
    // todas quedan en tab_descargas_archivo_plano con usuario, IP y hora.
    $registrar_descarga_archivo = $pdo->prepare(
        "SELECT  num_descarga, ind_coincide, cant_lineas_gen, val_total_gen
           FROM  fun_registrar_descarga_archivo(
                     :wid_archivo_plano,
                     :wcant_lineas,
                     :wval_total,
                     :wip_conexion
                 )"
    );

    // ---- DESCARGAS DE UN ARCHIVO PLANO (bitácora) ----
    $list_descargas_archivo = $pdo->prepare(
        "SELECT  num_descarga,
                 id_usuario,
                 ip_conexion,
                 fec_descarga,
                 cant_lineas,
                 val_total,
                 ind_coincide
           FROM  tab_descargas_archivo_plano
          WHERE  id_archivo_plano = :wid_archivo_plano
          ORDER BY num_descarga"
    );

    // ---- REGISTRAR UNA INCONSISTENCIA EN LA RESPUESTA DEL BANCO ----
    // fun_insert_inconsistencia_respuesta (7 params). El usuario y la fecha
    // los pone la base de datos (trg_usuario_inconsistencia).
    $ins_inconsistencia_respuesta = $pdo->prepare(
        "SELECT fun_insert_inconsistencia_respuesta(
            :wid_archivo_plano,
            :wnum_linea,
            :wnom_beneficiario,
            :wnom_campo,
            :wval_banco,
            :wval_erp,
            :westado_respuesta
        )"
    );

    // ---- ¿EL BANCO RESPONDIÓ POR MÁS DINERO QUE LA "FOTO"? ----
    // fun_validar_total_respuesta (2 params): si es así, la propia función
    // registra la inconsistencia TOTAL. Devuelve una fila solo en ese caso
    // ("SELECT 1 WHERE": un booleano puede llegar como 't'/'f').
    $validar_total_respuesta = $pdo->prepare(
        "SELECT 1 WHERE fun_validar_total_respuesta(:wid_archivo_plano, :wsuma_banco)"
    );

    // ---- INCONSISTENCIAS DE UN ARCHIVO PLANO ----
    $list_inconsistencias_archivo = $pdo->prepare(
        "SELECT  num_linea,
                 nom_beneficiario,
                 nom_campo,
                 val_banco,
                 val_erp,
                 estado_respuesta,
                 id_usuario,
                 fec_registro
           FROM  tab_inconsistencias_respuesta
          WHERE  id_archivo_plano = :wid_archivo_plano
          ORDER BY fec_registro DESC, num_linea"
    );

    // ---- UN ARCHIVO PLANO (ENCABEZADO) ----
    $get_enc_archivo_plano = $pdo->prepare(
        "SELECT  a.id_archivo_plano,
                 a.nom_archivo,
                 a.id_empresa,
                 a.nom_empresa,
                 a.cta_empresa,
                 a.id_banco,
                 b.nom_banco,
                 a.ind_tipocuenta,
                 a.fecha_aplicacion,
                 a.fec_generacion,
                 a.ind_generado,
                 -- Foto de la primera descarga y cuántas veces se ha descargado
                 -- (tescxp_db.sql)
                 a.cant_lineas_gen,
                 a.val_total_gen,
                 (SELECT COUNT(dd.id_descarga) FROM tab_descargas_archivo_plano dd WHERE dd.id_archivo_plano = a.id_archivo_plano) AS cant_descargas,
                 -- Alertas de seguridad para la lista: descargas distintas a la foto e
                 -- inconsistencias de la respuesta del banco. La misma inconsistencia
                 -- registrada en varios intentos de importar cuenta una sola vez (igual
                 -- que en el detalle).
                 (SELECT COUNT(dd.id_descarga) FROM tab_descargas_archivo_plano dd
                   WHERE dd.id_archivo_plano = a.id_archivo_plano AND dd.ind_coincide = FALSE) AS cant_desc_distintas,
                 (SELECT COUNT(x.num_linea) FROM (SELECT DISTINCT ir.num_linea, ir.nom_campo, ir.val_banco, ir.val_erp
                                          FROM tab_inconsistencias_respuesta ir
                                         WHERE ir.id_archivo_plano = a.id_archivo_plano) x) AS cant_inconsistencias,
                 -- Líneas con respuesta del banco (aprobada o rechazada), de cualquier
                 -- tipo de archivo. Si ya respondió todas, las alertas quedan resueltas
                 -- (la importación es todo o nada: una inconsistencia deja líneas sin respuesta).
                 (SELECT COUNT(p.id_pago) FROM tab_pagos_cxp       p WHERE p.id_archivo_plano = a.id_archivo_plano AND p.estado_pago IN (2, 3))
               + (SELECT COUNT(p.id_pago_nomina) FROM tab_pagos_nomina    p WHERE p.id_archivo_plano = a.id_archivo_plano AND p.estado_pago IN (2, 3))
               + (SELECT COUNT(p.id_pago_inversion) FROM tab_pagos_inversion p WHERE p.id_archivo_plano = a.id_archivo_plano AND p.estado_pago IN (2, 3)) AS cant_con_respuesta,
                 -- El encabezado no guarda el tipo: sale de la tabla de detalle
                 -- que tiene sus líneas (mismo criterio que fun_tipo_archivo_plano).
                 t.tipo_archivo,
                 CASE t.tipo_archivo WHEN 'NOMINA'    THEN 'NÓMINA'
                                     WHEN 'INVERSION' THEN 'INVERSIONES'
                                     ELSE 'PROVEEDORES' END        AS nom_tipo_pago,
                 (t.tipo_archivo = 'NOMINA')                       AS ind_nomina,
                 (t.tipo_archivo = 'INVERSION')                    AS ind_inversion,
                 -- Periodo de nómina: el de sus líneas (un archivo de nómina es de un solo periodo)
                 pn.ano_nomina,
                 pn.mes_nomina,
                 pn.val_periodo,
                 -- (cxp-nomina 30-nov) Cronograma y cuenta por pagar de la que salió
                 -- (NULL en los archivos que Nómina enviaba directo)
                 pn.id_cronograma,
                 pn.id_cxp_nomina,
                 cpn.nom_cronograma,
                 cxn.nom_cxp_nomina,
                 -- Inversiones: cuántos inversores / proyectos y hasta qué vencimiento
                 vi.cant_inversores,
                 vi.cant_proyectos,
                 vi.max_vencimiento
           FROM  tab_enc_archivo_plano a
           JOIN  tab_bancos            b  ON b.id_banco = a.id_banco
           CROSS JOIN LATERAL (
                 SELECT CASE WHEN EXISTS (SELECT 1 FROM tab_det_archivo_nomina    n WHERE n.id_archivo_plano = a.id_archivo_plano) THEN 'NOMINA'
                             WHEN EXISTS (SELECT 1 FROM tab_det_archivo_inversion i WHERE i.id_archivo_plano = a.id_archivo_plano) THEN 'INVERSION'
                             ELSE 'PROVEEDORES' END AS tipo_archivo
           ) t
           LEFT JOIN LATERAL (
                 SELECT n.ano_nomina, n.mes_nomina, n.val_periodo, n.id_cronograma, n.id_cxp_nomina
                   FROM tab_det_archivo_nomina n
                  WHERE n.id_archivo_plano = a.id_archivo_plano
                  LIMIT 1
           ) pn ON TRUE
           LEFT JOIN tab_enc_cronopagos cpn ON cpn.id_cronograma = pn.id_cronograma
           LEFT JOIN tab_enc_cxp_nomina cxn ON cxn.id_cxp_nomina = pn.id_cxp_nomina
           LEFT JOIN LATERAL (
                 SELECT COUNT(DISTINCT i.id_inversor) AS cant_inversores,
                        COUNT(DISTINCT i.id_proyecto) AS cant_proyectos,
                        MAX(c.fec_vencimiento)        AS max_vencimiento
                   FROM tab_det_archivo_inversion i
                   JOIN tab_cuotas_inversion      c ON c.id_proyecto = i.id_proyecto
                                                   AND c.id_inversor = i.id_inversor
                                                   AND c.id_cuota    = i.id_cuota
                  WHERE i.id_archivo_plano = a.id_archivo_plano
                 HAVING COUNT(i.id_inversor) > 0
           ) vi ON TRUE
          WHERE  a.id_archivo_plano = :wid_archivo_plano"
    );

    // ---- DETALLE DE UN ARCHIVO PLANO ----
    // nom_tercero, id_tipo, banco y tipo de cuenta son la copia guardada el
    // día que se armó el archivo; no se vuelven a leer de los maestros.
    $list_det_archivo_plano = $pdo->prepare(
        "SELECT  d.id_archivo_plano,
                 d.id_cronograma,
                 d.id_factura,
                 d.id_cuota,
                 d.id_tipo,
                 d.id_proveedor,
                 d.nom_tercero,
                 d.id_banco,
                 b.nom_banco,
                 d.ind_tipocuenta,
                 d.cta_proveedor,
                 d.val_a_pagar,
                 d.concepto
           FROM  tab_det_archivo_plano d
           JOIN  tab_bancos            b ON b.id_banco = d.id_banco
          WHERE  d.id_archivo_plano = :wid_archivo_plano
          ORDER BY d.nom_tercero, d.id_factura, d.id_cuota"
    );

    // ---- TOTAL Y CANTIDAD DE REGISTROS (registro de control del archivo) ----
    $sum_det_archivo_plano = $pdo->prepare(
        "SELECT  COUNT(id_factura)                        AS cant_registros,
                 COALESCE(SUM(val_a_pagar), 0)   AS total_a_debitar
           FROM  tab_det_archivo_plano
          WHERE  id_archivo_plano = :wid_archivo_plano"
    );

    // ---- INSERT — fun_insert_enc_archivo_plano (7 params) ----
    // Confirmada contra fun_inserts_tescxp.sql.
    // nom_archivo, id_empresa, nom_empresa, id_banco, ind_tipocuenta,
    // cta_empresa, fecha_aplicacion (el tipo de pago ya no existe)
    // (id_archivo_plano se autogenera; fec_generacion queda NULL e
    //  ind_generado en FALSE)
    // id_banco e ind_tipocuenta deben ser los de la cuenta elegida: traerlos
    // con $get_cta_empresa, y que la función valide que coinciden con
    // tab_ctas_empresa.
    // fun_crear_archivo_plano (8 params): encabezado + todas sus líneas en UNA
    // llamada; la base de datos deshace todo si una línea falla.
    // :wdetalle es un arreglo JSON con las líneas (ver fun_inserts_tescxp.sql).
    $crear_archivo_plano = $pdo->prepare(
        "SELECT fun_crear_archivo_plano(
            :wnom_archivo,
            :wid_empresa,
            :wnom_empresa,
            :wid_banco,
            :wind_tipocuenta,
            :wcta_empresa,
            :wfecha_aplicacion,
            CAST(:wdetalle AS JSONB)
        )"
    );

    // ---- INSERT — fun_insert_det_archivo_plano (11 params) ----
    // Confirmada contra fun_inserts_tescxp.sql.
    // id_archivo_plano, id_cronograma, id_factura, id_cuota, id_tipo,
    // id_proveedor, nom_tercero, id_banco, ind_tipocuenta, cta_proveedor,
    // concepto (concepto admite NULL)
    // id_banco e ind_tipocuenta deben ser los de la cuenta elegida
    // ($list_ctas_prov_de_cronograma); la función rechaza si no coinciden.
    // (val_a_pagar lo pone trg_val_a_pagar_archivo_plano desde tab_det_cronopagos)

    // ---- UPDATE — fun_update_enc_archivo_plano (3 params) ----
    // id_archivo_plano, id_banco, nom_archivo — solo si no está generado.
    // OJO: si se cambia id_banco aquí, deja de coincidir con el banco de
    // cta_empresa. Conviene que la función solo permita cambiar el nombre, o
    // que cambie la cuenta completa.
    $upd_enc_archivo_plano = $pdo->prepare(
        "SELECT fun_update_enc_archivo_plano(
            :wid_archivo_plano,
            :wid_banco,
            :wnom_archivo
        )"
    );

    // ---- ID DEL ARCHIVO PLANO RECIÉN CREADO ----
    // >>> NUEVO. fun_insert_enc_archivo_plano devuelve TRUE, no el id. Se busca
    //     el último encabezado sin generar con ese nombre y esa cuenta, dentro
    //     de la misma transacción del insert.

    // ---- MARCAR ARCHIVO PLANO COMO GENERADO (al descargarlo) ----
    // >>> CAMBIA: fec_generacion ya la pone trg_fecha_generacion_archivo al
    //     pasar ind_generado de FALSE a TRUE; aquí solo se cambia el indicador.
    //     El filtro ind_generado = FALSE hace que descargarlo otra vez no haga nada.
    // fec_generacion se pone aquí mismo (fecha de la primera descarga), sin
    // depender de trg_fecha_generacion_archivo: si el trigger no existe en la
    // base, el archivo quedaba "Generado" pero sin fecha. Volver a descargar
    // no cambia la fecha (solo actualiza si ind_generado sigue en FALSE).
    $upd_generar_archivo_plano = $pdo->prepare(
        "UPDATE tab_enc_archivo_plano
            SET ind_generado   = TRUE,
                fec_generacion = CURRENT_DATE
          WHERE id_archivo_plano = :wid_archivo_plano
            AND ind_generado     = FALSE"
    );

    // =========================================================================
    // 10. TAB_CODIGOS_RESPUESTA_BANCO                               (Tabla 14)
    // =========================================================================
    // >>> CAMBIA todo el bloque (antes tab_motivos_rechazo).
    // Catálogo de los códigos que devuelve cada banco en su archivo de
    // respuesta. PK (id_codigo, id_banco): dos bancos pueden usar el mismo
    // código con significados distintos. El banco que responde es el de la
    // cuenta de origen del archivo plano (tab_enc_archivo_plano.id_banco).

    // ---- LISTADO DE ADMINISTRACIÓN (incluye inactivos, para reactivarlos) ----
    $list_codigos_respuesta = $pdo->prepare(
        "SELECT  c.id_codigo,
                 c.id_banco,
                 b.nom_banco,
                 c.des_motivo,
                 c.ind_borrado
           FROM  tab_codigos_respuesta_banco c
           JOIN  tab_bancos                  b ON b.id_banco = c.id_banco
          ORDER BY b.nom_banco, c.ind_borrado, c.id_codigo"
    );

    // ---- CÓDIGOS DE UN BANCO (incluye inactivos) ----
    $list_codigos_de_banco = $pdo->prepare(
        "SELECT  id_codigo,
                 des_motivo,
                 ind_borrado
           FROM  tab_codigos_respuesta_banco
          WHERE  id_banco = :wid_banco
          ORDER BY ind_borrado, id_codigo"
    );

    // ---- CÓDIGOS ACTIVOS DEL BANCO DE UN ARCHIVO PLANO (combo al registrar la respuesta) ----
    $list_codigos_de_archivo = $pdo->prepare(
        "SELECT  c.id_codigo,
                 c.des_motivo
           FROM  tab_enc_archivo_plano       a
           JOIN  tab_codigos_respuesta_banco c ON c.id_banco = a.id_banco
          WHERE  a.id_archivo_plano = :wid_archivo_plano
            AND  c.ind_borrado      = FALSE
          ORDER BY c.id_codigo"
    );

    // ---- UN CÓDIGO (también sirve para traducir el código al importar la respuesta) ----
    $get_codigo_respuesta = $pdo->prepare(
        "SELECT  c.id_codigo,
                 c.id_banco,
                 b.nom_banco,
                 c.des_motivo,
                 c.ind_borrado
           FROM  tab_codigos_respuesta_banco c
           JOIN  tab_bancos                  b ON b.id_banco = c.id_banco
          WHERE  c.id_codigo = :wid_codigo
            AND  c.id_banco  = :wid_banco"
    );

    // ---- INSERT — fun_insert_codigos_respuesta_banco (3 params) ----
    // id_codigo (el que manda el banco), id_banco, des_motivo
    // (ind_borrado entra en FALSE por DEFAULT)
    $ins_codigo_respuesta = $pdo->prepare(
        "SELECT fun_insert_codigos_respuesta_banco(
            :wid_codigo,
            :wid_banco,
            :wdes_motivo
        )"
    );

    // ---- UPDATE — fun_update_codigos_respuesta_banco (4 params) ----
    // id_codigo, id_banco (identifican el registro), des_motivo, ind_borrado
    // (ind_borrado = FALSE reactiva un código dado de baja)
    $upd_codigo_respuesta = $pdo->prepare(
        "SELECT fun_update_codigos_respuesta_banco(
            :wid_codigo,
            :wid_banco,
            :wdes_motivo,
            :wind_borrado
        )"
    );

    // ---- DELETE — fun_delete_codigos_respuesta_banco (2 params) — borrado lógico ----
    $del_codigo_respuesta = $pdo->prepare(
        "SELECT fun_delete_codigos_respuesta_banco(
            :wid_codigo,
            :wid_banco
        )"
    );

    // ---- ¿EL CÓDIGO YA SE USÓ EN ALGÚN PAGO? (informativo) ----
    $check_codigo_en_uso = $pdo->prepare(
        "SELECT  EXISTS (
                    SELECT 1
                      FROM tab_pagos_cxp
                     WHERE id_codigo = :wid_codigo
                       AND id_banco  = :wid_banco
                 ) AS en_uso"
    );

    // =========================================================================
    // 11. TAB_PAGOS_CXP                                             (Tabla 15)
    // =========================================================================
    // >>> CAMBIA todo el bloque.
    // Un registro por respuesta del banco a una línea de archivo plano.
    //   - estado_pago: 1 = PENDIENTE, 2 = APROBADO, 3 = RECHAZADO.
    //   - id_codigo e id_banco son NOT NULL: el pago se registra cuando llega
    //     la respuesta del banco, con su código.
    //   - Al quedar APROBADO (2), fun_insert_pagos_cxp / fun_update_pagos_cxp
    //     marcan la cuota como pagada y cierran el cronograma si ya no le
    //     quedan cuotas sin pagar. Los triggers hacen el resto:
    //       cuota pagada  -> trg_actualizar_saldo_factura   (saldo y cierre de factura)
    //       saldo factura -> trg_actualizar_saldo_proveedor (deuda del proveedor)
    //   - RECHAZADO (3): la cuota vuelve a quedar disponible para otro archivo
    //     plano (ver $list_cuotas_de_cronograma).

    // ---- LISTADO GENERAL ----
    $list_pagos_cxp = $pdo->prepare(
        "SELECT  p.id_pago,
                 p.id_factura,
                 p.id_cuota,
                 f.id_proveedor,
                 t.nom_tercero,
                 p.id_archivo_plano,
                 p.id_cronograma,
                 p.fec_pago,
                 p.val_pago,
                 p.estado_pago,
                 CASE p.estado_pago WHEN 1 THEN 'PENDIENTE'
                                    WHEN 2 THEN 'APROBADO'
                                    WHEN 3 THEN 'RECHAZADO' END AS nom_estado_pago,
                 p.id_codigo,
                 p.id_banco,
                 c.des_motivo
           FROM  tab_pagos_cxp               p
           JOIN  tab_cuentasxpagar           f ON f.id_factura = p.id_factura
           JOIN  tab_terceros                t ON t.id_tercero = f.id_proveedor
           JOIN  tab_codigos_respuesta_banco c ON c.id_codigo  = p.id_codigo
                                              AND c.id_banco   = p.id_banco
          ORDER BY p.fec_pago DESC, p.id_pago DESC"
    );

    // ---- UN PAGO ----
    $get_pago_cxp = $pdo->prepare(
        "SELECT  p.id_pago,
                 p.id_factura,
                 p.id_cuota,
                 f.id_proveedor,
                 t.nom_tercero,
                 p.id_archivo_plano,
                 p.id_cronograma,
                 p.fec_pago,
                 p.val_pago,
                 p.estado_pago,
                 CASE p.estado_pago WHEN 1 THEN 'PENDIENTE'
                                    WHEN 2 THEN 'APROBADO'
                                    WHEN 3 THEN 'RECHAZADO' END AS nom_estado_pago,
                 p.id_codigo,
                 p.id_banco,
                 c.des_motivo
           FROM  tab_pagos_cxp               p
           JOIN  tab_cuentasxpagar           f ON f.id_factura = p.id_factura
           JOIN  tab_terceros                t ON t.id_tercero = f.id_proveedor
           JOIN  tab_codigos_respuesta_banco c ON c.id_codigo  = p.id_codigo
                                              AND c.id_banco   = p.id_banco
          WHERE  p.id_pago = :wid_pago"
    );

    // ---- PAGOS POR ESTADO (1, 2 o 3) ----
    $list_pagos_por_estado = $pdo->prepare(
        "SELECT  p.id_pago,
                 p.id_factura,
                 p.id_cuota,
                 f.id_proveedor,
                 t.nom_tercero,
                 p.id_archivo_plano,
                 p.id_cronograma,
                 p.fec_pago,
                 p.val_pago,
                 p.id_codigo,
                 c.des_motivo
           FROM  tab_pagos_cxp               p
           JOIN  tab_cuentasxpagar           f ON f.id_factura = p.id_factura
           JOIN  tab_terceros                t ON t.id_tercero = f.id_proveedor
           JOIN  tab_codigos_respuesta_banco c ON c.id_codigo  = p.id_codigo
                                              AND c.id_banco   = p.id_banco
          WHERE  p.estado_pago = :westado_pago
          ORDER BY p.fec_pago DESC, p.id_pago DESC"
    );

    // ---- HISTORIAL DE INTENTOS DE UNA CUOTA ----
    $list_pagos_de_cuota = $pdo->prepare(
        "SELECT  p.id_pago,
                 p.id_archivo_plano,
                 p.id_cronograma,
                 p.fec_pago,
                 p.val_pago,
                 p.estado_pago,
                 CASE p.estado_pago WHEN 1 THEN 'PENDIENTE'
                                    WHEN 2 THEN 'APROBADO'
                                    WHEN 3 THEN 'RECHAZADO' END AS nom_estado_pago,
                 p.id_codigo,
                 c.des_motivo
           FROM  tab_pagos_cxp               p
           JOIN  tab_codigos_respuesta_banco c ON c.id_codigo = p.id_codigo
                                              AND c.id_banco  = p.id_banco
          WHERE  p.id_factura = :wid_factura
            AND  p.id_cuota   = :wid_cuota
          ORDER BY p.id_pago DESC"
    );

    // ---- VALIDACIÓN — ¿LA CUOTA YA TIENE UN PAGO APROBADO? ----
    $check_cuota_pago_aprobado = $pdo->prepare(
        "SELECT  EXISTS (
                    SELECT 1
                      FROM tab_pagos_cxp
                     WHERE id_factura  = :wid_factura
                       AND id_cuota    = :wid_cuota
                       AND estado_pago = 2
                 ) AS ya_pagada"
    );

    // ---- CONCILIACIÓN — LÍNEAS DE UN ARCHIVO CON SU RESPUESTA ----
    // id_pago NULL = la línea todavía no tiene respuesta del banco.
    $list_conciliacion_archivo = $pdo->prepare(
        "SELECT  d.id_archivo_plano,
                 d.id_cronograma,
                 d.id_factura,
                 d.id_cuota,
                 d.id_proveedor,
                 d.nom_tercero,
                 d.cta_proveedor,
                 d.val_a_pagar,
                 p.id_pago,
                 p.estado_pago,
                 CASE p.estado_pago WHEN 1 THEN 'PENDIENTE'
                                    WHEN 2 THEN 'APROBADO'
                                    WHEN 3 THEN 'RECHAZADO' END AS nom_estado_pago,
                 p.id_codigo,
                 c.des_motivo
           FROM  tab_det_archivo_plano d
           LEFT JOIN tab_pagos_cxp     p ON p.id_archivo_plano = d.id_archivo_plano
                                        AND p.id_cronograma    = d.id_cronograma
                                        AND p.id_factura       = d.id_factura
                                        AND p.id_cuota         = d.id_cuota
           LEFT JOIN tab_codigos_respuesta_banco c ON c.id_codigo = p.id_codigo
                                                  AND c.id_banco  = p.id_banco
          WHERE  d.id_archivo_plano = :wid_archivo_plano
          ORDER BY d.nom_tercero, d.id_factura, d.id_cuota"
    );

    // ---- ¿ESA LÍNEA YA TIENE UN PAGO REGISTRADO? ----
    // Evita duplicar si la misma respuesta del banco se importa dos veces.
    // Si existe y está en 1 (PENDIENTE), se usa $upd_estado_pago_cxp.
    $check_pago_de_linea = $pdo->prepare(
        "SELECT  id_pago, estado_pago
           FROM  tab_pagos_cxp
          WHERE  id_archivo_plano = :wid_archivo_plano
            AND  id_factura       = :wid_factura
            AND  id_cuota         = :wid_cuota"
    );

    // ---- INSERT — fun_insert_pagos_cxp (6 params) ----
    // id_archivo_plano, id_factura, id_cuota, fec_pago, estado_pago (1, 2 o 3),
    // id_codigo
    // La función toma de la línea del archivo plano id_cronograma y val_pago
    // (val_a_pagar), y del encabezado el id_banco. Exige que el archivo esté
    // generado y que el código exista y esté activo para ese banco.
    // Si estado_pago = 2, marca la cuota pagada y cierra el cronograma.
    $ins_pago_cxp = $pdo->prepare(
        "SELECT fun_insert_pagos_cxp(
            :wid_archivo_plano,
            :wid_factura,
            :wid_cuota,
            :wfec_pago,
            :westado_pago,
            :wid_codigo
        )"
    );

    // ---- UPDATE — fun_update_pagos_cxp (3 params) ----
    // id_pago, estado_pago (2 o 3), id_codigo
    // Solo sobre pagos en 1 (PENDIENTE). Si queda en 2, marca la cuota pagada y
    // cierra el cronograma, igual que el insert.
    $upd_estado_pago_cxp = $pdo->prepare(
        "SELECT fun_update_pagos_cxp(
            :wid_pago,
            :westado_pago,
            :wid_codigo
        )"
    );

    // =========================================================================
    // 12. TAB_BANCOS  (catálogo compartido)
    // =========================================================================

    // ---- LISTADO (bancos.php) ----
    $list_bancos_full = $pdo->prepare(
        "SELECT  id_banco,
                 nom_banco,
                 ind_estado
           FROM  tab_bancos
          WHERE  ind_borrado = FALSE
          ORDER BY nom_banco ASC"
    );

    // ---- UN BANCO ----
    $get_banco = $pdo->prepare(
        "SELECT  id_banco,
                 nom_banco,
                 ind_estado
           FROM  tab_bancos
          WHERE  id_banco    = :wid_banco
            AND  ind_borrado = FALSE"
    );

    // ---- INSERT — fun_insert_bancos (3 params) ----
    $ins_banco = $pdo->prepare(
        "SELECT fun_insert_bancos(:wid_banco, :wnom_banco, :wind_estado)"
    );

    // ---- UPDATE — fun_update_bancos (3 params) ----
    $upd_banco = $pdo->prepare(
        "SELECT fun_update_bancos(:wid_banco, :wnom_banco, :wind_estado)"
    );

    // ---- DELETE — fun_delete_bancos (1 param) — borrado lógico ----
    $del_banco = $pdo->prepare(
        "SELECT fun_delete_bancos(:wid_banco)"
    );

    // ---- VALIDACIÓN — ¿EL BANCO ESTÁ EN USO? ----
    // Las dos primeras bloquean el borrado (fun_delete_bancos); las otras son
    // informativas.
    // >>> CAMBIA: se agregó en_codigos_respuesta.
    // PDO_PGSQL no permite repetir un placeholder: mandar el mismo valor en
    // :wid_banco, :wid_banco2, :wid_banco3 y :wid_banco4.
    $check_banco_en_uso = $pdo->prepare(
        "SELECT  EXISTS (SELECT 1 FROM tab_ctas_empresa
                          WHERE id_banco = :wid_banco  AND ind_borrado = FALSE) AS en_ctas_empresa,
                 EXISTS (SELECT 1 FROM tab_bancoxprov
                          WHERE id_banco = :wid_banco2 AND ind_borrado = FALSE) AS en_ctas_proveedor,
                 EXISTS (SELECT 1 FROM tab_enc_archivo_plano
                          WHERE id_banco = :wid_banco3)                         AS en_archivos_planos,
                 EXISTS (SELECT 1 FROM tab_codigos_respuesta_banco
                          WHERE id_banco = :wid_banco4 AND ind_borrado = FALSE) AS en_codigos_respuesta"
    );

    // =========================================================================
    // 13. NÓMINA → TESORERÍA   (Tablas 11.1-11.3, 12 y 16)
    // =========================================================================
    // >>> CAMBIA (cxp-nomina 30-nov). Flujo:
    //   1. Nómina pulsa "Enviar a Tesorería" (fun_enviar_nomina_tesoreria):
    //      se crea una CUENTA POR PAGAR DE NÓMINA, no un archivo plano.
    //   2. Cuentas por pagar → Nómina: Tesorería la revisa y, si algo está
    //      mal, la devuelve con un motivo (fun_devolver_cxp_nomina).
    //   3. Cronograma de pagos: Tesorería la programa (fun_crear_cronograma /
    //      fun_insert_det_cronopagos_nomina) o la quita
    //      (fun_delete_det_cronopagos_nomina).
    //   4. Archivo plano: desde el cronograma se genera su archivo
    //      (fun_crear_archivo_nomina); antes de descargarlo se puede anular
    //      (fun_anular_archivo_nomina) y la nómina vuelve a quedar programada.
    // El estado de cada nómina lo calcula fun_estado_cxp_nomina:
    //   DEVUELTA · PENDIENTE · PROGRAMADA · EN_ARCHIVO · EN_BANCO · PAGADA · CON_RECHAZOS
    //
    // El encabezado del archivo es el normal: un archivo es de nómina porque
    // sus líneas están en tab_det_archivo_nomina (tipo_archivo = 'NOMINA').
    // Los alias (nom_tercero, id_proveedor, cta_proveedor) son a propósito:
    // así el detalle de Archivo Plano usa el mismo código para proveedores y
    // para empleados.

    // ---- LISTADO DE NÓMINAS POR PAGAR (Cuentas por pagar → Nómina) ----
    // Con su estado, el cronograma y el archivo plano en que están, y cuántos
    // empleados aprobó o rechazó el banco.
    $list_cxp_nomina = $pdo->prepare(
        "SELECT  e.id_cxp_nomina,
                 e.nom_cxp_nomina,
                 e.ano_nomina,
                 e.mes_nomina,
                 e.val_periodo,
                 e.num_envio,
                 e.cant_empleados,
                 e.val_total,
                 e.fec_envio,
                 e.id_usuario_envio,
                 ue.nom_usuario                                    AS nom_usuario_envio,
                 e.ind_devuelta,
                 e.fec_devolucion,
                 e.id_usuario_devolucion,
                 ud.nom_usuario                                    AS nom_usuario_devolucion,
                 e.obs_devolucion,
                 fun_estado_cxp_nomina(e.id_cxp_nomina)            AS estado,
                 cn.id_cronograma,
                 c.nom_cronograma,
                 c.fec_programacion,
                 ar.id_archivo_plano,
                 ar.nom_archivo,
                 ar.ind_generado                                   AS archivo_generado,
                 COALESCE(rp.cant_aprobados, 0)                    AS cant_aprobados,
                 COALESCE(rp.cant_rechazados, 0)                   AS cant_rechazados
           FROM  tab_enc_cxp_nomina e
           LEFT JOIN tab_usuarios              ue ON ue.id_usuario    = e.id_usuario_envio
           LEFT JOIN tab_usuarios              ud ON ud.id_usuario    = e.id_usuario_devolucion
           LEFT JOIN tab_det_cronopagos_nomina cn ON cn.id_cxp_nomina = e.id_cxp_nomina
           LEFT JOIN tab_enc_cronopagos        c  ON c.id_cronograma  = cn.id_cronograma
           LEFT JOIN LATERAL (
                 SELECT a.id_archivo_plano, a.nom_archivo, a.ind_generado
                   FROM tab_det_archivo_nomina d
                   JOIN tab_enc_archivo_plano  a ON a.id_archivo_plano = d.id_archivo_plano
                  WHERE d.id_cxp_nomina = e.id_cxp_nomina
                  LIMIT 1
           ) ar ON TRUE
           LEFT JOIN LATERAL (
                 SELECT COUNT(d.id_empleado) FILTER (WHERE p.estado_pago = 2) AS cant_aprobados,
                        COUNT(d.id_empleado) FILTER (WHERE p.estado_pago = 3) AS cant_rechazados
                   FROM tab_det_archivo_nomina d
                   JOIN tab_pagos_nomina       p ON p.id_archivo_plano = d.id_archivo_plano
                                                AND p.ano_nomina       = d.ano_nomina
                                                AND p.mes_nomina       = d.mes_nomina
                                                AND p.val_periodo      = d.val_periodo
                                                AND p.id_empleado      = d.id_empleado
                  WHERE d.id_cxp_nomina = e.id_cxp_nomina
           ) rp ON TRUE
          ORDER BY e.fec_envio DESC, e.id_cxp_nomina DESC"
    );

    // ---- EMPLEADOS DE UNA NÓMINA POR PAGAR (detalle) ----
    // Copia de los datos bancarios del día del envío y, si ya fue al banco,
    // la respuesta para cada empleado. Una nómina devuelta ya no tiene líneas.
    $list_det_cxp_nomina = $pdo->prepare(
        "SELECT  d.id_empleado,
                 d.id_tipo,
                 d.nom_empleado,
                 d.id_banco,
                 b.nom_banco,
                 d.ind_tipocuenta,
                 d.num_cuenta,
                 d.val_a_pagar,
                 p.estado_pago,
                 CASE p.estado_pago WHEN 1 THEN 'PENDIENTE'
                                    WHEN 2 THEN 'APROBADO'
                                    WHEN 3 THEN 'RECHAZADO' END AS nom_estado_pago,
                 p.fec_pago,
                 p.id_codigo,
                 cr.des_motivo
           FROM  tab_det_cxp_nomina d
           JOIN  tab_bancos         b ON b.id_banco = d.id_banco
           LEFT JOIN tab_det_archivo_nomina da ON da.id_cxp_nomina = d.id_cxp_nomina
                                              AND da.id_empleado   = d.id_empleado
           LEFT JOIN tab_pagos_nomina       p  ON p.id_archivo_plano = da.id_archivo_plano
                                              AND p.ano_nomina       = da.ano_nomina
                                              AND p.mes_nomina       = da.mes_nomina
                                              AND p.val_periodo      = da.val_periodo
                                              AND p.id_empleado      = da.id_empleado
           LEFT JOIN tab_codigos_respuesta_banco cr ON cr.id_codigo = p.id_codigo
                                                   AND cr.id_banco  = p.id_banco
          WHERE  d.id_cxp_nomina = :wid_cxp_nomina
          ORDER BY d.nom_empleado, d.id_empleado"
    );

    // ---- DEVOLVER A GESTIÓN HUMANA — fun_devolver_cxp_nomina (2 params) ----
    // Solo nóminas PENDIENTES (sin cronograma). El motivo es obligatorio.
    $devolver_cxp_nomina = $pdo->prepare(
        "SELECT fun_devolver_cxp_nomina(:wid_cxp_nomina, :wobs_devolucion)"
    );

    // ---- NÓMINAS POR PROGRAMAR (para armar o completar un cronograma) ----
    // Las PENDIENTES: recibidas, no devueltas y sin cronograma.
    $list_cxp_nomina_por_programar = $pdo->prepare(
        "SELECT  e.id_cxp_nomina,
                 e.nom_cxp_nomina,
                 e.ano_nomina,
                 e.mes_nomina,
                 e.val_periodo,
                 e.num_envio,
                 e.cant_empleados,
                 e.val_total,
                 e.fec_envio
           FROM  tab_enc_cxp_nomina e
          WHERE  e.ind_devuelta = FALSE
            AND  NOT EXISTS (SELECT 1 FROM tab_det_cronopagos_nomina n WHERE n.id_cxp_nomina = e.id_cxp_nomina)
            AND  EXISTS     (SELECT 1 FROM tab_det_cxp_nomina        d WHERE d.id_cxp_nomina = e.id_cxp_nomina)
          ORDER BY e.ano_nomina, e.mes_nomina, e.val_periodo, e.id_cxp_nomina"
    );

    // ---- NÓMINAS DE UN CRONOGRAMA (detalle del cronograma y Nuevo archivo plano) ----
    // estado = fun_estado_cxp_nomina. Archivo plano solo se puede generar de
    // las que están PROGRAMADAS (sin archivo).
    $list_nominas_de_cronograma = $pdo->prepare(
        "SELECT  n.id_cronograma,
                 n.id_cxp_nomina,
                 n.val_a_pagar,
                 e.nom_cxp_nomina,
                 e.ano_nomina,
                 e.mes_nomina,
                 e.val_periodo,
                 e.num_envio,
                 e.cant_empleados,
                 e.fec_envio,
                 fun_estado_cxp_nomina(e.id_cxp_nomina)            AS estado,
                 ar.id_archivo_plano,
                 ar.nom_archivo,
                 ar.ind_generado                                   AS archivo_generado,
                 COALESCE(rp.cant_aprobados, 0)                    AS cant_aprobados,
                 COALESCE(rp.cant_rechazados, 0)                   AS cant_rechazados
           FROM  tab_det_cronopagos_nomina n
           JOIN  tab_enc_cxp_nomina        e ON e.id_cxp_nomina = n.id_cxp_nomina
           LEFT JOIN LATERAL (
                 SELECT a.id_archivo_plano, a.nom_archivo, a.ind_generado
                   FROM tab_det_archivo_nomina d
                   JOIN tab_enc_archivo_plano  a ON a.id_archivo_plano = d.id_archivo_plano
                  WHERE d.id_cxp_nomina = n.id_cxp_nomina
                    AND d.id_cronograma = n.id_cronograma
                  LIMIT 1
           ) ar ON TRUE
           LEFT JOIN LATERAL (
                 SELECT COUNT(d.id_empleado) FILTER (WHERE p.estado_pago = 2) AS cant_aprobados,
                        COUNT(d.id_empleado) FILTER (WHERE p.estado_pago = 3) AS cant_rechazados
                   FROM tab_det_archivo_nomina d
                   JOIN tab_pagos_nomina       p ON p.id_archivo_plano = d.id_archivo_plano
                                                AND p.ano_nomina       = d.ano_nomina
                                                AND p.mes_nomina       = d.mes_nomina
                                                AND p.val_periodo      = d.val_periodo
                                                AND p.id_empleado      = d.id_empleado
                  WHERE d.id_cxp_nomina = n.id_cxp_nomina
                    AND d.id_cronograma = n.id_cronograma
           ) rp ON TRUE
          WHERE  n.id_cronograma = :wid_cronograma
          ORDER BY e.ano_nomina, e.mes_nomina, e.val_periodo, e.id_cxp_nomina"
    );

    // ---- PROGRAMAR UNA NÓMINA EN UN CRONOGRAMA YA CREADO (2 params) ----
    $ins_det_cronopagos_nomina = $pdo->prepare(
        "SELECT fun_insert_det_cronopagos_nomina(:wid_cronograma, :wid_cxp_nomina)"
    );

    // ---- QUITAR UNA NÓMINA DE UN CRONOGRAMA (2 params) — borrado físico ----
    // No si ya tiene archivo plano, ni si es el último pago del cronograma.
    $del_det_cronopagos_nomina = $pdo->prepare(
        "SELECT fun_delete_det_cronopagos_nomina(:wid_cronograma, :wid_cxp_nomina)"
    );

    // ---- CREAR EL ARCHIVO PLANO DE UNA NÓMINA PROGRAMADA (10 params) ----
    // Mismo encabezado que los de proveedores (cuenta de origen y fecha los
    // valida fun_insert_enc_archivo_plano). Devuelve el id del archivo.
    $crear_archivo_nomina = $pdo->prepare(
        "SELECT fun_crear_archivo_nomina(
            :wnom_archivo,
            :wid_empresa,
            :wnom_empresa,
            :wid_banco,
            :wind_tipocuenta,
            :wcta_empresa,
            :wfecha_aplicacion,
            :wid_cronograma,
            :wid_cxp_nomina,
            :wconcepto
        )"
    );

    // ---- DETALLE DE UN ARCHIVO DE NÓMINA ----
    // El ORDEN es el de la descarga: la línea N del CSV es la fila N de aquí.
    // La importación de la respuesta del banco depende de este orden.
    $list_det_archivo_nomina = $pdo->prepare(
        "SELECT  d.id_archivo_plano,
                 d.ano_nomina,
                 d.mes_nomina,
                 d.val_periodo,
                 d.id_empleado,
                 d.id_tipo,
                 d.nom_empleado,
                 d.id_banco,
                 b.nom_banco,
                 d.ind_tipocuenta,
                 d.num_cuenta,
                 d.val_a_pagar,
                 d.concepto
           FROM  tab_det_archivo_nomina d
           JOIN  tab_bancos             b ON b.id_banco = d.id_banco
          WHERE  d.id_archivo_plano = :wid_archivo_plano
          ORDER BY d.nom_empleado, d.id_empleado"
    );

    // ---- CONCILIACIÓN — LÍNEAS DE UN ARCHIVO DE NÓMINA CON SU RESPUESTA ----
    $list_conciliacion_nomina = $pdo->prepare(
        "SELECT  d.id_empleado            AS id_proveedor,
                 d.id_tipo,
                 d.nom_empleado           AS nom_tercero,
                 d.id_banco,
                 b.nom_banco,
                 d.ind_tipocuenta,
                 d.num_cuenta             AS cta_proveedor,
                 d.val_a_pagar,
                 d.concepto,
                 p.id_pago_nomina         AS id_pago,
                 p.estado_pago,
                 CASE p.estado_pago WHEN 1 THEN 'PENDIENTE'
                                    WHEN 2 THEN 'APROBADO'
                                    WHEN 3 THEN 'RECHAZADO' END AS nom_estado_pago,
                 p.id_codigo,
                 c.des_motivo
           FROM  tab_det_archivo_nomina d
           JOIN  tab_bancos             b ON b.id_banco = d.id_banco
           LEFT JOIN tab_pagos_nomina   p ON p.id_archivo_plano = d.id_archivo_plano
                                         AND p.ano_nomina       = d.ano_nomina
                                         AND p.mes_nomina       = d.mes_nomina
                                         AND p.val_periodo      = d.val_periodo
                                         AND p.id_empleado      = d.id_empleado
           LEFT JOIN tab_codigos_respuesta_banco c ON c.id_codigo = p.id_codigo
                                                  AND c.id_banco  = p.id_banco
          WHERE  d.id_archivo_plano = :wid_archivo_plano
          ORDER BY d.nom_empleado, d.id_empleado"
    );

    // ---- EDITAR ARCHIVO DE NÓMINA — fun_update_archivo_nomina (5 params) ----
    // Nombre, cuenta de origen y fecha de aplicación; solo si no está generado.
    $upd_archivo_nomina = $pdo->prepare(
        "SELECT fun_update_archivo_nomina(
            :wid_archivo_plano,
            :wnom_archivo,
            :wid_empresa,
            :wcta_empresa,
            :wfecha_aplicacion
        )"
    );

    // ---- ANULAR UN ARCHIVO DE NÓMINA — fun_anular_archivo_nomina (1 param) ----
    // >>> CAMBIA (cxp-nomina 30-nov): reemplaza a $devolver_nomina.
    // Solo si no está generado. Devuelve 'CRONOGRAMA' (la nómina vuelve a
    // quedar programada en su cronograma) o 'NOMINA' (archivo viejo, enviado
    // directo por Nómina: los empleados vuelven a Nómina).
    $anular_archivo_nomina = $pdo->prepare(
        "SELECT fun_anular_archivo_nomina(:wid_archivo_plano)"
    );

    // ---- ¿ESA LÍNEA DE NÓMINA YA TIENE RESPUESTA? ----
    $check_pago_nomina_de_linea = $pdo->prepare(
        "SELECT  id_pago_nomina, estado_pago
           FROM  tab_pagos_nomina
          WHERE  id_archivo_plano = :wid_archivo_plano
            AND  ano_nomina       = :wano_nomina
            AND  mes_nomina       = :wmes_nomina
            AND  val_periodo      = :wval_periodo
            AND  id_empleado      = :wid_empleado"
    );

    // ---- INSERT — fun_insert_pagos_nomina (8 params) ----
    // Si queda APROBADO (2), tab_nomina pasa a PAGADA; si RECHAZADO (3), a
    // RECHAZADA (Nómina la puede reenviar).
    $ins_pago_nomina = $pdo->prepare(
        "SELECT fun_insert_pagos_nomina(
            :wid_archivo_plano,
            :wano_nomina,
            :wmes_nomina,
            :wval_periodo,
            :wid_empleado,
            :wfec_pago,
            :westado_pago,
            :wid_codigo
        )"
    );

    // ---- UPDATE — fun_update_pagos_nomina (3 params) ----
    $upd_estado_pago_nomina = $pdo->prepare(
        "SELECT fun_update_pagos_nomina(
            :wid_pago_nomina,
            :westado_pago,
            :wid_codigo
        )"
    );

    // ---- HISTORIAL: PAGOS DE NÓMINA ----
    // Mismas columnas que $list_pagos_cxp, más tipo_pago = 'NOMINA' y el
    // periodo, para mostrarlos juntos en Historial de Pagos.
    $list_pagos_nomina = $pdo->prepare(
        "SELECT  'NOMINA'                AS tipo_pago,
                 p.id_pago_nomina        AS id_pago,
                 p.ano_nomina,
                 p.mes_nomina,
                 p.val_periodo,
                 p.id_empleado,
                 d.id_tipo,
                 d.nom_empleado          AS nom_tercero,
                 d.num_cuenta,
                 p.id_archivo_plano,
                 p.fec_pago,
                 p.val_pago,
                 p.estado_pago,
                 CASE p.estado_pago WHEN 1 THEN 'PENDIENTE'
                                    WHEN 2 THEN 'APROBADO'
                                    WHEN 3 THEN 'RECHAZADO' END AS nom_estado_pago,
                 p.id_codigo,
                 p.id_banco,
                 c.des_motivo
           FROM  tab_pagos_nomina            p
           JOIN  tab_det_archivo_nomina      d ON d.id_archivo_plano = p.id_archivo_plano
                                              AND d.ano_nomina       = p.ano_nomina
                                              AND d.mes_nomina       = p.mes_nomina
                                              AND d.val_periodo      = p.val_periodo
                                              AND d.id_empleado      = p.id_empleado
           JOIN  tab_codigos_respuesta_banco c ON c.id_codigo        = p.id_codigo
                                              AND c.id_banco         = p.id_banco
          ORDER BY p.fec_pago DESC, p.id_pago_nomina DESC"
    );

    // =========================================================================
    // 14. INVERSIONES (ÁREA FINANCIERA) → TESORERÍA   (Tablas 18 y 19)
    // =========================================================================
    // Financiero envía sus cuotas aprobadas con fun_enviar_inversiones_tesoreria
    // (botón "Enviar cuotas a Tesorería" de su módulo). Mismo manejo que
    // nómina: encabezado normal, líneas en tab_det_archivo_inversion, respuesta
    // del banco en tab_pagos_inversion. Los alias (nom_tercero, id_proveedor,
    // cta_proveedor) son a propósito, igual que en nómina.

    // ---- DETALLE DE UN ARCHIVO DE INVERSIONES ----
    // El ORDEN es el de la descarga: la línea N del CSV es la fila N de aquí.
    // La importación de la respuesta del banco depende de este orden.
    $list_det_archivo_inversion = $pdo->prepare(
        "SELECT  d.id_archivo_plano,
                 d.id_proyecto,
                 d.id_inversor,
                 d.id_cuota,
                 d.id_tipo,
                 d.nom_inversor,
                 d.id_banco,
                 b.nom_banco,
                 d.ind_tipocuenta,
                 d.num_cuenta,
                 d.val_a_pagar,
                 d.concepto
           FROM  tab_det_archivo_inversion d
           JOIN  tab_bancos                b ON b.id_banco = d.id_banco
          WHERE  d.id_archivo_plano = :wid_archivo_plano
          ORDER BY d.nom_inversor, d.id_inversor, d.id_proyecto, d.id_cuota"
    );

    // ---- CONCILIACIÓN — LÍNEAS DE UN ARCHIVO DE INVERSIONES CON SU RESPUESTA ----
    $list_conciliacion_inversion = $pdo->prepare(
        "SELECT  d.id_inversor            AS id_proveedor,
                 d.id_tipo,
                 d.nom_inversor           AS nom_tercero,
                 d.id_proyecto,
                 d.id_cuota,
                 d.id_banco,
                 b.nom_banco,
                 d.ind_tipocuenta,
                 d.num_cuenta             AS cta_proveedor,
                 d.val_a_pagar,
                 d.concepto,
                 p.id_pago_inversion      AS id_pago,
                 p.estado_pago,
                 CASE p.estado_pago WHEN 1 THEN 'PENDIENTE'
                                    WHEN 2 THEN 'APROBADO'
                                    WHEN 3 THEN 'RECHAZADO' END AS nom_estado_pago,
                 p.id_codigo,
                 c.des_motivo
           FROM  tab_det_archivo_inversion d
           JOIN  tab_bancos                b ON b.id_banco = d.id_banco
           LEFT JOIN tab_pagos_inversion   p ON p.id_archivo_plano = d.id_archivo_plano
                                            AND p.id_proyecto      = d.id_proyecto
                                            AND p.id_inversor      = d.id_inversor
                                            AND p.id_cuota         = d.id_cuota
           LEFT JOIN tab_codigos_respuesta_banco c ON c.id_codigo = p.id_codigo
                                                  AND c.id_banco  = p.id_banco
          WHERE  d.id_archivo_plano = :wid_archivo_plano
          ORDER BY d.nom_inversor, d.id_inversor, d.id_proyecto, d.id_cuota"
    );

    // ---- EDITAR ARCHIVO DE INVERSIONES — fun_update_archivo_inversion (5 params) ----
    // Nombre, cuenta de origen y fecha de aplicación; solo si no está generado.
    $upd_archivo_inversion = $pdo->prepare(
        "SELECT fun_update_archivo_inversion(
            :wid_archivo_plano,
            :wnom_archivo,
            :wid_empresa,
            :wcta_empresa,
            :wfecha_aplicacion
        )"
    );

    // ---- DEVOLVER A FINANCIERO — fun_devolver_inversion_tesoreria (1 param) ----
    // Borra el archivo (solo si no está generado) y deja las cuotas otra vez
    // pendientes de envío en el módulo Financiero.
    $devolver_inversion = $pdo->prepare(
        "SELECT fun_devolver_inversion_tesoreria(:wid_archivo_plano)"
    );

    // ---- ¿ESA LÍNEA DE INVERSIONES YA TIENE RESPUESTA? ----
    $check_pago_inversion_de_linea = $pdo->prepare(
        "SELECT  id_pago_inversion, estado_pago
           FROM  tab_pagos_inversion
          WHERE  id_archivo_plano = :wid_archivo_plano
            AND  id_proyecto      = :wid_proyecto
            AND  id_inversor      = :wid_inversor
            AND  id_cuota         = :wid_cuota"
    );

    // ---- INSERT — fun_insert_pagos_inversion (7 params) ----
    // Si queda APROBADO (2), la cuota pasa a PAGADA en tab_cuotas_inversion; si
    // RECHAZADO (3), a RECHAZADA (Financiero la puede reenviar).
    $ins_pago_inversion = $pdo->prepare(
        "SELECT fun_insert_pagos_inversion(
            :wid_archivo_plano,
            :wid_proyecto,
            :wid_inversor,
            :wid_cuota,
            :wfec_pago,
            :westado_pago,
            :wid_codigo
        )"
    );

    // ---- UPDATE — fun_update_pagos_inversion (3 params) ----
    $upd_estado_pago_inversion = $pdo->prepare(
        "SELECT fun_update_pagos_inversion(
            :wid_pago_inversion,
            :westado_pago,
            :wid_codigo
        )"
    );

    // ---- HISTORIAL: PAGOS DE INVERSIONES ----
    $list_pagos_inversion = $pdo->prepare(
        "SELECT  'INVERSION'             AS tipo_pago,
                 p.id_pago_inversion     AS id_pago,
                 p.id_proyecto,
                 p.id_inversor,
                 p.id_cuota,
                 d.id_tipo,
                 d.nom_inversor          AS nom_tercero,
                 d.num_cuenta,
                 d.concepto,
                 p.id_archivo_plano,
                 p.fec_pago,
                 p.val_pago,
                 p.estado_pago,
                 CASE p.estado_pago WHEN 1 THEN 'PENDIENTE'
                                    WHEN 2 THEN 'APROBADO'
                                    WHEN 3 THEN 'RECHAZADO' END AS nom_estado_pago,
                 p.id_codigo,
                 p.id_banco,
                 c.des_motivo
           FROM  tab_pagos_inversion         p
           JOIN  tab_det_archivo_inversion   d ON d.id_archivo_plano = p.id_archivo_plano
                                              AND d.id_proyecto      = p.id_proyecto
                                              AND d.id_inversor      = p.id_inversor
                                              AND d.id_cuota         = p.id_cuota
           JOIN  tab_codigos_respuesta_banco c ON c.id_codigo        = p.id_codigo
                                              AND c.id_banco         = p.id_banco
          ORDER BY p.fec_pago DESC, p.id_pago_inversion DESC"
    );

    // =========================================================================
    // 15. CONSULTAS QUE ESTABAN ESCRITAS EN LAS PÁGINAS  (22-nov-2026)
    //     GUIA_PANTALLAS_ERP §7.5: el SQL va solo en el prepare del módulo.
    // =========================================================================

    // ---- ESTADO DE UN CRONOGRAMA (cronopagos.php: cronograma_pagado) ----
    // Parámetros: :wid_cronograma. Devuelve ind_estado (TRUE = pagado/cerrado).
    $get_estado_cronograma = $pdo->prepare(
        "SELECT  ind_estado
           FROM  tab_enc_cronopagos
          WHERE  id_cronograma = :wid_cronograma"
    );

    // ---- ÚLTIMO CRONOGRAMA CREADO (cronopagos.php, al guardar uno nuevo) ----
    // Sin parámetros. Se usa dentro de la misma transacción del INSERT.

    // ---- TOTAL YA FACTURADO CONTRA CADA ORDEN DE COMPRA (cuentasxpagar.php) ----
    // Sin parámetros. Saldo disponible de la orden = val_total - val_facturado,
    // la misma regla que valida fun_insert_cuentasxpagar.
    $list_facturado_x_oc = $pdo->prepare(
        "SELECT  id_ordencompra,
                 COALESCE(SUM(val_factura), 0) AS val_facturado
           FROM  tab_cuentasxpagar
          WHERE  id_ordencompra IS NOT NULL
          GROUP BY id_ordencompra"
    );

    // =========================================================================
    // 16. COMPROBANTES CONTABLES DE TESORERÍA  (04-dic-2026)
    //     Guía «Comprobantes contables de cada módulo». Scripts en
    //     scripts/comprobantes/ (o todo junto en scripts/migracion_comprobantes_tescxp_v1.0.sql).
    //     Si la migración no se ha corrido, estas consultas fallan al ejecutarse
    //     (no al prepararse): las pantallas lo capturan y muestran un aviso.
    // =========================================================================

    // ---- PARÁMETROS › CUENTAS PUC: cuenta por concepto (NULL = sin configurar) ----
    // Sin parámetros. Columnas: id_concepto, nom_concepto, ind_natura, id_cod_puc, nom_cuenta
    $list_cuentas_contab_tescxp = $pdo->prepare(
        "SELECT a.id_concepto, a.nom_concepto, a.ind_natura, a.id_cod_puc, b.nom_cuenta
           FROM tab_cuentas_contab_tescxp AS a
      LEFT JOIN tab_puc AS b ON b.id_nivel = a.id_nivel AND b.id_cod_puc = a.id_cod_puc
          ORDER BY a.val_orden"
    );

    // ---- Cuentas del PUC que se pueden elegir en cada concepto (mismas reglas de la validación) ----
    // Sin parámetros. Columnas: id_concepto, id_cod_puc, nom_cuenta
    $list_puc_cuentas_tescxp = $pdo->prepare(
        "SELECT a.id_concepto, a.id_cod_puc, a.nom_cuenta
           FROM fun_list_cuentas_contab_tescxp() AS a"
    );

    // ---- Guarda la cuenta de un concepto (si no sirve, la función dice por qué) ----
    // Parámetros: :id_concepto, :id_cod_puc
    $upd_cuentas_contab_tescxp = $pdo->prepare(
        "SELECT fun_update_cuentas_contab_tescxp(:id_concepto, :id_cod_puc)"
    );

    // ---- Cuentas bancarias de la empresa con su cuenta del PUC (NULL = usa la general BANCO) ----
    // Sin parámetros. Columnas: id_empresa, cta_empresa, ind_tipocuenta, nom_banco, id_cod_puc, nom_cuenta
    $list_ctas_empresa_contab_tescxp = $pdo->prepare(
        "SELECT c.id_empresa, c.cta_empresa, c.ind_tipocuenta, b.nom_banco, m.id_cod_puc, p.nom_cuenta
           FROM tab_ctas_empresa AS c
           JOIN tab_bancos AS b ON b.id_banco = c.id_banco
      LEFT JOIN tab_ctas_empresa_contab_tescxp AS m ON m.id_empresa = c.id_empresa AND m.cta_empresa = c.cta_empresa
      LEFT JOIN tab_puc AS p ON p.id_nivel = m.id_nivel AND p.id_cod_puc = m.id_cod_puc
          WHERE c.ind_borrado = FALSE
          ORDER BY b.nom_banco, c.cta_empresa"
    );

    // ---- Guarda la cuenta del PUC de una cuenta bancaria ('' = usar la general) ----
    // Parámetros: :id_empresa, :cta_empresa, :id_cod_puc
    $upd_cta_empresa_contab_tescxp = $pdo->prepare(
        "SELECT fun_update_cta_empresa_contab_tescxp(:id_empresa, :cta_empresa, :id_cod_puc)"
    );

    // ---- PANTALLA COMPROBANTES CONTABLES: todos los comprobantes con sus líneas (JSON) ----
    // y si su fecha está fuera de los períodos que Contabilidad recibe (solo los que faltan por enviar).
    // Sin parámetros.
    $list_comprobantes_tescxp = $pdo->prepare(
        "SELECT a.num_comprobante, a.id_tipcomprobante, t.nom_tipcomprobante, a.val_doc_origen, a.tip_pago,
                a.id_archivo_plano, ap.nom_archivo, a.num_lote, a.id_empresa, a.cta_empresa, a.val_beneficiario, a.cant_pagos,
                TO_CHAR(a.fecha_comprobante, 'YYYY-MM-DD') AS fecha_comprobante, a.val_concepto,
                a.total_debe, a.ind_estado, a.txt_motivo, a.num_comp_contab, a.num_oficial_contab,
                TO_CHAR(a.fec_envio AT TIME ZONE 'America/Bogota', 'YYYY-MM-DD HH24:MI') AS fec_envio, a.usuario_envio,
                a.usuario_crea, TO_CHAR(a.fec_crea AT TIME ZONE 'America/Bogota', 'YYYY-MM-DD HH24:MI') AS fec_crea,
                ae.nom_area AS nom_area_elabora,
                CASE WHEN a.ind_estado IN ('PENDIENTE', 'RECHAZADO')
                     THEN NOT COALESCE((SELECT p.ind_recibe FROM fun_periodo_recibe_comprobantes(a.fecha_comprobante) AS p), FALSE)
                     ELSE FALSE END AS ind_fuera_periodo,
                (SELECT json_agg(json_build_object(
                            'num_linea', d.num_linea, 'id_cod_puc', d.id_cod_puc, 'nom_cuenta', pu.nom_cuenta,
                            'descrip', d.descrip_det_comp, 'debito', d.valor_debito, 'credito', d.valor_credito,
                            'id_tercero', d.id_tercero, 'nom_tercero', te.nom_tercero, 'nom_area', ar.nom_area) ORDER BY d.num_linea)
                   FROM tab_det_comprobantes_tescxp AS d
                   JOIN tab_puc AS pu ON pu.id_nivel = d.id_nivel AND pu.id_cod_puc = d.id_cod_puc
              LEFT JOIN tab_terceros AS te ON te.id_tercero = d.id_tercero
              LEFT JOIN tab_areas AS ar ON ar.id_area = d.id_area
                  WHERE d.num_comprobante = a.num_comprobante AND d.id_tipcomprobante = a.id_tipcomprobante) AS lineas
           FROM tab_enc_comprobantes_tescxp AS a
           JOIN tab_tip_comprobantes AS t ON t.id_tipcomprobante = a.id_tipcomprobante
           JOIN tab_enc_archivo_plano AS ap ON ap.id_archivo_plano = a.id_archivo_plano
      LEFT JOIN tab_areas AS ae ON ae.id_area = a.id_area
          ORDER BY a.fec_crea DESC, a.num_comprobante DESC"
    );

    // ---- Pasa a REVERTIDO los ENVIADOS que Contabilidad devolvió por su cuenta. Columna: cantidad ----
    $sincronizar_comprobantes_tescxp = $pdo->prepare(
        "SELECT fun_sincronizar_comprobantes_tescxp() AS cantidad"
    );

    // ---- Período que Contabilidad está recibiendo hoy. Columnas: ind_recibe, anio_periodo, mes_periodo, txt_mensaje ----
    $get_periodo_contab_tescxp = $pdo->prepare(
        "SELECT a.ind_recibe, a.anio_periodo, a.mes_periodo, a.txt_mensaje
           FROM fun_periodo_recibe_comprobantes(CURRENT_DATE) AS a"
    );

    // ---- Envía los pendientes y rechazados. Parámetro: :usuario. Una fila por comprobante:
    //      num_comprobante, id_tipcomprobante, val_doc_origen, ind_resultado (ENVIADO | RECHAZADO | FUERA_PERIODO),
    //      txt_mensaje, num_oficial_contab
    $enviar_comprobantes_tescxp = $pdo->prepare(
        "SELECT a.num_comprobante, a.id_tipcomprobante, a.val_doc_origen, a.ind_resultado, a.txt_mensaje, a.num_oficial_contab
           FROM fun_enviar_comprobantes_tescxp(:usuario) AS a"
    );

    // ---- Pide a Contabilidad la reversión de uno ENVIADO. Parámetros: :num, :tipo, :motivo, :usuario ----
    $revertir_comprobante_tescxp = $pdo->prepare(
        "SELECT fun_revertir_comprobante_tescxp(:num, CAST(:tipo AS SMALLINT), :motivo, :usuario)"
    );

    // ---- Genera de nuevo el de un lote REVERTIDO. Parámetros: :num, :tipo.
    //      Columnas: num_comprobante, val_doc_origen (el nuevo)
    $regenerar_comprobante_tescxp = $pdo->prepare(
        "SELECT a.num_comprobante, a.val_doc_origen
           FROM fun_regenerar_comprobante_tescxp(:num, CAST(:tipo AS SMALLINT)) AS a"
    );

} catch (PDOException $e) {
    error_log("Error en prepare_tescxp.php: " . $e->getMessage());
    die("Error crítico al preparar consultas. Revise los logs del servidor.");
}
?>