<?php
// ========== PERSONALIZAR PÁGINA ==========
$pageTitle        = 'ERP ADSO — Tesorería';
$activeModule     = 'tescxp';
$page_title       = "ADSOERP | Parámetros de Tesorería";
$page_description = "Configuración general de días de pago, reembolsos de caja menor y cuentas contables";
$page_icon        = "bi-sliders";
$page_extra_css   = ['modules/tescxp/css/tcx_pantalla.css', 'modules/tescxp/css/pmtros_tescxp.css'];
$page_extra_js    = ['modules/tescxp/js/pmtros_tescxp.js'];
$page_erp_ui      = ['botones'];   // GUIA_PANTALLAS_ERP §2: solo lo que usa (sin lista ni modales)
$show_welcome     = false;
// ==========================================

if (!defined('INCLUDE_MENU_PRINCIPAL')) {
    header("Location: menu_principal.php");
    exit();
}

require_once('prepare_tescxp.php');

// ============================================================
// NIT DE LA EMPRESA (fijo, viene de Parámetros Generales)
// ============================================================
$list_pmtros_grales->execute();
$pmtros_grales = $list_pmtros_grales->fetch(PDO::FETCH_ASSOC);
$id_empresa_fijo = $pmtros_grales['id_empresa'] ?? '';

// ============================================================
// DÍAS DE LA SEMANA VÁLIDOS PARA PAGO (1=Lunes ... 6=Sábado)
// ============================================================
const DIAS_SEMANA = [
    1 => 'Lunes',
    2 => 'Martes',
    3 => 'Miércoles',
    4 => 'Jueves',
    5 => 'Viernes',
    6 => 'Sábado',
];

// ============================================================
// (04-dic) CUENTAS PUC DE LOS COMPROBANTES DE PAGO
// Lista blanca de lo que se acepta del POST (lo demás se ignora) y la
// ayuda de cada concepto: [línea visible, texto del ⓘ].
// ============================================================
if (!defined('TCX_CONCEPTOS_CONTAB')) define('TCX_CONCEPTOS_CONTAB', ['BANCO', 'PROVEEDOR', 'NOMINA', 'INV_CAPITAL', 'INV_INTERES', 'INV_RETEFTE']);
if (!defined('TCX_TIPOS_PAGO_CONTAB')) define('TCX_TIPOS_PAGO_CONTAB', ['CXP', 'NOM', 'INV']);
$tcx_ayuda_contab = [
    'BANCO'       => ['De dónde sale el dinero si la cuenta bancaria no tiene una propia (abajo).',
                      'Bancos: grupo 1110 o 1120, naturaleza débito y sin tercero. En el comprobante se acredita por el total pagado.'],
    'PROVEEDOR'   => ['La misma que acredita Compras al aprobar la orden de compra.',
                      'Pasivo (clase 2) que pide tercero: se debita por lo pagado, con el NIT del proveedor.'],
    'NOMINA'      => ['La misma que acredita Gestión Humana al liquidar la nómina.',
                      'Grupo 25 (obligaciones laborales): se debita por el neto pagado, con el documento del empleado.'],
    'INV_CAPITAL' => ['El capital que se le devuelve al inversor (la que acreditó Financiación).',
                      'Grupo 21, 2355 o 2380, naturaleza crédito: se debita por el capital de la cuota, con el NIT del inversor.'],
    'INV_INTERES' => ['Gasto financiero (5305) o, si Financiación ya causó los intereses, 2335.',
                      '5305 gastos financieros (débito, lleva el área) o 2335 costos y gastos por pagar (crédito): se debita por el interés bruto.'],
    'INV_RETEFTE' => ['La retención en la fuente que se le descuenta al inversor.',
                      'Grupo 2365 (ej. 236535 rendimientos financieros): se acredita por la retención, con el NIT del inversor.'],
];

