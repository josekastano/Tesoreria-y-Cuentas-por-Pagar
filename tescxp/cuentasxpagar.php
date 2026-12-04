<?php
// ========== PERSONALIZAR PÁGINA ==========
$pageTitle        = 'ERP ADSO — Tesorería';
$activeModule     = 'tescxp';
$page_title       = "ADSOERP | Cuentas por Pagar";
$page_description = "Facturas de proveedores y nóminas por pagar que envía Gestión Humana";
$page_icon        = "bi-receipt";
$page_extra_css   = ['modules/tescxp/css/tcx_pantalla.css', 'modules/tescxp/css/tcx_modales.css', 'modules/tescxp/css/cuentasxpagar.css'];
$page_extra_js    = ['modules/tescxp/js/cuentasxpagar.js'];
$page_erp_ui      = ['modales', 'indicadores', 'filtros', 'paginador', 'lista_fija', 'movil', 'botones', 'orden'];   // GUIA_PANTALLAS_ERP §2
$show_welcome     = false;
// ==========================================

if (!defined('INCLUDE_MENU_PRINCIPAL')) {
    header("Location: menu_principal.php");
    exit();
}

require_once('prepare_tescxp.php');
require_once __DIR__ . '/../compro/src/prepare_compro.php';

// ============================================================
// CARGAR SELECTS (siempre se cargan para la vista inicial)
// ============================================================
$list_proveedores_dias_pago->execute();
$proveedores_dp = $list_proveedores_dias_pago->fetchAll(PDO::FETCH_ASSOC);

// PDO_PGSQL puede devolver los BOOLEAN como true/false o como 't'/'f'
function es_verdadero($v): bool {
    return $v === true || $v === 't' || $v === 'true' || $v === '1' || $v === 1;
}

// Indexado por id_proveedor para resolver los días de pago en PHP al validar
$proveedores_dp_idx   = [];
// Condiciones de crédito pactadas con cada proveedor (módulo Proveedores):
//   credito    → si el proveedor acepta pagos a crédito
//   max_cuotas → máximo de cuotas acordado (1 si no acepta crédito)
$proveedores_cond_idx = [];
foreach ($proveedores_dp as $p) {
    $proveedores_dp_idx[$p['id_proveedor']] = (int)$p['ind_dias_pago'];
    $credito = es_verdadero($p['ind_credito'] ?? false);
    $proveedores_cond_idx[$p['id_proveedor']] = [
        'credito'    => $credito,
        'max_cuotas' => $credito ? max(1, (int)($p['ind_num_cuotas'] ?? 1)) : 1,
    ];
}

// Condiciones de pago efectivas de una factura. (04-dic) Toda factura viene
// de una orden de compra, y manda el método de pago de la orden (met_pago):
// de contado → 1 cuota; a crédito → hasta el máximo de cuotas pactado con
// el proveedor. Devuelve ['credito' => bool, 'max_cuotas' => int].
function condiciones_pago(array $cond_prov, bool $oc_credito): array {
    $credito = $oc_credito;
    return [
        'credito'    => $credito,
        'max_cuotas' => $credito ? max(1, $cond_prov['max_cuotas']) : 1,
    ];
}

// ============================================================
// ÓRDENES DE COMPRA DISPONIBLES
// ============================================================
// tab_enc_ordcomp con ind_estado = 1 (Aprobado) y sin factura asociada:
// son las únicas que se pueden vincular a una factura nueva.
// NOTA: se carga ANTES del bloque POST porque la validación de "nueva
// factura" (más abajo) depende de $ordenes_idx para comprobar que la OC
// existe y a qué proveedor pertenece.

// Total ya facturado contra cada orden, para calcular el saldo disponible
// con la misma lógica que valida fun_insert_cuentasxpagar (val_total -
// suma de facturas ya registradas contra esa orden). Consulta en prepare_tescxp.php §15.
$list_facturado_x_oc->execute();
$facturado_x_oc = [];
foreach ($list_facturado_x_oc->fetchAll(PDO::FETCH_ASSOC) as $f) {
    $facturado_x_oc[(string)$f['id_ordencompra']] = (float)$f['val_facturado'];
}

$list_ordencompra->execute();
$ordenes_todas = $list_ordencompra->fetchAll(PDO::FETCH_ASSOC);

// Se excluyen las órdenes que no están Aprobadas (Pendientes o Anuladas no
// pasan la validación de fun_insert_cuentasxpagar) y las que ya no tienen
// saldo disponible (ya facturadas por el valor total de la orden): ninguna
// de las dos se puede usar en una factura nueva, así que no tiene sentido
// mostrarlas como opción.
$ordenes = [];
foreach ($ordenes_todas as $o) {
    if ((int)$o['ind_estado'] !== 1) {
        continue;
    }

    $facturado = $facturado_x_oc[(string)$o['id_ordencompra']] ?? 0.0;
    $saldo     = (float)$o['val_total'] - $facturado;
    if ($saldo <= 0) {
        continue;
    }
    $o['val_facturado']        = $facturado;
    $o['val_saldo_disponible'] = $saldo;
    $ordenes[] = $o;
}

