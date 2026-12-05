<?php
// ==================================================
// Módulo: Comprobantes contables de Tesorería (ERP ADSO — Tesorería y CxP)
// --------------------------------------------------
// El «cuaderno» de comprobantes de Tesorería (guía «Comprobantes contables de
// cada módulo», 30-nov-2026). Los comprobantes se generan solos cuando el banco
// APRUEBA pagos (Historial de pagos › Importar respuesta del banco): uno por
// archivo plano y por importación (un «lote», documento PAG-<archivo>-<lote>).
//   tipo 3  Comprobante de egreso   pagos a proveedores y a inversores
//   tipo 26 Pago de nómina          pagos de nómina
// Aquí el jefe de Tesorería los revisa y pulsa «Enviar a Contabilidad». Los
// comprobantes NO se anulan: si uno está errado se envía, se pide la reversión y
// se genera de nuevo.
// Estados: PENDIENTE · ENVIADO · RECHAZADO · REVERTIDO
// ==================================================

// ========== PERSONALIZAR PÁGINA ==========
$pageTitle        = 'ERP ADSO — Tesorería';
$activeModule     = 'tescxp';
$page_title       = 'ADSOERP | Comprobantes contables de Tesorería';
$page_description = 'Comprobantes de los pagos aprobados por el banco y su envío a Contabilidad';
$page_icon        = 'bi-journal-check';
$page_extra_css   = ['modules/tescxp/css/tcx_pantalla.css', 'modules/tescxp/css/tcx_modales.css',
                     'modules/tescxp/css/comprobantes_tescxp.css'];
$page_extra_js    = ['modules/tescxp/js/comprobantes_tescxp.js'];
$page_erp_ui      = ['modales', 'indicadores', 'filtros', 'paginador', 'lista_fija', 'movil', 'botones', 'orden'];   // GUIA_PANTALLAS_ERP §2
$show_welcome     = false;
// ==========================================

if (!defined('INCLUDE_MENU_PRINCIPAL')) {
    header("Location: menu_principal.php");
    exit();
}

require_once('prepare_tescxp.php');

$usuario_actual = $_SESSION['usuario'] ?? $_SESSION['id_usuario'] ?? null;
if (!$usuario_actual) {
    header("Location: menu_principal.php");
    exit();
}

// Número del comprobante (texto): solo dígitos; tipo: 3 o 26
function cpt_num_valido(string $txt): bool {
    return preg_match('/^[0-9]{1,10}$/', $txt) === 1 && (int)$txt > 0;
}
function cpt_tipo_valido(string $txt): bool {
    return in_array($txt, ['3', '26'], true);
}
// Motivo obligatorio (mín. 5, máx. 500, lista blanca "texto"). Devuelve el error o null.
function cpt_error_motivo(string $motivo, string $que): ?string {
    if (mb_strlen($motivo) < 5)   return "Escriba el motivo de la {$que} (mínimo 5 caracteres).";
    if (mb_strlen($motivo) > 500) return 'El motivo puede tener máximo 500 caracteres.';
    if (!erp_texto_valido($motivo, 'texto')) return erp_msg_lista_blanca('El motivo', 'texto');
    return null;
}