// ============================================================
// MANEJO DE PETICIONES POST (SIEMPRE RESPONDEN CON JSON)
// ============================================================
if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    erp_validar_csrf();   // SEC-08: token de la sesión + origen
    header('Content-Type: application/json');
    $respuesta = ['success' => false, 'message' => '', 'errors' => []];

    // ---------- LISTA BLANCA (librería común erpadso/lib, paso 4) ----------
    // Primero se valida el FORMATO de todo lo que llega y solo después se
    // convierte con (int)/(float) o se manda a la base. Un campo vacío pasa
    // aquí: lo obligatorio lo sigue validando cada acción más abajo.
    // a) Campos del formulario: el error sale debajo de cada campo.
    $err_formato = erp_errores_formato([
        'sel_diapago1'      => ['numero', 'err-dias', 'Seleccione días de pago válidos.'],
        'sel_diapago2'      => ['numero', 'err-dias', 'Seleccione días de pago válidos.'],
        'sel_diapago3'      => ['numero', 'err-dias', 'Seleccione días de pago válidos.'],
        'txt_min_reembolso' => ['numero', 'err-min-reembolso', 'El valor mínimo de reembolso solo admite números enteros, sin puntos ni signos.'],
    ]);
    if ($err_formato) {
        http_response_code(422);
        $respuesta['errors'] = $err_formato;
        echo json_encode($respuesta);
        exit;
    }

    try {
        // ---------- (04-dic) GUARDAR CUENTAS PUC DE LOS COMPROBANTES ----------
        // Tipos de pago que contabiliza Tesorería, cuenta por concepto y cuenta de
        // cada cuenta bancaria. Todo o nada: si una cuenta no sirve, no se guarda
        // nada y el error sale en ese campo.
        if (isset($_POST['btn_guardar_cuentas'])) {
            $errores = [];

            // a) Tipos de pago: '1' encendido / '0' apagado (lista blanca)
            $tipos = [];
            $post_tipos = is_array($_POST['tipo_pago'] ?? null) ? $_POST['tipo_pago'] : [];
            foreach (TCX_TIPOS_PAGO_CONTAB as $tip) {
                if (!array_key_exists($tip, $post_tipos)) continue;
                $v = (string)$post_tipos[$tip];
                if ($v !== '0' && $v !== '1') { $errores['err-tcx-tipos'] = 'Valor no válido en los tipos de pago.'; continue; }
                $tipos[$tip] = $v === '1' ? 'true' : 'false';
            }

            // b) Cuenta por concepto (vacía = queda como está)
            $cuentas = [];
            foreach (TCX_CONCEPTOS_CONTAB as $concepto) {
                $cuenta = trim((string)($_POST['cuenta_' . $concepto] ?? ''));
                if ($cuenta === '') continue;
                if (!preg_match('/^[0-9]{4,20}$/', $cuenta)) {
                    $errores['err-tcx-cta-' . $concepto] = 'Seleccione una cuenta de la lista.';
                    continue;
                }
                $cuentas[$concepto] = $cuenta;
            }

            // c) Cuenta de cada cuenta bancaria ('' = usar la general). Solo las de la empresa.
            $bancos = [];
            $list_ctas_empresa_contab_tescxp->execute();
            $ctas_validas = [];
            foreach ($list_ctas_empresa_contab_tescxp->fetchAll(PDO::FETCH_ASSOC) as $ce) {
                $ctas_validas[(string)$ce['cta_empresa']] = (string)$ce['id_empresa'];
            }
            $post_bancos = is_array($_POST['banco_cta'] ?? null) ? $_POST['banco_cta'] : [];
            foreach ($post_bancos as $cta => $cuenta) {
                $cta    = (string)$cta;
                $cuenta = trim((string)$cuenta);
                if (!isset($ctas_validas[$cta])) continue;                       // no es de la empresa: se ignora
                if ($cuenta !== '' && !preg_match('/^[0-9]{4,20}$/', $cuenta)) {
                    $errores['err-tcx-banco-' . $cta] = 'Seleccione una cuenta de la lista.';
                    continue;
                }
                $bancos[$cta] = $cuenta;
            }

            if (!empty($errores)) {
                $respuesta['errors'] = $errores;
                echo json_encode($respuesta);
                exit;
            }

            $pdo->beginTransaction();
            $campo = 'err-tcx-tipos';
            try {
                foreach ($tipos as $tip => $genera) {
                    $campo = 'err-tcx-tipos';
                    $upd_tipo_pago_contab_tescxp->execute([':tip_pago' => $tip, ':ind_genera' => $genera]);
                }
                foreach ($cuentas as $concepto => $cuenta) {
                    $campo = 'err-tcx-cta-' . $concepto;
                    $upd_cuentas_contab_tescxp->execute([':id_concepto' => $concepto, ':id_cod_puc' => $cuenta]);
                }
                foreach ($bancos as $cta => $cuenta) {
                    $campo = 'err-tcx-banco-' . $cta;
                    $upd_cta_empresa_contab_tescxp->execute([':id_empresa' => $ctas_validas[$cta], ':cta_empresa' => $cta, ':id_cod_puc' => $cuenta]);
                }
                $pdo->commit();
            } catch (PDOException $e) {
                $pdo->rollBack();
                $respuesta['errors'] = [$campo => erp_limpiar_error_pg($e)];
                echo json_encode($respuesta);
                exit;
            }

            // Lo que quedó guardado (el JS lo toma como nuevo punto de partida)
            $list_cuentas_contab_tescxp->execute();
            $respuesta['cuentas'] = [];
            foreach ($list_cuentas_contab_tescxp->fetchAll(PDO::FETCH_ASSOC) as $fila) {
                $respuesta['cuentas'][$fila['id_concepto']] = $fila['id_cod_puc'];
            }
            $list_ctas_empresa_contab_tescxp->execute();
            $respuesta['bancos'] = [];
            foreach ($list_ctas_empresa_contab_tescxp->fetchAll(PDO::FETCH_ASSOC) as $fila) {
                $respuesta['bancos'][(string)$fila['cta_empresa']] = $fila['id_cod_puc'] ?? '';
            }
            $list_tipos_pago_contab_tescxp->execute();
            $respuesta['tipos'] = [];
            foreach ($list_tipos_pago_contab_tescxp->fetchAll(PDO::FETCH_ASSOC) as $fila) {
                $respuesta['tipos'][$fila['tip_pago']] = in_array($fila['ind_genera'], [true, 't', 'true', 1, '1'], true) ? '1' : '0';
            }
            $respuesta['success'] = true;
            $respuesta['message'] = 'Cuentas contables guardadas correctamente.';
            echo json_encode($respuesta);
            exit;
        }

        // ---------- GUARDAR PARÁMETROS (INSERT o UPDATE según exista) ----------
        if (isset($_POST['btn_guardar'])) {
            $fec_diapago1       = (int)($_POST['sel_diapago1']         ?? 0);
            $fec_diapago2       = (int)($_POST['sel_diapago2']         ?? 0);
            $fec_diapago3       = (int)($_POST['sel_diapago3']         ?? 0);
            $val_min_reembolso  = (float)($_POST['txt_min_reembolso']  ?? 0);
            $existe             = ($_POST['hid_existe']                ?? '0') === '1';

            $errores = [];

            if (empty($id_empresa_fijo)) {
                $errores['err-id-empresa'] = 'No se encontró el NIT de la empresa en Parámetros Generales. Configure primero ese módulo.';
            }
            if ($fec_diapago1 < 1 || $fec_diapago1 > 6) {
                $errores['err-diapago1'] = 'Seleccione un día válido (Lunes a Sábado).';
            }
            if ($fec_diapago2 < 1 || $fec_diapago2 > 6) {
                $errores['err-diapago2'] = 'Seleccione un día válido (Lunes a Sábado).';
            }
            if ($fec_diapago3 < 1 || $fec_diapago3 > 6) {
                $errores['err-diapago3'] = 'Seleccione un día válido (Lunes a Sábado).';
            }
            if (!empty($fec_diapago1) && !empty($fec_diapago2) && !empty($fec_diapago3)) {
                $dias = [$fec_diapago1, $fec_diapago2, $fec_diapago3];
                if (count($dias) !== count(array_unique($dias))) {
                    $errores['err-diapago3'] = 'Los tres días de pago deben ser diferentes entre sí.';
                }
            }
            if ($val_min_reembolso < 0 || $val_min_reembolso > 99999999) {
                $errores['err-min-reembolso'] = 'El valor mínimo de reembolso debe estar entre 0 y 99.999.999.';
            }

            if (!empty($errores)) {
                $respuesta['errors'] = $errores;
                echo json_encode($respuesta);
                exit;
            }

            $params = [
                ':wid_empresa'        => $id_empresa_fijo,
                ':wfec_diapago1'      => $fec_diapago1,
                ':wfec_diapago2'      => $fec_diapago2,
                ':wfec_diapago3'      => $fec_diapago3,
                ':wval_min_reembolso' => $val_min_reembolso,
            ];

            if ($existe) {
                $upd_pmtros_tescxp->execute($params);
                $respuesta['message'] = 'Parámetros actualizados correctamente.';
            } else {
                $ins_pmtros_tescxp->execute($params);
                $respuesta['message'] = 'Parámetros guardados correctamente.';
            }

            $respuesta['success'] = true;
            echo json_encode($respuesta);
            exit;
        }

        // Si no se reconoce ninguna acción
        $respuesta['message'] = 'Acción no válida.';
        echo json_encode($respuesta);
        exit;

    } catch (Exception $e) {
        $mensaje = erp_limpiar_error_pg($e);   // librería común: mensaje claro, detalle técnico al log
        $respuesta['message'] = $mensaje;
        echo json_encode($respuesta);
        exit;
    }
}