// Índice id_ordencompra => id_proveedor, para validar la pareja en el POST
// e índice id_ordencompra => ¿es a crédito? (met_pago de la orden)
// e índice id_ordencompra => saldo por facturar (el valor que debe llevar la factura)
$ordenes_idx         = [];
$ordenes_credito_idx = [];
$ordenes_saldo_idx   = [];
foreach ($ordenes as $o) {
    $ordenes_idx[(string)$o['id_ordencompra']]         = $o['id_proveedor'];
    $ordenes_credito_idx[(string)$o['id_ordencompra']] = es_verdadero($o['met_pago'] ?? false);
    $ordenes_saldo_idx[(string)$o['id_ordencompra']]   = (float)$o['val_saldo_disponible'];
}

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
    // a) Datos que no digita el usuario (ocultos): aviso general.
    $err_formato = erp_errores_formato([
        'hid_id_factura'    => ['numero', 'err-hid-factura', 'Factura no válida.'],
        'hid_id_cxp_nomina' => ['numero', 'err-hid-cxp-nomina', 'Nómina no válida.'],
    ]);
    if ($err_formato) {
        http_response_code(422);
        $respuesta['message'] = reset($err_formato);
        echo json_encode($respuesta);
        exit;
    }
    // b) Campos del formulario: el error sale debajo de cada campo.
    $err_formato = erp_errores_formato([
        'txt_id_factura'     => ['numero', 'err-new-id-factura', 'El número de factura solo admite números.'],
        'sel_id_proveedor'   => ['numero', 'err-new-proveedor', 'Seleccione un proveedor válido.'],
        'hid_id_ordencompra' => ['numero', 'err-new-oc', 'Seleccione la orden de compra de la factura.'],
        'txt_val_factura'    => ['numero', 'err-new-valor', 'El valor solo admite números enteros, sin puntos ni signos.'],
        'txt_num_cuotas'     => ['numero', 'err-new-cuotas', 'El número de cuotas solo admite números.'],
        'txt_obs_devolucion' => ['texto', 'err-dev-motivo', erp_msg_lista_blanca('El motivo de la devolución', 'texto')],
    ]);
    // Fechas (AAAA-MM-DD): la lista blanca no trae tipo fecha.
    foreach (['txt_fec_emision' => 'err-new-emision'] as $campo_fecha => $id_err_fecha) {
        $v_fecha = $_POST[$campo_fecha] ?? '';
        if ($v_fecha === '') continue;
        if (!is_string($v_fecha) || !preg_match('/^(\d{4})-(\d{2})-(\d{2})$/', $v_fecha, $p_fecha)
            || !checkdate((int)$p_fecha[2], (int)$p_fecha[3], (int)$p_fecha[1])) {
            $err_formato[$id_err_fecha] = 'La fecha no es válida.';
        }
    }
    if ($err_formato) {
        http_response_code(422);
        $respuesta['errors'] = $err_formato;
        echo json_encode($respuesta);
        exit;
    }

    try {
        // ---------- OBTENER CUOTAS DE UNA FACTURA (para el modal de detalle) ----------
        if (isset($_POST['btn_ver_cuotas'])) {
            $id_factura = (int)($_POST['hid_id_factura'] ?? 0);
            if ($id_factura <= 0) {
                throw new Exception('Factura no válida.');
            }

            // El placeholder de $list_cuotasxfactura (prepare_tescxp.php) es :wid_factura
            $list_cuotasxfactura->execute([':wid_factura' => $id_factura]);
            $cuotas = $list_cuotasxfactura->fetchAll(PDO::FETCH_ASSOC);

            $respuesta['success'] = true;
            $respuesta['cuotas']  = $cuotas;
            echo json_encode($respuesta);
            exit;
        }

        // ---------- NUEVA FACTURA ----------
        if (isset($_POST['btn_nuevo'])) {
            $id_factura   = (int)($_POST['txt_id_factura']    ?? 0);
            $id_proveedor = trim($_POST['sel_id_proveedor']   ?? '');
            $fec_emision  = trim($_POST['txt_fec_emision']    ?? '');
            $val_factura  = (float)($_POST['txt_val_factura'] ?? 0);
            $num_cuotas   = (int)($_POST['txt_num_cuotas']    ?? 0);
            $id_ordencompra = trim($_POST['hid_id_ordencompra'] ?? '');

            $errores = [];

            if ($id_factura < 1 || $id_factura > 99999999) {
                $errores['err-new-id-factura'] = 'El número de factura debe estar entre 1 y 99.999.999.';
            }
            if (empty($id_proveedor) || !isset($proveedores_dp_idx[$id_proveedor])) {
                $errores['err-new-proveedor'] = 'Seleccione un proveedor válido.';
            }
            if (empty($fec_emision)) {
                $errores['err-new-emision'] = 'La fecha de emisión es obligatoria.';
            }
            if ($val_factura < 0 || $val_factura > 9999999999) {
                $errores['err-new-valor'] = 'El valor de la factura debe estar entre 0 y 9.999.999.999.';
            }
            if ($num_cuotas < 1 || $num_cuotas > 99) {
                $errores['err-new-cuotas'] = 'El número de cuotas debe estar entre 1 y 99.';
            }

            // (04-dic) La orden de compra es OBLIGATORIA: no hay facturas sin
            // orden (ya no existe la «compra directa»). id_ordencompra es
            // DECIMAL(6,0) NOT NULL CHECK(> 0); fun_insert_cuentasxpagar lo
            // vuelve a validar.
            if ($id_ordencompra === '' || !ctype_digit($id_ordencompra) || (int)$id_ordencompra < 1) {
                $errores['err-new-oc'] = 'Toda factura debe estar ligada a una orden de compra: seleccione la orden.';
            } elseif (!isset($ordenes_idx[$id_ordencompra])) {
                $errores['err-new-oc'] = 'La orden de compra no está disponible (debe estar aprobada y con saldo por facturar).';
            } elseif ($ordenes_idx[$id_ordencompra] !== $id_proveedor) {
                $errores['err-new-oc'] = 'La orden de compra pertenece a otro proveedor.';
            } else {
                // El valor no se digita: es el saldo por facturar de la orden.
                // Se toma del servidor, no del formulario, para que no se pueda alterar.
                $val_factura = $ordenes_saldo_idx[$id_ordencompra];
            }

            // Número de cuotas según la modalidad de pago (contado / crédito).
            // Solo se valida si el proveedor y la orden ya son válidos, porque
            // la modalidad depende de ellos.
            if (!isset($errores['err-new-proveedor']) && !isset($errores['err-new-oc'])
                && !isset($errores['err-new-cuotas'])) {
                $cond = condiciones_pago($proveedores_cond_idx[$id_proveedor], $ordenes_credito_idx[$id_ordencompra]);

                if (!$cond['credito'] && $num_cuotas !== 1) {
                    $errores['err-new-cuotas'] = 'La orden de compra es de contado: la factura debe registrarse en 1 sola cuota.';
                } elseif ($num_cuotas > $cond['max_cuotas']) {
                    $errores['err-new-cuotas'] = "El máximo de cuotas pactado con el proveedor es {$cond['max_cuotas']}.";
                }
            }

            if (!empty($errores)) {
                $respuesta['errors'] = $errores;
                echo json_encode($respuesta);
                exit;
            }

            // Fecha de vencimiento = fecha de emisión + días de pago del proveedor
            $dias_pago       = $proveedores_dp_idx[$id_proveedor];
            $fec_vencimiento = date('Y-m-d', strtotime($fec_emision . " +{$dias_pago} days"));

            $ins_cuentasxpagar->execute([
                ':wid_factura'      => $id_factura,
                ':wid_proveedor'    => $id_proveedor,
                ':wfec_emision'     => $fec_emision,
                ':wfec_vencimiento' => $fec_vencimiento,
                ':wval_factura'     => $val_factura,
                ':wnum_cuotas'      => $num_cuotas,
                ':wid_ordencompra'  => (int)$id_ordencompra,
            ]);

            $respuesta['success'] = true;
            $respuesta['message'] = 'Factura registrada correctamente. Las cuotas se generaron automáticamente.';
            echo json_encode($respuesta);
            exit;
        }

        // ---------- NÓMINA POR PAGAR: EMPLEADOS (para el modal de detalle) ----------
        // (cxp-nomina 30-nov) Copia de los datos bancarios que envió Gestión
        // Humana y, si ya fue al banco, la respuesta para cada empleado.
        if (isset($_POST['btn_ver_cxp_nomina'])) {
            $id_cxp_nomina = (int)($_POST['hid_id_cxp_nomina'] ?? 0);
            if ($id_cxp_nomina <= 0) {
                throw new Exception('Nómina no válida.');
            }

            $list_det_cxp_nomina->execute([':wid_cxp_nomina' => $id_cxp_nomina]);
            $empleados = $list_det_cxp_nomina->fetchAll(PDO::FETCH_ASSOC);
            foreach ($empleados as &$emp) {
                $emp['tipo_cuenta'] = es_verdadero($emp['ind_tipocuenta']) ? 'Corriente' : 'Ahorros';
            }
            unset($emp);

            $respuesta['success']   = true;
            $respuesta['empleados'] = $empleados;
            echo json_encode($respuesta);
            exit;
        }

        // ---------- NÓMINA POR PAGAR: DEVOLVER A GESTIÓN HUMANA ----------
        // Solo si no está en un cronograma (lo valida fun_devolver_cxp_nomina).
        // El motivo es obligatorio: es lo que lee Gestión Humana para corregir.
        if (isset($_POST['btn_devolver_cxp_nomina'])) {
            $id_cxp_nomina = (int)($_POST['hid_id_cxp_nomina'] ?? 0);
            $motivo        = trim((string)($_POST['txt_obs_devolucion'] ?? ''));

            if ($id_cxp_nomina <= 0) {
                throw new Exception('Nómina no válida.');
            }
            $largo = mb_strlen($motivo);
            if ($largo < 5 || $largo > 200) {
                $respuesta['errors'] = ['err-dev-motivo' => 'Escriba el motivo de la devolución (entre 5 y 200 caracteres).'];
                echo json_encode($respuesta);
                exit;
            }

            $devolver_cxp_nomina->execute([
                ':wid_cxp_nomina'  => $id_cxp_nomina,
                ':wobs_devolucion' => $motivo,
            ]);

            $respuesta['success'] = true;
            $respuesta['message'] = 'Nómina devuelta a Gestión Humana. Allá pueden corregir y volver a enviarla.';
            echo json_encode($respuesta);
            exit;
        }

        // Si no se reconoce ninguna acción
        $respuesta['message'] = 'Acción no válida.';
        echo json_encode($respuesta);
        exit;

    } catch (Exception $e) {
        $mensaje = erp_limpiar_error_pg($e);   // librería común: mensaje claro, detalle técnico al log
        // El motivo de la devolución se muestra debajo de su campo
        if (isset($_POST['btn_devolver_cxp_nomina']) && stripos($mensaje, 'motivo') !== false) {
            $respuesta['errors'] = ['err-dev-motivo' => $mensaje];
            echo json_encode($respuesta);
            exit;
        }
        $respuesta['message'] = $mensaje;
        echo json_encode($respuesta);
        exit;
    }
}