// ============================================================
// MANEJO DE PETICIONES POST (AJAX)
// ============================================================
if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    erp_validar_csrf();   // SEC-08: token de la sesión + origen
    header('Content-Type: application/json');
    $respuesta = ['success' => false, 'message' => '', 'errors' => []];

    try {
        // --------------------------------------------------------
        // LISTAR (para refrescar la tabla después de cada acción)
        // --------------------------------------------------------
        if (isset($_POST['btn_listar'])) {
            $sincronizar_comprobantes_tescxp->execute();
            $respuesta['devueltos']    = (int)$sincronizar_comprobantes_tescxp->fetchColumn();
            $list_comprobantes_tescxp->execute();
            $respuesta['success']      = true;
            $respuesta['comprobantes'] = $list_comprobantes_tescxp->fetchAll(PDO::FETCH_ASSOC);
            echo json_encode($respuesta);
            exit;
        }

        // --------------------------------------------------------
        // ENVIAR A CONTABILIDAD (todos los pendientes y rechazados del período)
        // --------------------------------------------------------
        if (isset($_POST['btn_enviar'])) {
            $enviar_comprobantes_tescxp->execute([':usuario' => $usuario_actual]);
            $resultados = $enviar_comprobantes_tescxp->fetchAll(PDO::FETCH_ASSOC);
            $cuenta = ['ENVIADO' => 0, 'RECHAZADO' => 0, 'FUERA_PERIODO' => 0];
            foreach ($resultados as $r) {
                $cuenta[$r['ind_resultado']] = ($cuenta[$r['ind_resultado']] ?? 0) + 1;
            }
            $respuesta['success']    = true;
            $respuesta['resultados'] = $resultados;
            $respuesta['cuenta']     = $cuenta;
            $respuesta['message']    = empty($resultados)
                ? 'No hay comprobantes pendientes por enviar.'
                : "Enviados: {$cuenta['ENVIADO']} · Rechazados: {$cuenta['RECHAZADO']} · Fuera de período: {$cuenta['FUERA_PERIODO']}.";
            echo json_encode($respuesta);
            exit;
        }

        // Las demás acciones son sobre un comprobante
        $txt_num  = trim((string)($_POST['num_comprobante'] ?? ''));
        $txt_tipo = trim((string)($_POST['id_tipcomprobante'] ?? ''));
        if (!cpt_num_valido($txt_num) || !cpt_tipo_valido($txt_tipo)) {
            $respuesta['message'] = 'Comprobante no válido. Recargue la página.';
            echo json_encode($respuesta);
            exit;
        }
        $num  = (int)$txt_num;
        $tipo = (int)$txt_tipo;

        // --------------------------------------------------------
        // REVERTIR (enviado): Contabilidad crea la reversión espejo
        // --------------------------------------------------------
        if (isset($_POST['btn_revertir'])) {
            $motivo = trim((string)($_POST['motivo'] ?? ''));
            if (($err = cpt_error_motivo($motivo, 'reversión')) !== null) {
                $respuesta['errors']['err-cpt-motivo'] = $err;
                echo json_encode($respuesta);
                exit;
            }
            $revertir_comprobante_tescxp->execute([':num' => $num, ':tipo' => $tipo, ':motivo' => $motivo, ':usuario' => $usuario_actual]);
            $respuesta['success'] = true;
            $respuesta['message'] = 'Contabilidad registró la reversión. Si hace falta, genere el comprobante de nuevo.';
            echo json_encode($respuesta);
            exit;
        }

        // --------------------------------------------------------
        // GENERAR DE NUEVO (revertido)
        // --------------------------------------------------------
        if (isset($_POST['btn_regenerar'])) {
            $regenerar_comprobante_tescxp->execute([':num' => $num, ':tipo' => $tipo]);
            $nuevo = $regenerar_comprobante_tescxp->fetch(PDO::FETCH_ASSOC) ?: [];
            $respuesta['success'] = true;
            $respuesta['nuevo']   = $nuevo;
            $respuesta['message'] = 'Comprobante generado de nuevo para ' . ($nuevo['val_doc_origen'] ?? 'el lote') . ': queda pendiente por enviar.';
            echo json_encode($respuesta);
            exit;
        }

        $respuesta['message'] = 'Acción no válida.';
        echo json_encode($respuesta);
        exit;

    } catch (Exception $e) {
        $mensaje = erp_limpiar_error_pg($e);   // librería común: mensaje claro, detalle técnico al log
        $respuesta['message'] = $mensaje !== '' ? $mensaje : 'No se pudo completar la operación.';
        echo json_encode($respuesta);
        exit;
    }
}

