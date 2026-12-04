<?php
// ========== PERSONALIZAR PÁGINA ==========
$pageTitle        = 'ERP ADSO — Tesorería';
$activeModule     = 'tescxp';
$page_title       = "ADSOERP | Bancos por Proveedor";
$page_description = "Gestión de cuentas bancarias de proveedores para el pago de facturas";
$page_icon        = "bi-bank2";
$page_extra_css   = ['modules/tescxp/css/tcx_pantalla.css', 'modules/tescxp/css/tcx_modales.css', 'modules/tescxp/css/ctas_proveedores.css'];
$page_extra_js    = ['modules/tescxp/js/ctas_proveedores.js'];
$page_erp_ui      = ['modales', 'indicadores', 'filtros', 'paginador', 'lista_fija', 'movil', 'botones', 'orden'];   // GUIA_PANTALLAS_ERP §2
$show_welcome     = false;
// ==========================================

if (!defined('INCLUDE_MENU_PRINCIPAL')) {
    header("Location: menu_principal.php");
    exit();
}

require_once('prepare_tescxp.php');

// ============================================================
// SEGURIDAD: solo el líder del área de Tesorería entra a este menú
// ============================================================
// Así nadie más puede crear ni cambiar la cuenta a la que se le paga a un
// proveedor. La regla está en acceso_tesoreria.php (la misma de Archivo plano
// e Historial de pagos).
require_once(__DIR__ . '/acceso_tesoreria.php');
if (!tescxp_exigir_lider_tesoreria($es_lider_tesoreria ?? null, 'mod-bancoxprov',
        'Bancos por proveedor',
        'Cuentas bancarias registradas para el pago de facturas a proveedores',
        'Solo el líder del área de Tesorería puede registrar o cambiar las cuentas bancarias de los proveedores.')) {
    return;
}

// ============================================================
// CARGAR SELECTS (siempre se cargan para la vista inicial)
// ============================================================
$list_bancos->execute();
$bancos = $list_bancos->fetchAll(PDO::FETCH_ASSOC);