// ============================================================
// CARGAR TABLA (SOLO PARA LA VISTA INICIAL)
// ============================================================
$list_cuentasxpagar->execute();
$facturas = $list_cuentasxpagar->fetchAll(PDO::FETCH_ASSOC);

// (cxp-nomina 30-nov) Nóminas por pagar que envía Gestión Humana
$list_cxp_nomina->execute();
$cxp_nomina = $list_cxp_nomina->fetchAll(PDO::FETCH_ASSOC);
$nominas_por_programar = count(array_filter($cxp_nomina, fn($n) => $n['estado'] === 'PENDIENTE'));

// ============================================================
// INICIO DEL HTML
// ============================================================
ob_start();
?>

<div id="mod-cuentasxpagar" class="app-view active tcx-pantalla" data-lista-fija>

    <!-- ENCABEZADO -->
    <div class="module-header">
        <div class="module-header-text">
            <h1>Cuentas por pagar</h1>
            <p>Facturas de proveedores y nóminas que envía Gestión Humana. Haga clic en una fila para ver su detalle.</p>
        </div>
        <div class="module-header-acciones">
            <button type="button" id="btn-add-factura" class="btn btn-primary"><i class="fas fa-plus"></i> Nueva factura</button>
        </div>
    </div>

    <!-- SECCIONES (cxp-nomina 30-nov): las facturas se registran aquí; las
         nóminas llegan cuando Gestión Humana pulsa «Enviar a Tesorería». -->
    <div class="ap-tabs" role="tablist" aria-label="Tipo de cuenta por pagar">
        <button type="button" class="ap-tab active" role="tab" aria-selected="true" data-tab="facturas">
            <i class="fas fa-file-invoice-dollar"></i> Facturas
            <span class="ap-tab-count"><?= count($facturas) ?></span>
        </button>
        <button type="button" class="ap-tab" role="tab" aria-selected="false" data-tab="nomina">
            <i class="fas fa-users"></i> Nómina
            <span class="ap-tab-count"><?= count($cxp_nomina) ?></span>
            <?php if ($nominas_por_programar > 0): ?>
                <span class="ap-tab-alerta" title="Nóminas recibidas de Gestión Humana que aún no están en un cronograma"><?= $nominas_por_programar ?> por programar</span>
            <?php endif; ?>
        </button>
    </div>

    <!-- Indicadores de la sección activa: los calcula cuentasxpagar.js -->
    <div class="stats-grid">
        <div class="stat-card" style="--i:0">
            <div class="stat-icon blue"><i class="fas fa-file-invoice-dollar" id="stat-1-icono"></i></div>
            <div class="stat-info">
                <div class="stat-label" id="stat-1-label">Total facturas</div>
                <div class="stat-value" id="stat-total">0</div>
                <div class="stat-hint" id="stat-1-hint">Registradas</div>
            </div>
        </div>
        <div class="stat-card" style="--i:1">
            <div class="stat-icon amber"><i class="fas fa-clock" id="stat-2-icono"></i></div>
            <div class="stat-info">
                <div class="stat-label" id="stat-2-label">En deuda</div>
                <div class="stat-value" id="stat-pendientes">0</div>
                <div class="stat-hint" id="stat-2-hint">Con saldo por pagar</div>
            </div>
        </div>
        <div class="stat-card" style="--i:2">
            <div class="stat-icon rose"><i class="fas fa-exclamation-triangle" id="stat-3-icono"></i></div>
            <div class="stat-info">
                <div class="stat-label" id="stat-3-label">Vencidas</div>
                <div class="stat-value" id="stat-vencidas">0</div>
                <div class="stat-hint" id="stat-3-hint">Pasaron su vencimiento</div>
            </div>
        </div>
        <div class="stat-card" style="--i:3">
            <div class="stat-icon green"><i class="fas fa-coins" id="stat-4-icono"></i></div>
            <div class="stat-info">
                <div class="stat-label" id="stat-4-label">Saldo por pagar</div>
                <div class="stat-value" id="stat-saldo">$0</div>
                <div class="stat-hint" id="stat-saldo-hint">De las facturas en deuda</div>
            </div>
        </div>
    </div>

    <!-- Filtros (componente "filtros": píldoras con conteo). Cada sección tiene los suyos -->
    <div class="filter-bar">
        <div class="filter-row">
            <div class="search-wrapper">
                <span class="search-icon"><i class="fas fa-search"></i></span>
                <input type="search" id="factura-search" class="search-input" maxlength="60" autocomplete="off" placeholder="Buscar por proveedor, NIT, factura u orden..." data-texto="busqueda">
            </div>
            <div class="filter-toggle-group" role="group" aria-label="Estado" data-para="factura-filtro-estado" id="fac-filtros">
                <button type="button" class="filter-toggle active" data-valor="all" aria-pressed="true">Todas <span class="count" id="fac-cnt-all"></span></button>
                <button type="button" class="filter-toggle" data-valor="pendiente" aria-pressed="false">En deuda <span class="count" id="fac-cnt-pendiente"></span></button>
                <button type="button" class="filter-toggle" data-valor="vencida" aria-pressed="false">Vencidas <span class="count" id="fac-cnt-vencida"></span></button>
                <button type="button" class="filter-toggle" data-valor="pagada" aria-pressed="false">Pagadas <span class="count" id="fac-cnt-pagada"></span></button>
            </div>
            <input type="hidden" id="factura-filtro-estado" value="all">
            <div class="filter-toggle-group" role="group" aria-label="Estado de la nómina" data-para="cxpn-filtro-estado" id="cxpn-filtros" hidden>
                <button type="button" class="filter-toggle active" data-valor="all" aria-pressed="true">Todas <span class="count" id="cxpn-cnt-all"></span></button>
                <button type="button" class="filter-toggle" data-valor="por_programar" aria-pressed="false">Por programar <span class="count" id="cxpn-cnt-por_programar"></span></button>
                <button type="button" class="filter-toggle" data-valor="en_tramite" aria-pressed="false">En trámite <span class="count" id="cxpn-cnt-en_tramite"></span></button>
                <button type="button" class="filter-toggle" data-valor="pagada" aria-pressed="false">Pagadas <span class="count" id="cxpn-cnt-pagada"></span></button>
                <button type="button" class="filter-toggle" data-valor="devuelta" aria-pressed="false">Devueltas <span class="count" id="cxpn-cnt-devuelta"></span></button>
            </div>
            <input type="hidden" id="cxpn-filtro-estado" value="all">
            <button type="button" id="btn-clear-filters" class="btn-clear-filter" hidden><i class="fas fa-eraser"></i> Limpiar</button>
        </div>
        <div class="filter-info" id="facturas-count" aria-live="polite">0 resultados</div>
    </div>

    <!-- Listas (una por sección): las pinta cuentasxpagar.js; clic en la fila abre el detalle; el paginador agrega su pie -->
    <div class="table-container" data-lista>
        <div data-lista-scroll>
            <table id="facturas-table" class="data-table" data-erp-movil data-erp-movil-titulo="3">
                <thead>
                    <tr>
                        <th>Factura</th>
                        <th>Orden de compra</th>
                        <th>Proveedor</th>
                        <th>Emisión</th>
                        <th>Vencimiento</th>
                        <th class="text-right">Valor</th>
                        <th class="text-right">Saldo</th>
                        <th class="text-center">Cuotas</th>
                        <th>Estado</th>
                    </tr>
                </thead>
                <tbody id="facturas-tbody"></tbody>
            </table>
            <table id="cxpn-table" class="data-table" data-erp-movil data-erp-movil-titulo="1" hidden>
                <thead>
                    <tr>
                        <th>Nómina</th>
                        <th>Periodo</th>
                        <th>Recibida</th>
                        <th class="text-center">Empleados</th>
                        <th class="text-right">Total</th>
                        <th>Cronograma</th>
                        <th>Estado</th>
                    </tr>
                </thead>
                <tbody id="cxpn-tbody"></tbody>
            </table>
        </div>
    </div>