// ============================================================
// CARGAR PARÁMETROS ACTUALES (SOLO PARA LA VISTA INICIAL)
// ============================================================
$list_pmtros_tescxp->execute();
$pmtros = $list_pmtros_tescxp->fetch(PDO::FETCH_ASSOC);
$existe_pmtros = $pmtros !== false;

$dias_sel = array_values(array_filter([
    (int)($pmtros['fec_diapago1'] ?? 0),
    (int)($pmtros['fec_diapago2'] ?? 0),
    (int)($pmtros['fec_diapago3'] ?? 0),
]));

$dias_definidos = count($dias_sel);

$dias_nombres = $dias_definidos
    ? implode(' · ', array_map(fn($n) => DIAS_SEMANA[$n] ?? '', $dias_sel))
    : 'Sin definir';

$min_reembolso_val = (float)($pmtros['val_min_reembolso'] ?? 0);

// (01-dic) Festivos de hoy en adelante (próximos 6 meses), para la vista previa
// de las próximas fechas de pago. Es la misma regla de Cronograma de pagos:
// solo se programa en los días de pago, desde hoy, y nunca en un festivo.
$list_festivos->execute();
$festivos_pmt = [];
$hoy_pmt   = date('Y-m-d');
$hasta_pmt = date('Y-m-d', strtotime('+6 months'));
foreach ($list_festivos->fetchAll(PDO::FETCH_ASSOC) as $fst) {
    if ($fst['fecha'] >= $hoy_pmt && $fst['fecha'] <= $hasta_pmt) {
        $festivos_pmt[$fst['fecha']] = $fst['nom_festivo'];
    }
}