$list_proveedores_select->execute();
$proveedores_select = $list_proveedores_select->fetchAll(PDO::FETCH_ASSOC);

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
        'hid_edit_id_proveedor'  => ['numero', 'err-hid-cuenta', 'Cuenta no válida.'],
        'hid_edit_cta_proveedor' => ['numero', 'err-hid-cuenta', 'Cuenta no válida.'],
        'hid_del_id_proveedor'   => ['numero', 'err-hid-cuenta', 'Cuenta no válida.'],
        'hid_del_cta_proveedor'  => ['numero', 'err-hid-cuenta', 'Cuenta no válida.'],
    ]);
    if ($err_formato) {
        http_response_code(422);
        $respuesta['message'] = reset($err_formato);
        echo json_encode($respuesta);
        exit;
    }
    // b) Campos del formulario: el error sale debajo de cada campo.
    $err_formato = erp_errores_formato([
        'sel_id_proveedor'  => ['numero', 'err-new-proveedor', 'Seleccione un proveedor válido.'],
        'sel_id_banco'      => ['sigla', 'err-new-banco', 'Seleccione un banco válido.'],
        'sel_edit_id_banco' => ['sigla', 'err-edit-banco', 'Seleccione un banco válido.'],
        'txt_cta_proveedor' => ['numero', 'err-new-cta', 'El número de cuenta solo admite números.'],
        'txt_banco_id'      => ['sigla', 'err-banco-id', 'El código solo admite letras, números y los signos . - &'],
        'txt_banco_nombre'  => ['nombre', 'err-banco-nombre', erp_msg_lista_blanca('El nombre del banco', 'nombre')],
    ]);
    if ($err_formato) {
        http_response_code(422);
        $respuesta['errors'] = $err_formato;
        echo json_encode($respuesta);
        exit;
    }

    try {
        // ---------- NUEVO BANCO RÁPIDO (modal dentro de "Nueva Cuenta") ----------
        // Crea el banco sin recargar la página y devuelve sus datos para que
        // el JS lo agregue a los selects y lo deje seleccionado.
        if (isset($_POST['btn_nuevo_banco'])) {
            $id_banco  = trim($_POST['txt_banco_id']     ?? '');
            $nom_banco = trim($_POST['txt_banco_nombre'] ?? '');

            $errores = [];

            if (mb_strlen($id_banco) < 6 || mb_strlen($id_banco) > 10) {
                $errores['err-banco-id'] = 'El código debe tener entre 6 y 10 caracteres.';
            }
            if (mb_strlen($nom_banco) < 4 || mb_strlen($nom_banco) > 50) {
                $errores['err-banco-nombre'] = 'El nombre debe tener entre 4 y 50 caracteres.';
            }

            if (!empty($errores)) {
                $respuesta['errors'] = $errores;
                echo json_encode($respuesta);
                exit;
            }

            // Se crea siempre ACTIVO: un banco inactivo no serviría para la cuenta.
            $ins_banco->execute([
                ':wid_banco'   => $id_banco,
                ':wnom_banco'  => $nom_banco,
                ':wind_estado' => 'true',
            ]);

            $respuesta['success'] = true;
            $respuesta['message'] = 'Banco registrado correctamente.';
            $respuesta['banco']   = ['id_banco' => $id_banco, 'nom_banco' => $nom_banco];
            echo json_encode($respuesta);
            exit;
        }

        // ---------- NUEVA CUENTA ----------
        if (isset($_POST['btn_nuevo'])) {
            $id_proveedor   = trim($_POST['sel_id_proveedor']    ?? '');
            $cta_proveedor  = trim($_POST['txt_cta_proveedor']   ?? '');
            $id_banco       = trim($_POST['sel_id_banco']        ?? '');
            $ind_tipocuenta = ($_POST['sel_tipocuenta']          ?? 'false') === 'true';

            $errores = [];

            if (empty($id_proveedor)) {
                $errores['err-new-proveedor'] = 'Seleccione un proveedor.';
            }
            if (!preg_match('/^[0-9]{10,16}$/', $cta_proveedor)) {
                $errores['err-new-cta'] = 'El número de cuenta debe tener entre 10 y 16 dígitos numéricos.';
            }
            if (empty($id_banco)) {
                $errores['err-new-banco'] = 'Seleccione un banco.';
            }

            if (!empty($errores)) {
                $respuesta['errors'] = $errores;
                echo json_encode($respuesta);
                exit;
            }

            $ins_bancoxprov->execute([
                ':wid_proveedor'   => $id_proveedor,
                ':wcta_proveedor'  => $cta_proveedor,
                ':wid_banco'       => $id_banco,
                ':wind_tipocuenta' => $ind_tipocuenta ? 'true' : 'false',
            ]);

            $respuesta['success'] = true;
            $respuesta['message'] = 'Cuenta bancaria del proveedor registrada correctamente.';
            echo json_encode($respuesta);
            exit;
        }

        // ---------- EDITAR CUENTA ----------
        if (isset($_POST['btn_editar'])) {
            $id_proveedor   = trim($_POST['hid_edit_id_proveedor']  ?? '');
            $cta_proveedor  = trim($_POST['hid_edit_cta_proveedor'] ?? '');
            $id_banco       = trim($_POST['sel_edit_id_banco']      ?? '');
            $ind_tipocuenta = ($_POST['sel_edit_tipocuenta']        ?? 'false') === 'true';

            $errores = [];

            if (empty($id_proveedor) || empty($cta_proveedor)) {
                $errores['err-edit-banco'] = 'Cuenta no válida.';
            }
            if (empty($id_banco)) {
                $errores['err-edit-banco'] = 'Seleccione un banco.';
            }

            if (!empty($errores)) {
                $respuesta['errors'] = $errores;
                echo json_encode($respuesta);
                exit;
            }

            $upd_bancoxprov->execute([
                ':wid_proveedor'   => $id_proveedor,
                ':wcta_proveedor'  => $cta_proveedor,
                ':wid_banco'       => $id_banco,
                ':wind_tipocuenta' => $ind_tipocuenta ? 'true' : 'false',
            ]);

            $respuesta['success'] = true;
            $respuesta['message'] = 'Cuenta bancaria del proveedor actualizada correctamente.';
            echo json_encode($respuesta);
            exit;
        }

        // ---------- ELIMINAR CUENTA ----------
        if (isset($_POST['btn_eliminar'])) {
            $id_proveedor  = trim($_POST['hid_del_id_proveedor']  ?? '');
            $cta_proveedor = trim($_POST['hid_del_cta_proveedor'] ?? '');

            if (empty($id_proveedor) || empty($cta_proveedor)) {
                throw new Exception('Cuenta no válida.');
            }

            $del_bancoxprov->execute([
                ':wid_proveedor'  => $id_proveedor,
                ':wcta_proveedor' => $cta_proveedor,
            ]);

            $respuesta['success'] = true;
            $respuesta['message'] = 'Cuenta bancaria del proveedor eliminada correctamente.';
            echo json_encode($respuesta);
            exit;
        }

        // Si no se reconoce ninguna acción
        $respuesta['message'] = 'Acción no válida.';
        echo json_encode($respuesta);
        exit;

    } catch (Exception $e) {
        $mensaje = erp_limpiar_error_pg($e);   // librería común: mensaje claro, detalle técnico al log

        // Banco rápido con código repetido: se muestra debajo del campo Código
        if (isset($_POST['btn_nuevo_banco']) &&
            (stripos($mensaje, 'ya existe') !== false ||
             $e->getCode() === '23505')) {
            $respuesta['errors'] = ['err-banco-id' => 'Ya existe un banco registrado con ese código.'];
            echo json_encode($respuesta);
            exit;
        }

        // Cuenta repetida para el mismo proveedor: se muestra debajo del número
        if (isset($_POST['btn_nuevo']) && stripos($mensaje, 'ya está registrada') !== false) {
            $respuesta['errors'] = ['err-new-cta' => $mensaje];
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
$list_bancoxprov->execute();
$bancoxprov = $list_bancoxprov->fetchAll(PDO::FETCH_ASSOC);

// ============================================================
// INICIO DEL HTML
// ============================================================
ob_start();
?>

<div id="mod-bancoxprov" class="app-view active tcx-pantalla" data-lista-fija>

    <!-- ENCABEZADO -->
    <div class="module-header">
        <div class="module-header-text">
            <h1>Bancos por proveedor</h1>
            <p>Cuentas bancarias registradas para el pago de facturas a proveedores</p>
        </div>
        <div class="module-header-acciones">
            <button type="button" id="btn-add-cuenta" class="btn btn-primary"><i class="fas fa-plus"></i> Nueva cuenta</button>
        </div>
    </div>

    <!-- Indicadores: los calcula ctas_proveedores.js sobre todas las cuentas -->
    <div class="stats-grid">
        <div class="stat-card" style="--i:0">
            <div class="stat-icon blue"><i class="fas fa-university"></i></div>
            <div class="stat-info">
                <div class="stat-label">Total cuentas</div>
                <div class="stat-value" id="stat-total">0</div>
                <div class="stat-hint">Registradas</div>
            </div>
        </div>
        <div class="stat-card" style="--i:1">
            <div class="stat-icon green"><i class="fas fa-money-check-alt"></i></div>
            <div class="stat-info">
                <div class="stat-label">Corrientes</div>
                <div class="stat-value" id="stat-corrientes">0</div>
                <div class="stat-hint">Cuentas corrientes</div>
            </div>
        </div>
        <div class="stat-card" style="--i:2">
            <div class="stat-icon amber"><i class="fas fa-piggy-bank"></i></div>
            <div class="stat-info">
                <div class="stat-label">Ahorros</div>
                <div class="stat-value" id="stat-ahorros">0</div>
                <div class="stat-hint">Cuentas de ahorros</div>
            </div>
        </div>
        <div class="stat-card" style="--i:3">
            <div class="stat-icon rose"><i class="fas fa-handshake"></i></div>
            <div class="stat-info">
                <div class="stat-label">Proveedores con cuenta</div>
                <div class="stat-value" id="stat-proveedores">0</div>
                <div class="stat-hint">Se les puede pagar por archivo plano</div>
            </div>
        </div>
    </div>

    <!-- Filtros (componente "filtros": píldoras con conteo) -->
    <div class="filter-bar">
        <div class="filter-row">
            <div class="search-wrapper">
                <span class="search-icon"><i class="fas fa-search"></i></span>
                <input type="search" id="cuenta-search" class="search-input" maxlength="60" autocomplete="off" placeholder="Buscar por proveedor, cuenta o banco..." data-texto="busqueda">
            </div>
            <select id="cuenta-banco-filter" class="filter-select" aria-label="Filtrar por banco">
                <option value="">Todos los bancos</option>
            </select>
            <div class="filter-toggle-group" role="group" aria-label="Tipo de cuenta" data-para="cuenta-filtro-tipo">
                <button type="button" class="filter-toggle active" data-valor="all" aria-pressed="true">Todas <span class="count" id="cta-cnt-all"></span></button>
                <button type="button" class="filter-toggle" data-valor="corriente" aria-pressed="false">Corrientes <span class="count" id="cta-cnt-corriente"></span></button>
                <button type="button" class="filter-toggle" data-valor="ahorros" aria-pressed="false">Ahorros <span class="count" id="cta-cnt-ahorros"></span></button>
            </div>
            <input type="hidden" id="cuenta-filtro-tipo" value="all">
            <button type="button" id="btn-clear-filters" class="btn-clear-filter" hidden><i class="fas fa-eraser"></i> Limpiar</button>
        </div>
        <div class="filter-info" id="cuentas-count" aria-live="polite">0 resultados</div>
    </div>

    <!-- Lista: la pinta ctas_proveedores.js; el paginador agrega su pie -->
    <div class="table-container" data-lista>
        <div data-lista-scroll>
            <table id="cuentas-table" class="data-table" data-erp-movil data-erp-movil-titulo="1">
                <thead>
                    <tr>
                        <th>Proveedor</th>
                        <th>Banco</th>
                        <th>Número de cuenta</th>
                        <th>Tipo</th>
                        <th class="col-acciones">Acciones</th>
                    </tr>
                </thead>
                <tbody id="cuentas-tbody"></tbody>
            </table>
        </div>
    </div>
</div>

<!-- MODAL: NUEVA CUENTA -->
<div id="modal-new-cuenta" class="modal-overlay hidden">
    <div class="modal-box">
        <div class="modal-header">
            <div>
                <h3>Nueva Cuenta de Proveedor</h3>
                <p>Registre la cuenta bancaria de un proveedor</p>
            </div>
            <button type="button" class="modal-close btn-close-new-modal" aria-label="Cerrar"><i class="fas fa-times"></i></button>
        </div>
        <div class="modal-body">
            <form id="new-cuenta-form" novalidate>
                <input type="hidden" name="btn_nuevo" value="1">
                <div class="form-field">
                    <label class="form-label">Proveedor <span class="required">*</span></label>
                    <select id="new-id-proveedor" name="sel_id_proveedor" class="form-input">
                        <option value="">Seleccione...</option>
                        <?php foreach ($proveedores_select as $p): ?>
                            <option value="<?= htmlspecialchars($p['id_proveedor']) ?>">
                                <?= htmlspecialchars($p['nom_tercero']) ?> — <?= htmlspecialchars($p['id_proveedor']) ?>
                            </option>
                        <?php endforeach; ?>
                    </select>
                    <span class="field-error" id="err-new-proveedor"></span>
                </div>
                <div class="form-field">
                    <div class="label-row">
                        <label class="form-label" for="new-id-banco">Banco <span class="required">*</span></label>
                        <button type="button" class="btn-link-inline" id="btn-open-banco-rapido">
                            <i class="fas fa-plus"></i> Nuevo banco
                        </button>
                    </div>
                    <select id="new-id-banco" name="sel_id_banco" class="form-input">
                        <option value=""><?= empty($bancos) ? 'No hay bancos registrados' : 'Seleccione...' ?></option>
                        <?php foreach ($bancos as $b): ?>
                            <option value="<?= htmlspecialchars($b['id_banco']) ?>"><?= htmlspecialchars($b['nom_banco']) ?></option>
                        <?php endforeach; ?>
                    </select>
                    <div id="new-banco-empty" class="empty-hint <?= empty($bancos) ? '' : 'hidden' ?>">
                        <i class="fas fa-info-circle"></i>
                        <span>Aún no hay bancos registrados.</span>
                        <button type="button" class="btn-link-inline" id="btn-empty-crear-banco">Crear banco aquí</button>
                    </div>
                    <span class="field-error" id="err-new-banco"></span>
                </div>
                <div class="form-field">
                    <label class="form-label">Número de Cuenta <span class="required">*</span></label>
                    <input type="text" id="new-cta-proveedor" name="txt_cta_proveedor" class="form-input" placeholder="Ej: 1234567890" minlength="10" maxlength="16" data-texto="numero" data-error="err-new-cta" inputmode="numeric">
                    <span class="field-error" id="err-new-cta"></span>
                </div>
                <div class="form-field">
                    <label class="form-label">Tipo de Cuenta</label>
                    <select id="new-tipocuenta" name="sel_tipocuenta" class="form-input">
                        <option value="false">Ahorros</option>
                        <option value="true">Corriente</option>
                    </select>
                </div>
            </form>
        </div>
        <div class="modal-footer">
            <button type="button" class="btn btn-secondary btn-cancel-new-modal">Cancelar</button>
            <button type="button" id="new-btn-save" class="btn btn-primary"><i class="fas fa-save"></i> Guardar</button>
        </div>
    </div>
</div>

<!-- MODAL ANIDADO: CREAR BANCO SIN SALIR DE "NUEVA CUENTA" -->
<div id="modal-banco-rapido" class="modal-overlay modal-nested hidden">
    <div class="modal-box modal-box-sm">
        <div class="modal-header">
            <div>
                <h3>Nuevo Banco</h3>
                <p>Se agregará a la lista sin salir de la cuenta</p>
            </div>
            <button type="button" class="modal-close btn-close-banco-modal" aria-label="Cerrar"><i class="fas fa-times"></i></button>
        </div>
        <div class="modal-body">
            <form id="banco-rapido-form" novalidate>
                <input type="hidden" name="btn_nuevo_banco" value="1">
                <div class="form-field">
                    <label class="form-label" for="banco-rapido-id">Código del Banco <span class="required">*</span></label>
                    <input type="text" id="banco-rapido-id" name="txt_banco_id" class="form-input" placeholder="Ej: 0001234" minlength="6" maxlength="10" data-texto="sigla" data-error="err-banco-id">
                    <span class="field-error" id="err-banco-id"></span>
                </div>
                <div class="form-field">
                    <label class="form-label" for="banco-rapido-nombre">Nombre del Banco <span class="required">*</span></label>
                    <input type="text" id="banco-rapido-nombre" name="txt_banco_nombre" class="form-input" placeholder="Ej: Bancolombia" minlength="4" maxlength="50" data-texto="nombre" data-error="err-banco-nombre">
                    <span class="field-error" id="err-banco-nombre"></span>
                    <p class="field-hint">El banco se crea en estado Activo y queda seleccionado en la cuenta.</p>
                </div>
            </form>
        </div>
        <div class="modal-footer">
            <button type="button" class="btn btn-secondary btn-cancel-banco-modal">Cancelar</button>
            <button type="button" id="banco-rapido-save" class="btn btn-primary"><i class="fas fa-save"></i> Guardar</button>
        </div>
    </div>
</div>

<!-- MODAL: EDITAR CUENTA -->
<div id="modal-edit-cuenta" class="modal-overlay hidden">
    <div class="modal-box">
        <div class="modal-header">
            <div>
                <h3>Editar Cuenta de Proveedor</h3>
                <p>Modifique el banco o el tipo de cuenta</p>
            </div>
            <button type="button" class="modal-close btn-close-edit-modal" aria-label="Cerrar"><i class="fas fa-times"></i></button>
        </div>
        <div class="modal-body">
            <form id="edit-cuenta-form" novalidate>
                <input type="hidden" name="btn_editar" value="1">
                <input type="hidden" name="hid_edit_id_proveedor" id="edit-id-proveedor-hid" value="">
                <input type="hidden" name="hid_edit_cta_proveedor" id="edit-cta-proveedor-hid" value="">
                <div class="form-field">
                    <label class="form-label">Proveedor</label>
                    <input type="text" id="edit-proveedor-display" class="form-input" disabled>
                </div>
                <div class="form-field">
                    <label class="form-label">Número de Cuenta</label>
                    <input type="text" id="edit-cta-proveedor-display" class="form-input" disabled>
                </div>
                <div class="form-field">
                    <label class="form-label">Banco <span class="required">*</span></label>
                    <select id="edit-id-banco" name="sel_edit_id_banco" class="form-input">
                        <option value="">Seleccione...</option>
                        <?php foreach ($bancos as $b): ?>
                            <option value="<?= htmlspecialchars($b['id_banco']) ?>"><?= htmlspecialchars($b['nom_banco']) ?></option>
                        <?php endforeach; ?>
                    </select>
                    <span class="field-error" id="err-edit-banco"></span>
                </div>
                <div class="form-field">
                    <label class="form-label">Tipo de Cuenta</label>
                    <select id="edit-tipocuenta" name="sel_edit_tipocuenta" class="form-input">
                        <option value="false">Ahorros</option>
                        <option value="true">Corriente</option>
                    </select>
                </div>
            </form>
        </div>
        <div class="modal-footer">
            <button type="button" class="btn btn-secondary btn-cancel-edit-modal">Cancelar</button>
            <button type="button" id="edit-btn-save" class="btn btn-primary"><i class="fas fa-save"></i> Guardar</button>
        </div>
    </div>
</div>

<!-- MODAL: CONFIRMAR ELIMINACIÓN (después de los formularios: queda encima) -->
<div id="modal-confirm-eliminar" class="modal-overlay hidden">
    <div class="modal-box confirm-box">
        <div class="confirm-icon"><i class="fas fa-exclamation-triangle"></i></div>
        <h4 id="confirm-eliminar-title"></h4>
        <p id="confirm-eliminar-body"></p>
        <div class="modal-footer">
            <button type="button" class="btn btn-secondary" id="confirm-eliminar-cancel-btn">Cancelar</button>
            <button type="button" class="btn btn-danger" id="confirm-eliminar-ok-btn">Eliminar</button>
        </div>
    </div>
</div>

<!-- TOAST -->
<div id="toast" class="tcx-toast hidden" role="status" aria-live="polite"><span id="toast-message"></span></div>

<!-- DATOS PARA EL JS -->
<script>
const ctasData = <?= json_encode(array_values($bancoxprov), JSON_HEX_TAG | JSON_HEX_APOS | JSON_HEX_QUOT | JSON_HEX_AMP) ?>;
</script>


<?php
$moduleContent = ob_get_clean();
echo $moduleContent;
?>