</div>

<!-- MODAL: NUEVA FACTURA -->
<div id="modal-new-factura" class="modal-overlay hidden">
    <div class="modal-box modal-box-factura">
        <div class="modal-header">
            <div>
                <h3>Nueva factura</h3>
                <p>Registre la factura de una orden de compra</p>
            </div>
            <button type="button" class="modal-close btn-close-new-modal" aria-label="Cerrar"><i class="fas fa-times"></i></button>
        </div>
        <div class="modal-body">
            <form id="new-factura-form" novalidate>
                <input type="hidden" name="btn_nuevo" value="1">

                <!-- (04-dic) ORDEN DE COMPRA — OBLIGATORIA. Toda factura viene de una
                     orden de compra aprobada con saldo por facturar: la orden define el
                     proveedor, el valor (su saldo) y si es de contado o a crédito.
                     Ya no existe la «compra directa». -->
                <div class="form-field oc-field">
                    <input type="hidden" name="hid_id_ordencompra" id="new-id-ordencompra" value="">
                    <label class="form-label">Orden de compra <span class="required">*</span></label>
                    <!-- Resumen de lo elegido; el detalle se busca en su propio modal -->
                    <div class="oc-selected" id="oc-selected">
                        <span class="oc-selected-ico" aria-hidden="true"><i class="fas fa-file-invoice"></i></span>
                        <div class="oc-selected-info">
                            <span class="oc-selected-num" id="oc-selected-num">Ninguna orden seleccionada</span>
                            <span class="oc-selected-meta" id="oc-selected-meta">Busque la orden de compra de la que viene esta factura.</span>
                        </div>
                        <button type="button" class="btn btn-secondary" id="btn-open-oc-modal">
                            <i class="fas fa-magnifying-glass"></i> <span id="btn-open-oc-texto">Buscar orden</span>
                        </button>
                    </div>
                    <span class="field-error" id="err-new-oc"></span>
                </div>

                <!-- Número y proveedor comparten fila (el modal es más ancho) -->
                <div class="form-grid form-grid-factura">
                <div class="form-field">
                    <label class="form-label">Número de Factura <span class="required">*</span></label>
                    <input type="number" id="new-id-factura" name="txt_id_factura" class="form-input" placeholder="Ej: 1024" min="1" max="99999999">
                    <span class="field-error" id="err-new-id-factura"></span>
                </div>
                <div class="form-field">
                    <label class="form-label">Proveedor <span class="required">*</span></label>
                    <select id="new-id-proveedor" name="sel_id_proveedor" class="form-input">
                        <option value="">Seleccione...</option>
                        <?php foreach ($proveedores_dp as $p):
                            $cond_p = $proveedores_cond_idx[$p['id_proveedor']];
                        ?>
                            <option value="<?= htmlspecialchars($p['id_proveedor']) ?>"
                                    data-dias="<?= (int)$p['ind_dias_pago'] ?>"
                                    data-credito="<?= $cond_p['credito'] ? '1' : '0' ?>"
                                    data-max-cuotas="<?= (int)$cond_p['max_cuotas'] ?>">
                                <?= htmlspecialchars($p['nom_tercero']) ?> — <?= (int)$p['ind_dias_pago'] ?> días de pago
                            </option>
                        <?php endforeach; ?>
                    </select>
                    <span class="field-error" id="err-new-proveedor"></span>
                </div>
                </div>
                <div class="form-grid">
                    <div class="form-field">
                        <label class="form-label">Fecha de Emisión <span class="required">*</span></label>
                        <input type="hidden" id="new-fec-emision" name="txt_fec_emision" value="">
                        <button type="button" class="form-input dp-trigger" id="new-fec-emision-btn" data-target="new-fec-emision" data-max="<?= date('Y-m-d') ?>">
                            <span class="dp-trigger-texto vacio">Seleccione una fecha</span>
                            <i class="fas fa-calendar-alt"></i>
                        </button>
                        <span class="field-error" id="err-new-emision"></span>
                    </div>
                    <div class="form-field">
                        <label class="form-label">Fecha de Vencimiento</label>
                        <input type="text" id="new-fec-vencimiento" class="form-input" disabled placeholder="Seleccione un proveedor">
                        <p class="field-hint">Calculada automáticamente: emisión + días de pago del proveedor.</p>
                    </div>
                </div>
                <!-- CONDICIONES DE PAGO
                     La modalidad (contado / crédito) la define la orden de compra. La arma
                     actualizarModalidadPago() en cuentasxpagar.js. -->
                <div class="pago-modalidad" id="pago-modalidad" data-estado="pendiente">
                    <span class="pago-modalidad-icono"><i class="fas fa-hand-holding-dollar" id="pago-modalidad-icono"></i></span>
                    <div class="pago-modalidad-info">
                        <span class="pago-modalidad-titulo" id="pago-modalidad-titulo">Modalidad de pago</span>
                        <span class="pago-modalidad-detalle" id="pago-modalidad-detalle">Seleccione un proveedor para conocer la modalidad de pago.</span>
                    </div>
                    <span class="pago-modalidad-badge" id="pago-modalidad-badge" style="display:none"></span>
                </div>

                <div class="form-grid">
                    <div class="form-field">
                        <label class="form-label">Valor de la Factura <span class="required">*</span></label>
                        <!-- Siempre bloqueado (readonly): es el saldo por facturar de la orden de compra -->
                        <div class="valor-wrap">
                            <input type="number" id="new-val-factura" name="txt_val_factura" class="form-input bloqueado" placeholder="Seleccione la orden de compra" min="0" max="9999999999" step="1" readonly>
                            <i class="fas fa-lock valor-lock" id="valor-lock"></i>
                        </div>
                        <p class="field-hint" id="valor-hint"></p>
                        <span class="field-error" id="err-new-valor"></span>
                    </div>
                    <div class="form-field">
                        <label class="form-label">Número de Cuotas <span class="required">*</span></label>
                        <!-- A crédito: se elige entre 1 y el máximo pactado -->
                        <input type="number" id="new-num-cuotas" name="txt_num_cuotas" class="form-input" placeholder="Ej: 1" min="1" max="1" value="1" style="display:none">
                        <!-- De contado o sin datos todavía: valor fijo, no editable -->
                        <div class="cuotas-fijas" id="cuotas-fijas">
                            <span id="cuotas-fijas-texto">1 cuota</span>
                            <i class="fas fa-lock"></i>
                        </div>
                        <p class="field-hint" id="cuotas-hint"></p>
                        <span class="field-error" id="err-new-cuotas"></span>
                    </div>
                </div>
                <p class="config-hint" id="new-cuota-preview" style="display:none"></p>
            </form>
        </div>
        <div class="modal-footer">
            <button type="button" class="btn btn-secondary btn-cancel-new-modal">Cancelar</button>
            <button type="button" id="new-btn-save" class="btn btn-primary"><i class="fas fa-save"></i> Guardar</button>
        </div>
    </div>