// (04-dic) Cuentas PUC de los comprobantes: lo configurado y lo que se puede elegir.
// Si la migración de comprobantes aún no se ha corrido, la pestaña lo avisa (no rompe la página).
$cuentasContab = [];
$opcionesPuc   = [];
$ctasBanco     = [];
$tiposPago     = [];
$cuentasListas = true;
try {
    $list_cuentas_contab_tescxp->execute();
    $cuentasContab = $list_cuentas_contab_tescxp->fetchAll(PDO::FETCH_ASSOC);
    $list_puc_cuentas_tescxp->execute();
    foreach ($list_puc_cuentas_tescxp->fetchAll(PDO::FETCH_ASSOC) as $op) {
        $opcionesPuc[$op['id_concepto']][] = $op;
    }
    $list_ctas_empresa_contab_tescxp->execute();
    $ctasBanco = $list_ctas_empresa_contab_tescxp->fetchAll(PDO::FETCH_ASSOC);
    $list_tipos_pago_contab_tescxp->execute();
    $tiposPago = $list_tipos_pago_contab_tescxp->fetchAll(PDO::FETCH_ASSOC);
} catch (PDOException $e) {
    error_log('[tescxp] Cuentas PUC no disponibles: ' . $e->getMessage());
    $cuentasListas = false;
}
$ctaConfiguradas = 0;
foreach ($cuentasContab as $cta) {
    if ($cta['id_cod_puc'] !== null) $ctaConfiguradas++;
}
$ctaTotal  = count($cuentasContab);
$ctaFaltan = $ctaTotal - $ctaConfiguradas;
$es_verdad = fn($v) => in_array($v, [true, 't', 'true', 1, '1'], true);

// Razón social (si Parámetros Generales la expone)
$nom_empresa = $pmtros_grales['nom_empresa']
    ?? $pmtros_grales['des_empresa']
    ?? $pmtros_grales['nombre_empresa']
    ?? '';