// ============================================================
// CARGA DE DATOS PARA LA VISTA
// (si Contabilidad o la migración de comprobantes no están instaladas, la pantalla lo avisa)
// ============================================================
$comprobantes = [];
$periodo      = null;
$cpt_listo    = true;
$cuentas_faltan = [];
try {
    // Primero, los que Contabilidad devolvió por su cuenta pasan a REVERTIDO
    $sincronizar_comprobantes_tescxp->execute();
    $list_comprobantes_tescxp->execute();
    $comprobantes = $list_comprobantes_tescxp->fetchAll(PDO::FETCH_ASSOC);
    $get_periodo_contab_tescxp->execute();
    $periodo = $get_periodo_contab_tescxp->fetch(PDO::FETCH_ASSOC) ?: null;
    // Cuentas sin configurar: mientras falten, la respuesta del banco no se puede aplicar
    $list_cuentas_contab_tescxp->execute();
    foreach ($list_cuentas_contab_tescxp->fetchAll(PDO::FETCH_ASSOC) as $cta) {
        if ($cta['id_cod_puc'] === null) $cuentas_faltan[] = $cta['nom_concepto'];
    }
} catch (PDOException $e) {
    error_log('[tescxp] Comprobantes no disponibles: ' . $e->getMessage());
    $cpt_listo = false;
}
$recibe  = $periodo && in_array($periodo['ind_recibe'], [true, 't', 'true', 1, '1'], true);
$txt_mes = $periodo && $periodo['mes_periodo'] !== null
         ? str_pad((string)(int)$periodo['mes_periodo'], 2, '0', STR_PAD_LEFT) . '/' . (int)$periodo['anio_periodo'] : '';

// ============================================================
// INICIO DEL HTML
// ============================================================
ob_start();
?>