</div>

<!-- MODAL: SELECCIONAR ORDEN DE COMPRA -->
<div id="modal-oc" class="modal-overlay hidden">
    <div class="modal-box">
        <div class="modal-header">
            <div>
                <h3>Seleccionar orden de compra</h3>
                <p>Órdenes aprobadas con saldo por facturar</p>
            </div>
            <button type="button" class="modal-close" id="close-oc-modal" aria-label="Cerrar"><i class="fas fa-times"></i></button>
        </div>
        <div class="modal-body">

            <!-- Filtros del selector -->
            <div class="oc-filter-bar">
                <div class="search-wrapper">
                    <span class="search-icon"><i class="fas fa-search"></i></span>
                    <input type="search" id="oc-search" class="search-input" autocomplete="off" placeholder="Buscar por número de orden o proveedor..." data-texto="busqueda">
                </div>
                <select id="oc-filtro-proveedor" class="form-input" aria-label="Filtrar por proveedor">
                    <option value="">Todos los proveedores</option>
                    <?php foreach ($proveedores_dp as $p): ?>
                        <option value="<?= htmlspecialchars($p['id_proveedor']) ?>">
                            <?= htmlspecialchars($p['nom_tercero']) ?>
                        </option>
                    <?php endforeach; ?>
                </select>
                <!-- (01-dic) «Limpiar» va en esta fila y se oculta con visibility (no display):
                     conserva su lugar y los filtros no saltan de línea -->
                <button type="button" id="btn-oc-clear" class="btn-clear-filter" style="visibility:hidden">
                    <i class="fas fa-times"></i> Limpiar
                </button>
            </div>
            <!-- (01-dic) Aviso del proveedor + cantidad de órdenes: una línea fija
                 (con o sin proveedor bloqueado), la ventana no cambia de alto -->
            <div class="oc-hint-row">
                <p class="field-hint oc-prov-hint" id="oc-prov-lock-hint"></p>
                <span class="filter-info" id="oc-count"></span>
            </div>

            <div class="oc-filter-bar oc-filter-bar-sec">
                <div class="oc-filter-field">
                    <label for="oc-fec-desde-btn">Emitidas desde</label>
                    <input type="hidden" id="oc-fec-desde" value="">
                    <button type="button" class="form-input dp-trigger" id="oc-fec-desde-btn" data-target="oc-fec-desde" data-formato="corto" data-placeholder="Cualquier fecha">
                        <span class="dp-trigger-texto vacio">Cualquier fecha</span>
                        <i class="fas fa-calendar-alt"></i>
                    </button>
                </div>
                <div class="oc-filter-field">
                    <label for="oc-fec-hasta-btn">Hasta</label>
                    <input type="hidden" id="oc-fec-hasta" value="">
                    <button type="button" class="form-input dp-trigger" id="oc-fec-hasta-btn" data-target="oc-fec-hasta" data-formato="corto" data-placeholder="Cualquier fecha">
                        <span class="dp-trigger-texto vacio">Cualquier fecha</span>
                        <i class="fas fa-calendar-alt"></i>
                    </button>
                </div>
                <div class="filter-toggle-group">
                    <button type="button" class="oc-toggle active" data-met="all">Todas</button>
                    <button type="button" class="oc-toggle" data-met="credito">Crédito</button>
                    <button type="button" class="oc-toggle" data-met="contado">Contado</button>
                </div>
            </div>

            <div id="oc-list" class="oc-list"></div>
        </div>
        <div class="modal-footer">
            <!-- (01-dic) Paginador de las órdenes (5 por página), el mismo de los detalles -->
            <div class="cxpn-emp-pag-slot" id="oc-pag-slot"></div>
            <!-- (01-dic) Los dos botones van juntos: «Usar esta orden» siempre a la derecha de «Cancelar» -->
            <div class="oc-footer-btns">
                <button type="button" class="btn btn-secondary" id="cancel-oc-modal">Cancelar</button>
                <button type="button" id="btn-confirm-oc" class="btn btn-primary" disabled="disabled">
                    <i class="fas fa-check"></i> Usar esta orden
                </button>
            </div>
        </div>
    </div>
