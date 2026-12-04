<?php
// ============================================================
// ACCESO: SOLO EL LÍDER DEL ÁREA DE TESORERÍA
// ============================================================
// Lo usan Archivo plano, Historial de pagos y Bancos por proveedor.
//
// Igual que en Gestión Humana (bandeja de solicitudes de personal): el líder
// es el responsable (tab_areas.id_responsable) del área que dirige el módulo
// de Tesorería (tab_area_modulo); los administradores también entran. Lo
// resuelve fun_es_lider_tesoreria (fun_inserts_tescxp.sql), que usa
// fun_es_jefe_modulo de fun_generales.sql.
//
// Uso, justo después de require_once('prepare_tescxp.php'):
//
//     require_once(__DIR__ . '/acceso_tesoreria.php');
//     if (!tescxp_exigir_lider_tesoreria($es_lider_tesoreria ?? null, 'mod-xxx', 'Título', 'Descripción', 'Mensaje')) {
//         return;
//     }
//
// Si el usuario NO es líder:
//   - Una petición POST (guardar, descargar, importar...) responde
//     "No autorizado" y termina.
//   - La pantalla solo muestra "No tienes acceso a este menú", sin cargar la
//     lista ni su JavaScript.
// ============================================================

if (!defined('INCLUDE_MENU_PRINCIPAL')) {
    http_response_code(403);
    exit('Acceso no permitido.');
}

// Si la verificación no se pudo hacer (por ejemplo, falta ejecutar
// fun_inserts_tescxp.sql en la base de datos), aquí queda el motivo para
// mostrarlo en pantalla en vez de un simple "sin acceso".
$GLOBALS['tescxp_error_acceso'] = '';

/** ¿El usuario conectado es administrador? (mismo criterio que src/areas.php) */
function tescxp_es_admin_sesion(): bool {
    return in_array($_SESSION['ind_admin'] ?? false, [true, 't', 'T', 'true', 'TRUE', 1, '1'], true);
}

/** ¿El usuario conectado es el líder de Tesorería (o administrador)? */
function tescxp_es_lider_tesoreria($stmt): bool {
    // El administrador siempre entra, como en el resto del ERP, aunque la
    // consulta de la base de datos falle.
    if (tescxp_es_admin_sesion()) {
        return true;
    }
    if (!($stmt instanceof PDOStatement)) {
        $GLOBALS['tescxp_error_acceso'] = 'Falta la consulta $es_lider_tesoreria en prepare_tescxp.php.';
        error_log('[TESCXP] ' . $GLOBALS['tescxp_error_acceso']);
        return false;
    }
    try {
        $stmt->execute([':wid_usuario' => (string)($_SESSION['id_usuario'] ?? '')]);
        $valor = $stmt->fetchColumn();
        // CUIDADO con (bool): PostgreSQL puede entregar un booleano como texto
        // 't'/'f', y en PHP (bool)'f' es VERDADERO (dejaría entrar a todos).
        // Por eso se compara contra los valores exactos que significan "sí":
        //   - la consulta es "SELECT 1 WHERE ..." -> '1'/1 si es líder, false si no;
        //   - si algún día la cambian por "SELECT fun_es_lider_tesoreria(...)",
        //     llegará 't'/'f' o true/false, y también se interpreta bien.
        return in_array($valor, [1, '1', true, 't', 'T', 'true', 'TRUE'], true);
    } catch (Throwable $e) {
        // Casi siempre: la base de datos no tiene fun_es_lider_tesoreria
        // (falta ejecutar fun_inserts_tescxp.sql) o fun_es_jefe_modulo
        // (falta fun_generales.sql). No se deja entrar, pero se dice por qué.
        // El detalle técnico va solo al log (guía de la librería común, paso 2).
        $GLOBALS['tescxp_error_acceso'] = 'No se pudo verificar el acceso en la base de datos. '
            . 'Revise que se hayan ejecutado fun_generales.sql y fun_inserts_tescxp.sql.';
        error_log('[TESCXP] líder de Tesorería: ' . $e->getMessage());
        return false;
    }
}

/**
 * Deja seguir solo al líder de Tesorería. Devuelve TRUE si puede seguir;
 * si no, responde o pinta el aviso y devuelve FALSE (la página debe hacer
 * return).
 */
function tescxp_exigir_lider_tesoreria($stmt, string $id_modulo, string $titulo, string $descripcion, string $mensaje): bool {
    global $page_extra_js;

    if (tescxp_es_lider_tesoreria($stmt)) {
        return true;
    }

    // Cualquier acción se rechaza, aunque alguien la envíe a mano
    if (($_SERVER['REQUEST_METHOD'] ?? 'GET') === 'POST') {
        while (ob_get_level() > 0) {
            ob_end_clean();
        }
        http_response_code(403);
        header('Content-Type: application/json; charset=UTF-8');
        $msg = $GLOBALS['tescxp_error_acceso'] !== ''
            ? $GLOBALS['tescxp_error_acceso']
            : 'No autorizado: solo el líder de Tesorería tiene acceso a este menú.';
        echo json_encode(['success' => false, 'message' => $msg, 'errors' => []]);
        exit;
    }

    // En la pantalla solo se muestra el aviso (sin la lista ni su JS)
    $page_extra_js = [];
    $h = fn($t) => htmlspecialchars($t, ENT_QUOTES, 'UTF-8');
    ?>
    <div id="<?= $h($id_modulo) ?>" class="app-view active tcx-pantalla is-listo">
        <div class="module-header">
            <div class="module-header-text">
                <h1><?= $h($titulo) ?></h1>
                <p><?= $h($descripcion) ?></p>
            </div>
        </div>
        <?php if ($GLOBALS['tescxp_error_acceso'] !== ''): ?>
        <!-- La verificación falló (no es que el usuario no tenga permiso) -->
        <div class="sin-acceso">
            <i class="fas fa-triangle-exclamation"></i>
            <p>No se pudo verificar tu acceso</p>
            <span><?= $h($GLOBALS['tescxp_error_acceso']) ?></span>
        </div>
        <?php else: ?>
        <div class="sin-acceso">
            <i class="fas fa-user-lock"></i>
            <p>No tienes acceso a este menú</p>
            <span><?= $h($mensaje) ?></span>
        </div>
        <?php endif; ?>
    </div>
    <?php
    return false;
}