// ============================================================
// INICIO DEL HTML
// ============================================================
ob_start();
?>
<div id="mod-pmtros-tescxp" class="app-view active">

    <!-- ENCABEZADO -->
    <div class="module-header">
        <div class="module-header-text">
            <h1>Parámetros de Tesorería</h1>
            <p>Días de pago a proveedores, monto mínimo de reembolso de caja menor y cuentas contables de los pagos</p>
        </div>
    </div>

    <?php if (empty($id_empresa_fijo)): ?>

        <!-- SIN EMPRESA CONFIGURADA -->
        <div class="table-container">
            <div class="empty-state">
                <i class="fas fa-building"></i>
                <p>No hay una empresa registrada</p>
                <span>Configure la empresa en Parámetros Generales antes de definir estos parámetros</span>
            </div>
        </div>

    <?php else: ?>

    <div class="pmt-pg">

        <!-- ================= PANEL IZQUIERDO: RESUMEN ================= -->
        <div class="pmt-panel-l">
            <div class="pmt-cc">

                <div class="pmt-cc-top">
                    <span class="pmt-badge-act">Empresa activa</span>
                </div>

                <div class="pmt-cc-body">
                    <div class="pmt-cc-nit">NIT <?= htmlspecialchars($id_empresa_fijo) ?></div>
                    <div class="pmt-cc-name"><?= htmlspecialchars($nom_empresa !== '' ? $nom_empresa : 'Empresa registrada') ?></div>

                    <div class="pmt-cc-stats">

                        <div class="pmt-cc-stat">
                            <div class="pmt-cc-stat-label">Días de pago</div>
                            <div class="pmt-cc-stat-value" id="kpi-dias"><?= $dias_definidos ?>/3</div>
                        </div>

                        <div class="pmt-cc-stat">
                            <div class="pmt-cc-stat-label">Estado</div>
                            <div class="pmt-cc-status <?= $existe_pmtros ? 'ok' : 'pend' ?>">
                                <span class="pmt-cc-status-ico <?= $existe_pmtros ? 'green' : 'amber' ?>" id="stat-estado-icon">
                                    <i class="fas <?= $existe_pmtros ? 'fa-check-circle' : 'fa-exclamation-triangle' ?>"></i>
                                </span>
                                <span id="kpi-estado"><?= $existe_pmtros ? 'Configurada' : 'Sin configurar' ?></span>
                            </div>
                        </div>

                        <div class="pmt-cc-stat pmt-cc-stat-wide">
                            <div class="pmt-cc-stat-label">Reembolso mínimo de caja menor</div>
                            <div class="pmt-cc-stat-value" id="kpi-reembolso">$<?= number_format($min_reembolso_val, 0, ',', '.') ?></div>
                        </div>

                        <!-- (01-dic) Días programados: mini semana, nombres y próximo día de pago -->
                        <div class="pmt-cc-stat pmt-cc-stat-wide">
                            <div class="pmt-cc-stat-label">Días programados</div>
                            <div class="pmt-cc-week" id="kpi-semana" aria-hidden="true">
                                <?php foreach ([1 => 'L', 2 => 'M', 3 => 'M', 4 => 'J', 5 => 'V', 6 => 'S'] as $num => $letra): ?>
                                    <span class="pmt-cc-week-day <?= in_array($num, $dias_sel) ? 'on' : '' ?>" data-dia="<?= $num ?>" title="<?= DIAS_SEMANA[$num] ?>"><?= $letra ?></span>
                                <?php endforeach; ?>
                            </div>
                            <div class="pmt-cc-stat-days" id="kpi-dias-nombres"><?= htmlspecialchars($dias_nombres) ?></div>
                            <div class="pmt-cc-next" id="kpi-proximo"></div>
                        </div>

                        <!-- (04-dic) Cuentas PUC de los comprobantes de pago -->
                        <div class="pmt-cc-stat pmt-cc-stat-wide">
                            <div class="pmt-cc-stat-label">Cuentas PUC del comprobante</div>
                            <div class="pmt-cc-status <?= ($cuentasListas && $ctaFaltan === 0) ? 'ok' : 'pend' ?>" id="stat-cuentas-wrap">
                                <span class="pmt-cc-status-ico"><i class="fas <?= ($cuentasListas && $ctaFaltan === 0) ? 'fa-check-circle' : 'fa-exclamation-triangle' ?>" id="stat-cuentas-ico"></i></span>
                                <span id="stat-cuentas"><?= $cuentasListas ? "{$ctaConfiguradas} de {$ctaTotal} configuradas" : 'Sin instalar' ?></span>
                            </div>
                        </div>

                    </div>
                </div>

                <div class="pmt-cc-foot">
                    <div class="pmt-cc-meta">
                        <i class="fas fa-info-circle"></i>
                        <span>Los pagos a proveedores solo se programan en los días definidos aquí.</span>
                    </div>
                </div>

            </div>
        </div>

        <!-- ================= PANEL DERECHO: FORMULARIO ================= -->
        <div class="pmt-panel-r">

            <div class="pmt-cfg-header">
                <div class="pmt-cfg-icon"><i class="fas fa-sliders-h"></i></div>
                <h2 class="pmt-cfg-title">Configurar Parámetros</h2>
                <!-- (04-dic) Pestañas General / Cuentas PUC, en la línea del título -->
                <div class="pmt-tabs" role="tablist" aria-label="Secciones de los parámetros de Tesorería">
                    <button type="button" class="pmt-tab activa" role="tab" id="pmt-tab-general"
                            aria-controls="pmt-panel-general" aria-selected="true" data-pmt-tab="general">
                        <i class="fas fa-sliders-h"></i> General
                    </button>
                    <button type="button" class="pmt-tab" role="tab" id="pmt-tab-cuentas"
                            aria-controls="pmt-panel-cuentas" aria-selected="false" tabindex="-1" data-pmt-tab="cuentas">
                        <i class="fas fa-book"></i> Cuentas PUC
                        <span class="pmt-tab-aviso" id="pmt-tab-aviso" title="Cuentas sin configurar"
                              <?= ($cuentasListas && $ctaFaltan === 0) ? 'hidden' : '' ?>><?= $cuentasListas ? $ctaFaltan : '!' ?></span>
                    </button>
                </div>
                <p class="pmt-cfg-sub">Parámetros de tesorería · NIT <?= htmlspecialchars($id_empresa_fijo) ?> (viene de Parámetros Generales y no se modifica aquí)</p>
            </div>

            <div class="pmt-card" id="pmt-panel-general" role="tabpanel" aria-labelledby="pmt-tab-general">

                <form id="pmtros-form" novalidate>
                    <input type="hidden" name="btn_guardar" value="1">
                    <input type="hidden" name="hid_existe" id="hid-existe" value="<?= $existe_pmtros ? '1' : '0' ?>">

                    <div class="pmt-body">

                        <div class="pmt-fg">
                            <div class="week-head">
                                <span class="pmt-fl" id="lbl-dias">Días de pago programados <span class="required">*</span></span>
                                <span class="week-count" id="week-count" title="Haga clic en un día para elegirlo o quitarlo. Debe elegir exactamente 3."><?= $dias_definidos ?> de 3</span>
                            </div>

                            <!-- (01-dic) Un solo recuadro: arriba los días (fichas) y debajo, alineado
                                 columna por columna, el calendario de las próximas 2 semanas -->
                            <div class="week-box">
                                <div class="week-strip" id="week-strip" role="group" aria-labelledby="lbl-dias">
                                    <?php
                                    $dias_corto = [1 => 'L', 2 => 'M', 3 => 'M', 4 => 'J', 5 => 'V', 6 => 'S'];
                                    foreach ($dias_corto as $num => $letra):
                                        $activo = in_array($num, $dias_sel);
                                    ?>
                                        <button type="button"
                                                class="week-day <?= $activo ? 'active' : '' ?>"
                                                data-dia="<?= $num ?>"
                                                title="<?= DIAS_SEMANA[$num] ?>"
                                                aria-pressed="<?= $activo ? 'true' : 'false' ?>">
                                            <span class="week-day-letter"><?= $letra ?></span>
                                            <span class="week-day-name"><?= DIAS_SEMANA[$num] ?></span>
                                        </button>
                                    <?php endforeach; ?>
                                </div>

                                <!-- Calendario de las próximas 2 semanas (lo pinta el JS y se actualiza al
                                     marcar/desmarcar días, antes de guardar). Misma regla de Cronograma de
                                     pagos: desde hoy, solo los días elegidos y nunca un festivo. -->
                                <div class="pmt-cal">
                                    <div class="pmt-cal-head">
                                        <span>Próximas 2 semanas</span>
                                        <span class="pmt-cal-ley">
                                            <span class="ley pago">Día de pago</span>
                                            <span class="ley festivo">Festivo</span>
                                        </span>
                                    </div>
                                    <div class="pmt-cal-grid" id="pmt-cal-grid"></div>
                                </div>
                            </div>

                            <!-- Valores que se envían al servidor (los llena el JS al hacer clic en los días) -->
                            <?php for ($i = 1; $i <= 3; $i++): ?>
                                <input type="hidden" id="diapago<?= $i ?>" name="sel_diapago<?= $i ?>"
                                       value="<?= !empty($pmtros['fec_diapago' . $i]) ? (int)$pmtros['fec_diapago' . $i] : '' ?>">
                            <?php endfor; ?>

                            <span class="field-error" id="err-dias"></span>
                            <p class="pmt-proximas-nota" id="pmt-proximas-nota"></p>
                        </div>

                        <div class="pmt-fg">
                            <label class="pmt-fl" for="min-reembolso">Valor mínimo de reembolso de caja menor</label>
                            <div class="input-money">
                                <span class="money-prefix">$</span>
                                <!-- (01-dic) Se ve con puntos de miles (500.000); al servidor va solo el número,
                                     en el campo oculto txt_min_reembolso (la validación no cambia) -->
                                <input type="text" id="min-reembolso" class="form-input" inputmode="numeric" autocomplete="off"
                                       placeholder="50.000" maxlength="10"
                                       value="<?= number_format($min_reembolso_val, 0, ',', '.') ?>">
                                <input type="hidden" id="min-reembolso-val" name="txt_min_reembolso"
                                       value="<?= (int)$min_reembolso_val ?>">
                            </div>
                            <span class="field-error" id="err-min-reembolso"></span>
                            <p class="field-hint">Monto a partir del cual se habilita la creación de una nueva caja menor.</p>
                        </div>

                        <span class="field-error" id="err-id-empresa"></span>
                    </div>
                </form>

                <div class="pmt-form-footer">
                    <div class="pmt-chg-ind" id="pmt-chg-ind">Cambios sin guardar</div>
                    <button type="button" class="btn btn-secondary" id="btn-reset-pmtros">Restablecer</button>
                    <button type="button" class="btn btn-primary" id="btn-guardar-pmtros" disabled>
                        <i class="fas fa-save"></i> Guardar cambios
                    </button>
                </div>

            </div>

            <!-- ================= (04-dic) PESTAÑA CUENTAS PUC ================= -->
            <div class="pmt-card" id="pmt-panel-cuentas" role="tabpanel" aria-labelledby="pmt-tab-cuentas" hidden>
                <form id="pmt-form-cuentas" novalidate>
                    <input type="hidden" name="btn_guardar_cuentas" value="1">
                    <div class="pmt-body">

                        <?php if (!$cuentasListas): ?>
                            <div class="pmt-cta-aviso">
                                <i class="fas fa-exclamation-triangle"></i>
                                <span>Las cuentas contables todavía no están disponibles: falta instalar el módulo de Contabilidad
                                      o la migración de comprobantes de Tesorería (migracion_comprobantes_tescxp_v1.0.sql). Avise al administrador.</span>
                            </div>
                        <?php else: ?>

                        <!-- 1. Qué pagos contabiliza Tesorería -->
                        <div class="pmt-sec-title pmt-sec-primera">Pagos que generan comprobante</div>
                        <p class="pmt-cta-intro">Cuando el banco aprueba un pago, Tesorería genera su comprobante. Apague un tipo solo si otro módulo ya registra ese pago en Contabilidad.</p>
                        <div class="pmt-tipos" role="group" aria-label="Pagos que generan comprobante">
                            <?php foreach ($tiposPago as $tp):
                                $tip = $tp['tip_pago']; $on = $es_verdad($tp['ind_genera']); ?>
                                <label class="pmt-tipo">
                                    <input type="hidden" name="tipo_pago[<?= htmlspecialchars($tip) ?>]" value="0">
                                    <input type="checkbox" name="tipo_pago[<?= htmlspecialchars($tip) ?>]" value="1" data-pmt-tipo
                                           data-inicial="<?= $on ? '1' : '0' ?>" <?= $on ? 'checked' : '' ?>>
                                    <span class="pmt-tipo-txt">
                                        <b><?= htmlspecialchars($tp['nom_tipo']) ?></b>
                                        <small>Tipo <?= (int)$tp['id_tipcomprobante'] ?> · <?= htmlspecialchars($tp['nom_tipcomprobante'] ?? 'falta en Contabilidad') ?></small>
                                    </span>
                                </label>
                            <?php endforeach; ?>
                        </div>
                        <span class="field-error" id="err-tcx-tipos"></span>

                        <!-- 2. Cuenta por concepto -->
                        <div class="pmt-sec-title">Cuentas del comprobante</div>
                        <div class="pmt-cta-grid">
                            <?php foreach ($cuentasContab as $cta):
                                $concepto = $cta['id_concepto'];
                                $actual   = (string)($cta['id_cod_puc'] ?? '');
                                $opciones = $opcionesPuc[$concepto] ?? [];
                                $esDebito = $es_verdad($cta['ind_natura']);
                                $ayuda    = $tcx_ayuda_contab[$concepto] ?? ['', ''];
                                // Si la cuenta guardada ya no sirve (Contabilidad la inactivó, le creó subcuentas...)
                                $estaEnLista = $actual === '';
                                foreach ($opciones as $op) { if ($op['id_cod_puc'] === $actual) { $estaEnLista = true; break; } }
                            ?>
                            <div class="pmt-cta-fila">
                                <label class="pmt-cta-nombre" for="pmt-cta-<?= $concepto ?>">
                                    <?= htmlspecialchars($cta['nom_concepto']) ?>
                                    <span class="pmt-cta-nat <?= $esDebito ? 'deb' : 'cre' ?>" title="Naturaleza de la cuenta"><?= $esDebito ? 'Débito' : 'Crédito' ?></span>
                                    <span class="pmt-tip" tabindex="0" role="note" aria-label="<?= htmlspecialchars($ayuda[1]) ?>" data-tip="<?= htmlspecialchars($ayuda[1]) ?>"><i class="fas fa-info-circle"></i></span>
                                </label>
                                <span class="pmt-cta-ayuda" title="<?= htmlspecialchars(empty($opciones) ? 'Contabilidad aún no tiene esta cuenta en el PUC' : $ayuda[0]) ?>">
                                    <?= empty($opciones)
                                        ? 'Contabilidad aún no tiene una cuenta que sirva en el PUC: pídasela.'
                                        : htmlspecialchars($ayuda[0]) ?>
                                </span>
                                <select id="pmt-cta-<?= $concepto ?>" name="cuenta_<?= $concepto ?>" class="form-input pmt-cta-select"
                                        data-pmt-cuenta data-inicial="<?= htmlspecialchars($actual) ?>"
                                        <?= empty($opciones) && $actual === '' ? 'disabled' : '' ?>>
                                    <option value=""><?= empty($opciones) ? 'No hay cuentas disponibles' : 'Sin configurar — seleccione...' ?></option>
                                    <?php if (!$estaEnLista): ?>
                                        <option value="<?= htmlspecialchars($actual) ?>" selected>
                                            <?= htmlspecialchars($actual . ' · ' . ($cta['nom_cuenta'] ?? '')) ?> (ya no se puede usar)
                                        </option>
                                    <?php endif; ?>
                                    <?php foreach ($opciones as $op): ?>
                                        <option value="<?= htmlspecialchars($op['id_cod_puc']) ?>" <?= $op['id_cod_puc'] === $actual ? 'selected' : '' ?>>
                                            <?= htmlspecialchars($op['id_cod_puc'] . ' · ' . $op['nom_cuenta']) ?>
                                        </option>
                                    <?php endforeach; ?>
                                </select>
                                <span class="field-error <?= $estaEnLista ? '' : 'visible' ?>" id="err-tcx-cta-<?= $concepto ?>"><?= $estaEnLista ? '' : 'Esta cuenta ya no se puede usar en el PUC: elija otra.' ?></span>
                            </div>
                            <?php endforeach; ?>
                        </div>

                        <!-- 3. Cuenta de cada cuenta bancaria de la empresa (opcional) -->
                        <div class="pmt-sec-title">Cuenta de cada cuenta bancaria <span class="pmt-sec-opc">opcional</span></div>
                        <p class="pmt-cta-intro">Si cada cuenta bancaria tiene su propia cuenta en el PUC, elíjala: así la conciliación bancaria de Contabilidad cuadra cuenta por cuenta. Sin elegir, se usa «Bancos (cuenta general)».</p>
                        <?php if (empty($ctasBanco)): ?>
                            <p class="pmt-cta-vacio">No hay cuentas bancarias registradas en Cuentas de la empresa.</p>
                        <?php else: ?>
                        <div class="pmt-cta-grid">
                            <?php foreach ($ctasBanco as $cb):
                                $cta    = (string)$cb['cta_empresa'];
                                $actual = (string)($cb['id_cod_puc'] ?? '');
                                $opciones = $opcionesPuc['BANCO'] ?? [];
                                $estaEnLista = $actual === '';
                                foreach ($opciones as $op) { if ($op['id_cod_puc'] === $actual) { $estaEnLista = true; break; } }
                            ?>
                            <div class="pmt-cta-fila">
                                <label class="pmt-cta-nombre" for="pmt-banco-<?= htmlspecialchars($cta) ?>">
                                    <?= htmlspecialchars($cb['nom_banco']) ?>
                                </label>
                                <span class="pmt-cta-ayuda"><?= $es_verdad($cb['ind_tipocuenta']) ? 'Corriente' : 'Ahorros' ?> · <?= htmlspecialchars($cta) ?></span>
                                <select id="pmt-banco-<?= htmlspecialchars($cta) ?>" name="banco_cta[<?= htmlspecialchars($cta) ?>]" class="form-input pmt-cta-select"
                                        data-pmt-banco data-inicial="<?= htmlspecialchars($actual) ?>">
                                    <option value="">Usar la cuenta general</option>
                                    <?php if (!$estaEnLista): ?>
                                        <option value="<?= htmlspecialchars($actual) ?>" selected>
                                            <?= htmlspecialchars($actual . ' · ' . ($cb['nom_cuenta'] ?? '')) ?> (ya no se puede usar)
                                        </option>
                                    <?php endif; ?>
                                    <?php foreach ($opciones as $op): ?>
                                        <option value="<?= htmlspecialchars($op['id_cod_puc']) ?>" <?= $op['id_cod_puc'] === $actual ? 'selected' : '' ?>>
                                            <?= htmlspecialchars($op['id_cod_puc'] . ' · ' . $op['nom_cuenta']) ?>
                                        </option>
                                    <?php endforeach; ?>
                                </select>
                                <span class="field-error <?= $estaEnLista ? '' : 'visible' ?>" id="err-tcx-banco-<?= htmlspecialchars($cta) ?>"><?= $estaEnLista ? '' : 'Esta cuenta ya no se puede usar en el PUC: elija otra.' ?></span>
                            </div>
                            <?php endforeach; ?>
                        </div>
                        <?php endif; ?>

                        <?php endif; ?>
                    </div>

                    <div class="pmt-form-footer" <?= $cuentasListas ? '' : 'hidden' ?>>
                        <div class="pmt-chg-ind" id="pmt-cta-chg-ind">Cambios sin guardar</div>
                        <button type="button" class="btn btn-secondary" id="pmt-cta-btn-reset">Descartar</button>
                        <button type="button" class="btn btn-primary" id="pmt-cta-btn-save" disabled>
                            <i class="fas fa-save"></i> Guardar cuentas
                        </button>
                    </div>
                </form>
            </div>
        </div>

    </div>

    <?php endif; ?>

</div>

<!-- (01-dic) Festivos de los próximos meses, para la vista previa de fechas de pago -->
<script>
const festivosPmt = <?= json_encode((object)$festivos_pmt, JSON_HEX_TAG | JSON_HEX_APOS | JSON_HEX_QUOT | JSON_HEX_AMP) ?>;
</script>

<!-- TOAST -->
<div id="toast" class="tcx-toast hidden" role="status" aria-live="polite">
    <i class="fas fa-check-circle"></i>
    <span id="toast-message"></span>
</div>

<?php
$moduleContent = ob_get_clean();
echo $moduleContent;
?>