</div>

<!-- MODAL: DETALLE DE FACTURA (con cuotas) -->
<div id="modal-detail" class="modal-overlay hidden">
    <div class="modal-box">
        <div class="modal-header">
            <div><h3 id="detail-title">Detalle de factura</h3><p id="detail-subtitle">Datos de la factura y sus cuotas</p></div>
            <button type="button" class="modal-close" id="close-detail-modal" aria-label="Cerrar"><i class="fas fa-times"></i></button>
        </div>
        <div class="modal-body">
            <div id="detail-content">
                <div class="empty-state"><i class="fas fa-spinner fa-spin"></i><p>Cargando...</p></div>
            </div>
        </div>
        <div class="modal-footer">
            <!-- (detalle-factura 01-dic) Paginador de las cuotas (6 por página), igual
                 que el de los empleados de la nómina: lo pinta cuentasxpagar.js. -->
            <div class="cxpn-emp-pag-slot" id="cuotas-pag-slot"></div>
            <button type="button" class="btn btn-secondary" id="close-detail-btn">Cerrar</button>
        </div>
    </div>
</div>

<!-- MODAL: DETALLE DE UNA NÓMINA POR PAGAR (cxp-nomina 30-nov)
     Lo llena cuentasxpagar.js (openNominaDetail): datos del envío, dónde va
     en el flujo (cronograma, archivo plano) y la lista de empleados. -->