<div id="mod-comprobantes-tescxp" class="app-view active tcx-pantalla" data-lista-fija>

    <!-- ENCABEZADO -->
    <div class="module-header">
        <div class="module-header-text">
            <h1>Comprobantes contables</h1>
            <p>Comprobantes de los pagos que aprobó el banco (proveedores, nómina e inversores) y su envío a Contabilidad. Haga clic en uno para ver su asiento.</p>
        </div>
        <div class="module-header-acciones">
            <button type="button" id="cpt-btn-enviar" class="btn btn-primary" <?= ($cpt_listo && $recibe) ? '' : 'disabled' ?>>
                <i class="fas fa-paper-plane"></i> Enviar a Contabilidad
            </button>
        </div>
    </div>

    <?php if (!$cpt_listo): ?>
        <div class="cpt-periodo cpt-periodo-off">
            <i class="fas fa-triangle-exclamation"></i>
            <span>Los comprobantes contables todavía no están disponibles: falta instalar el módulo de Contabilidad
                  o la migración de comprobantes de Tesorería. Avise al administrador.</span>
        </div>
    <?php else: ?>
        <!-- Período que recibe Contabilidad -->
        <div class="cpt-periodo <?= $recibe ? '' : 'cpt-periodo-off' ?>" id="cpt-periodo">
            <i class="fas <?= $recibe ? 'fa-calendar-check' : 'fa-calendar-xmark' ?>"></i>
            <span><?= $recibe
                ? 'Contabilidad está recibiendo comprobantes del período <b>' . htmlspecialchars($txt_mes) . '</b>. Envíe los pendientes antes del cierre.'
                : htmlspecialchars($periodo['txt_mensaje'] ?? 'Contabilidad no tiene un período abierto: por ahora no recibe comprobantes.') ?></span>
        </div>
        <?php if (!empty($cuentas_faltan)): ?>
        <!-- Cuentas sin configurar: el banco no podrá aplicar pagos hasta que se configuren -->
        <div class="cpt-periodo cpt-periodo-off">
            <i class="fas fa-book"></i>
            <span>Faltan cuentas en <b>Parámetros de Tesorería › Cuentas PUC</b> (<?= htmlspecialchars(implode(', ', $cuentas_faltan)) ?>).
                  Mientras falten, la respuesta del banco de esos pagos no se puede aplicar.</span>
        </div>
        <?php endif; ?>
        <!-- Devueltos por Contabilidad que aún no se han generado de nuevo (lo llena comprobantes_tescxp.js) -->
        <div class="cpt-periodo cpt-devuelto hidden" id="cpt-devuelto">
            <i class="fas fa-rotate-left"></i>
            <span id="cpt-devuelto-texto"></span>
        </div>
    <?php endif; ?>

    <!-- Indicadores: los calcula comprobantes_tescxp.js sobre todos los comprobantes -->
    <div class="stats-grid">
        <div class="stat-card" style="--i:0">
            <div class="stat-icon amber"><i class="fas fa-hourglass-half"></i></div>
            <div class="stat-info">
                <div class="stat-label">Por enviar</div>
                <div class="stat-value" id="kpi-pendientes">0</div>
                <div class="stat-hint" id="kpi-pendientes-valor">$0</div>
            </div>
        </div>
        <div class="stat-card" style="--i:1">
            <div class="stat-icon rose"><i class="fas fa-circle-exclamation"></i></div>
            <div class="stat-info">
                <div class="stat-label">Rechazados</div>
                <div class="stat-value" id="kpi-rechazados">0</div>
                <div class="stat-hint">Revise el motivo</div>
            </div>
        </div>
        <div class="stat-card" style="--i:2">
            <div class="stat-icon blue"><i class="fas fa-calendar-xmark"></i></div>
            <div class="stat-info">
                <div class="stat-label">Fuera de período</div>
                <div class="stat-value" id="kpi-fuera">0</div>
                <div class="stat-hint">Pida a Contabilidad abrir el período</div>
            </div>
        </div>
        <div class="stat-card" style="--i:3">
            <div class="stat-icon green"><i class="fas fa-circle-check"></i></div>
            <div class="stat-info">
                <div class="stat-label">En Contabilidad</div>
                <div class="stat-value" id="kpi-enviados">0</div>
                <div class="stat-hint" id="kpi-enviados-valor">$0</div>
            </div>
        </div>
    </div>

    <!-- Filtros (componente "filtros": píldoras con conteo) -->
    <div class="filter-bar">
        <div class="filter-row">
            <div class="search-wrapper">
                <span class="search-icon"><i class="fas fa-search"></i></span>
                <input type="search" id="cpt-search" class="search-input" data-texto="busqueda" maxlength="60" autocomplete="off" placeholder="Buscar por documento, beneficiario, archivo o N.° de Contabilidad...">
            </div>
            <div class="filter-toggle-group" role="group" aria-label="Estado" data-para="cpt-filtro-estado">
                <button type="button" class="filter-toggle active" data-valor="porenviar" aria-pressed="true">Por enviar <span class="count" id="cpt-cnt-porenviar"></span></button>
                <button type="button" class="filter-toggle" data-valor="ENVIADO" aria-pressed="false">Enviados <span class="count" id="cpt-cnt-ENVIADO"></span></button>
                <button type="button" class="filter-toggle" data-valor="cerrados" aria-pressed="false">Revertidos <span class="count" id="cpt-cnt-cerrados"></span></button>
                <button type="button" class="filter-toggle" data-valor="all" aria-pressed="false">Todos <span class="count" id="cpt-cnt-all"></span></button>
            </div>
            <input type="hidden" id="cpt-filtro-estado" value="porenviar">
            <div class="filter-toggle-group" role="group" aria-label="Pago" data-para="cpt-filtro-tipo">
                <button type="button" class="filter-toggle active" data-valor="all" aria-pressed="true">Todos los pagos</button>
                <button type="button" class="filter-toggle" data-valor="CXP" aria-pressed="false">Proveedores</button>
                <button type="button" class="filter-toggle" data-valor="NOM" aria-pressed="false">Nómina</button>
                <button type="button" class="filter-toggle" data-valor="INV" aria-pressed="false">Inversores</button>
            </div>
            <input type="hidden" id="cpt-filtro-tipo" value="all">
            <button type="button" id="cpt-clear-filters" class="btn-clear-filter" hidden><i class="fas fa-eraser"></i> Limpiar</button>
        </div>
        <div class="filter-info" id="cpt-count" aria-live="polite">0 resultados</div>
    </div>

    <!-- Lista: clic en la fila abre el comprobante; el paginador agrega su pie -->
    <div class="table-container" data-lista>
        <div data-lista-scroll>
            <table id="tabla-comprobantes-tescxp" class="data-table" data-erp-movil data-erp-movil-titulo="1">
                <thead>
                    <tr>
                        <th>Documento</th>
                        <th>Fecha</th>
                        <th>Beneficiario</th>
                        <th class="text-right">Valor</th>
                        <th>Estado</th>
                        <th>Contabilidad</th>
                        <th class="col-acciones">Acciones</th>
                    </tr>
                </thead>
                <tbody id="cpt-tbody"></tbody>
            </table>
        </div>
    </div>