<div id="modal-cxpn-detail" class="modal-overlay hidden">
    <div class="modal-box modal-box-lg">
        <div class="modal-header">
            <div><h3 id="cxpn-detail-title">Nómina por pagar</h3><p id="cxpn-detail-subtitle">Empleados y valores que envió Gestión Humana</p></div>
            <button type="button" class="modal-close" id="close-cxpn-detail" aria-label="Cerrar"><i class="fas fa-times"></i></button>
        </div>
        <div class="modal-body">
            <div id="cxpn-detail-content"></div>
            <h4 class="detail-subheading"><i class="fas fa-users"></i> <span id="cxpn-detail-emp-titulo">Empleados</span></h4>
            <div id="cxpn-detail-empleados" class="cxp-lista-fija">
                <div class="empty-state"><i class="fas fa-spinner fa-spin"></i><p>Cargando...</p></div>
            </div>
        </div>
        <div class="modal-footer">
            <!-- Paginador de los empleados (6 por página): lo pinta cuentasxpagar.js.
                 Va en el pie para que siempre se vea sin tener que desplazarse. -->
            <div class="cxpn-emp-pag-slot" id="cxpn-emp-pag-slot"></div>
            <button type="button" class="btn btn-secondary" id="close-cxpn-detail-btn">Cerrar</button>
            <button type="button" class="btn btn-danger" id="cxpn-btn-devolver" hidden><i class="fas fa-rotate-left"></i> Devolver a Gestión Humana</button>
        </div>
    </div>