</div><!-- /#mod-comprobantes-tescxp -->


<!-- ══════════════════════════════════════════════
     MODAL: DETALLE DEL COMPROBANTE
     ══════════════════════════════════════════════ -->
<div id="cpt-modal" class="modal-overlay hidden">
    <div class="modal-box modal-box-wide">
        <div class="modal-header">
            <div class="modal-header-main">
                <div>
                    <h3 id="cpt-modal-titulo">Comprobante</h3>
                    <p class="modal-subtitle" id="cpt-modal-subtitulo"></p>
                </div>
            </div>
            <button type="button" class="modal-close" id="cpt-modal-close" aria-label="Cerrar"><i class="fas fa-times"></i></button>
        </div>
        <div class="modal-body ficha-body">
            <div id="cpt-cabecera"></div>
            <div class="ficha-secciones cpt-ficha-sec" id="cpt-info"></div>
            <section class="ficha-sec cpt-ficha-sec"><h4><i class="fas fa-list"></i> Asiento</h4>
                <table data-erp-movil data-erp-movil-titulo="1" class="ficha-tabla cpt-asiento">
                    <thead>
                        <tr>
                            <th>Cuenta</th>
                            <th>Descripción</th>
                            <th>Área</th>
                            <th class="text-right">Débito</th>
                            <th class="text-right">Crédito</th>
                        </tr>
                    </thead>
                    <tbody id="cpt-lineas"></tbody>
                </table>
            </section>
            <div id="cpt-accion"></div>
        </div>
    </div>
</div>

<!-- MODAL: CONFIRMACIÓN (reemplaza confirm() nativo) -->
<div id="cpt-confirm" class="modal-overlay hidden">
    <div class="modal-box confirm-box warn">
        <div class="confirm-icon"><i class="fas fa-paper-plane"></i></div>
        <h4 id="cpt-confirm-titulo">Enviar a Contabilidad</h4>
        <p id="cpt-confirm-texto"></p>
        <div class="modal-footer">
            <button type="button" class="btn btn-secondary" id="cpt-confirm-no">Cancelar</button>
            <button type="button" class="btn btn-primary" id="cpt-confirm-si">Sí, enviar</button>
        </div>
    </div>
</div>

<!-- MODAL: RESULTADO DEL ENVÍO -->
<div id="cpt-res-modal" class="modal-overlay hidden">
    <div class="modal-box modal-box-wide">
        <div class="modal-header">
            <div>
                <h3>Resultado del envío</h3>
                <p class="modal-subtitle" id="cpt-res-resumen"></p>
            </div>
            <button type="button" class="modal-close" id="cpt-res-close" aria-label="Cerrar"><i class="fas fa-times"></i></button>
        </div>
        <div class="modal-body">
            <table class="ficha-tabla cpt-res-tabla" data-erp-movil data-erp-movil-titulo="1">
                <thead><tr><th>Documento</th><th>Resultado</th><th>Detalle</th></tr></thead>
                <tbody id="cpt-res-lineas"></tbody>
            </table>
        </div>
        <div class="modal-footer">
            <button type="button" class="btn btn-primary" id="cpt-res-ok">Entendido</button>
        </div>
    </div>
</div>

<!-- TOAST -->
<div id="toast" class="tcx-toast hidden" role="status" aria-live="polite">
    <i class="fas fa-check-circle"></i>
    <span id="toast-message"></span>
</div>

<script>
    window.CPT_DATOS   = <?= json_encode($comprobantes, JSON_HEX_TAG | JSON_HEX_APOS | JSON_HEX_QUOT | JSON_HEX_AMP) ?>;
    window.CPT_PERIODO = <?= json_encode(['recibe' => $recibe, 'mes' => $txt_mes, 'listo' => $cpt_listo], JSON_HEX_TAG | JSON_HEX_APOS | JSON_HEX_QUOT | JSON_HEX_AMP) ?>;
</script>

<?php
$moduleContent = ob_get_clean();
echo $moduleContent;
?>