</div>

<!-- MODAL: DEVOLVER UNA NÓMINA A GESTIÓN HUMANA (después del detalle: queda encima) -->
<div id="modal-cxpn-devolver" class="modal-overlay hidden">
    <div class="modal-box modal-box-sm">
        <div class="modal-header">
            <div>
                <h3>Devolver a Gestión Humana</h3>
                <p id="cxpn-devolver-subtitulo"></p>
            </div>
            <button type="button" class="modal-close btn-close-cxpn-devolver" aria-label="Cerrar"><i class="fas fa-times"></i></button>
        </div>
        <div class="modal-body">
            <form id="cxpn-devolver-form" novalidate>
                <input type="hidden" name="btn_devolver_cxp_nomina" value="1">
                <input type="hidden" name="hid_id_cxp_nomina" id="cxpn-devolver-id" value="">
                <p class="config-hint">
                    <i class="fas fa-info-circle"></i>
                    <span>La nómina sale de Tesorería y los empleados vuelven a quedar pendientes en Liquidar Nómina, para que Gestión Humana corrija y la envíe otra vez.</span>
                </p>
                <div class="form-field">
                    <label class="form-label" for="cxpn-devolver-motivo">Motivo de la devolución <span class="required">*</span></label>
                    <textarea id="cxpn-devolver-motivo" name="txt_obs_devolucion" class="form-input" minlength="5" maxlength="200" rows="3" data-texto="texto" data-error="err-dev-motivo"
                              placeholder="Ej: La cuenta de Luis Gómez no existe en el banco; verificarla antes de reenviar"></textarea>
                    <span class="field-hint">Lo verá Gestión Humana. Entre 5 y 200 caracteres.</span>
                    <span class="field-error" id="err-dev-motivo"></span>
                </div>
            </form>
        </div>
        <div class="modal-footer">
            <button type="button" class="btn btn-secondary btn-close-cxpn-devolver">Cancelar</button>
            <button type="button" class="btn btn-danger" id="cxpn-devolver-ok"><i class="fas fa-rotate-left"></i> Devolver</button>
        </div>
    </div>
</div>

<!-- CALENDARIO FLOTANTE PARA ELEGIR FECHAS (mismo estilo que Cronograma de Pagos;
     aquí se puede elegir cualquier fecha — lo arma cuentasxpagar.js) -->
<div id="dp-pop" class="dp-pop hidden" role="dialog" aria-label="Seleccionar fecha">
    <div class="dp-head">
        <div class="dp-nav-grupo">
            <button type="button" class="dp-nav" id="dp-prev-anio" aria-label="Año anterior" title="Año anterior"><i class="fas fa-angles-left"></i></button>
            <button type="button" class="dp-nav" id="dp-prev" aria-label="Mes anterior" title="Mes anterior"><i class="fas fa-chevron-left"></i></button>
        </div>
        <strong id="dp-titulo"></strong>
        <div class="dp-nav-grupo">
            <button type="button" class="dp-nav" id="dp-next" aria-label="Mes siguiente" title="Mes siguiente"><i class="fas fa-chevron-right"></i></button>
            <button type="button" class="dp-nav" id="dp-next-anio" aria-label="Año siguiente" title="Año siguiente"><i class="fas fa-angles-right"></i></button>
        </div>
    </div>
    <div class="dp-semana">
        <span>Dom</span><span>Lun</span><span>Mar</span><span>Mié</span><span>Jue</span><span>Vie</span><span>Sáb</span>
    </div>
    <div class="dp-grid" id="dp-grid"></div>
    <div class="dp-acciones">
        <button type="button" class="dp-accion" id="dp-hoy">Hoy</button>
        <button type="button" class="dp-accion secundaria" id="dp-borrar">Borrar</button>
    </div>
</div>

<!-- TOAST -->
<div id="toast" class="tcx-toast hidden" role="status" aria-live="polite"><span id="toast-message"></span></div>

<!-- DATOS PARA EL JS -->
<script>
const ordenesData = <?= json_encode($ordenes) ?>;
const facturasData = <?= json_encode(array_values($facturas), JSON_HEX_TAG | JSON_HEX_APOS | JSON_HEX_QUOT | JSON_HEX_AMP) ?>;
const cxpNominaData = <?= json_encode(array_values($cxp_nomina), JSON_HEX_TAG | JSON_HEX_APOS | JSON_HEX_QUOT | JSON_HEX_AMP) ?>;
</script>

<?php
$moduleContent = ob_get_clean();
echo $moduleContent;
?>
