<?php
// ========== PERSONALIZAR PÁGINA ==========
$pageTitle        = 'ERP ADSO — Tesorería';
$activeModule     = 'tescxp';
$page_title       = "ADSOERP | Archivo Plano";
$page_description = "Archivos planos de pago al banco: proveedores, nómina e inversiones";
$page_icon        = "bi-file-earmark-spreadsheet";
$page_extra_css   = ['modules/tescxp/css/tcx_pantalla.css', 'modules/tescxp/css/tcx_modales.css', 'modules/tescxp/css/archivo_plano.css'];
$page_extra_js    = ['modules/tescxp/js/archivo_plano.js'];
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
// Así nadie más puede armar ni descargar los archivos que se suben al banco. La regla está en acceso_tesoreria.php (la misma de Bancos por
// proveedor). Va antes de cualquier acción POST.
require_once(__DIR__ . '/acceso_tesoreria.php');
if (!tescxp_exigir_lider_tesoreria($es_lider_tesoreria ?? null, 'mod-archivo-plano',
        'Archivo plano',
        'Archivos de pago para el banco: proveedores y nómina (se arman aquí desde un cronograma) e inversiones (las envía Financiero).',
        'Solo el líder del área de Tesorería puede armar, descargar o anular los archivos de pago para el banco.')) {
    return;
}

// ============================================================
// MODELO (resumen)
// ============================================================
// - ENCABEZADO (tab_enc_archivo_plano): cuenta de ORIGEN de la empresa
//   (id_empresa, cta_empresa, y su id_banco e ind_tipocuenta), nom_empresa
//   (de tab_pmtros_grales) y fecha_aplicacion. Ya NO lleva cronograma: el
//   banco del archivo es el de la cuenta de origen. Es el MISMO encabezado
//   para todos los archivos (no hay tipo de pago ni columnas por origen): si
//   un archivo es de proveedores, nómina o inversiones se sabe por la tabla de
//   detalle que tiene sus líneas (tipo_archivo en $list_enc_archivo_plano).
// - DETALLE (tab_det_archivo_plano): una línea por cuota, con su
//   id_cronograma y una COPIA de los datos del beneficiario (tipo y número de
//   documento, nombre, banco, tipo de cuenta y cuenta).
// - Solo se usan cronogramas PENDIENTES. Cuando el banco responde todas las
//   cuotas de un cronograma, este queda cerrado aunque haya rechazos; las
//   cuotas rechazadas se reprograman en un cronograma nuevo.
// - ARCHIVOS DE NÓMINA (tipo_archivo = NOMINA): (cxp-nomina 30-nov) se
//   arman AQUÍ, igual que los de proveedores, desde un cronograma pendiente
//   que tenga una nómina programada (fun_crear_archivo_nomina). Gestión
//   Humana ya no envía archivos: envía una cuenta por pagar de nómina
//   (Cuentas por pagar → Nómina). Un archivo lleva una sola nómina; su detalle
//   está en tab_det_archivo_nomina (una línea por empleado). Mientras no se
//   descargue se puede ANULAR (fun_anular_archivo_nomina): la nómina vuelve
//   a quedar programada en su cronograma para generar otro.
// - ARCHIVOS DE INVERSIONES (tipo_archivo = INVERSION): los envía el área
//   Financiera (fun_enviar_inversiones_tesoreria). Su detalle está en
//   tab_det_archivo_inversion (una línea por cuota de inversión). Mientras no
//   se descarguen se pueden devolver a Financiero.
// - A los de nómina e inversiones, mientras no se descarguen, Tesorería les
//   puede cambiar nombre, cuenta de origen y fecha.


// ============================================================
// RESPUESTA JSON A PRUEBA DE SALIDA ESPURIA
// ============================================================
// Un warning o notice de PHP impreso antes del JSON hace que JSON.parse falle
// en el front. Todo el bloque POST corre dentro de un buffer: lo que se haya
// impreso de más se descarta y se devuelve en debug_salida_previa.
function responder_json(array $respuesta): void {
    $basura = '';
    while (ob_get_level() > 0) {
        $basura = ((string)ob_get_clean()) . $basura;
    }

    $basura = trim(strip_tags($basura));
    if ($basura !== '' && preg_match('/(fatal|error|warning|notice|deprecated|exception)/i', $basura)) {
        $respuesta['debug_salida_previa'] = substr($basura, 0, 800);
    }

    $json = json_encode($respuesta, JSON_UNESCAPED_UNICODE | JSON_INVALID_UTF8_SUBSTITUTE);
    if ($json === false) {
        $json = json_encode([
            'success' => false,
            'message' => 'No se pudo serializar la respuesta: ' . json_last_error_msg(),
            'errors'  => [],
        ]);
    }

    echo $json;
    exit;
}

// ============================================================
// DESCARGA DEL ARCHIVO PLANO: "FOTO" + BITÁCORA + CSV
// ============================================================
// 1. Arma el CSV completo en memoria (así ningún warning de PHP termina
//    metido entre las filas del archivo que se sube al banco). $escape se
//    pasa explícito porque PHP 8.4 marcó como deprecated no pasarlo.
// 2. Calcula la FOTO del archivo: cuántos pagos lleva y por cuánto suma.
// 3. La registra con fun_registrar_descarga_archivo: la primera descarga
//    guarda la foto en el encabezado y TODAS quedan en la bitácora
//    tab_descargas_archivo_plano (usuario, IP, fecha y hora). Si no se puede
//    registrar, el archivo NO se entrega.
// 4. Envía el CSV. La foto viaja en encabezados HTTP (X-Foto-*) para que el
//    JS la muestre: es lo que se compara con el resumen del portal del banco.
function entregar_archivo_plano(int $id_archivo_plano, string $nombre_archivo, array $filas, array $detalle, $stmt_registrar): void {
    $stmt_registrar = requerir_stmt($stmt_registrar, 'registrar_descarga_archivo');

    $mem = fopen('php://temp', 'w+');
    foreach ($filas as $fila) {
        fputcsv($mem, $fila, ';', '"', '\\');
    }
    rewind($mem);
    // BOM UTF-8: sin esto Excel en Windows muestra mal tildes y "ñ".
    $contenido = "\xEF\xBB\xBF" . stream_get_contents($mem);
    fclose($mem);

    // Foto: se calcula sobre los pagos guardados del archivo
    $cant_lineas = count($detalle);
    $val_total   = 0;
    foreach ($detalle as $d) {
        $val_total += (int)round((float)$d['val_a_pagar']);
    }

    $stmt_registrar->execute([
        ':wid_archivo_plano' => $id_archivo_plano,
        ':wcant_lineas'      => $cant_lineas,
        ':wval_total'        => $val_total,
        ':wip_conexion'      => (string)($_SERVER['REMOTE_ADDR'] ?? ''),
    ]);
    $reg = $stmt_registrar->fetch(PDO::FETCH_ASSOC);
    if (!$reg) {
        throw new Exception('No se pudo registrar la descarga del archivo plano.');
    }

    while (ob_get_level() > 0) {
        ob_end_clean();
    }

    header('Content-Type: text/csv; charset=UTF-8');
    header('Content-Disposition: attachment; filename="' . $nombre_archivo . '.csv"');
    header('Cache-Control: no-cache, must-revalidate');
    header('Pragma: public');
    // Foto de la PRIMERA descarga (la oficial) y datos de esta descarga
    header('X-Foto-Cant: '     . (int)$reg['cant_lineas_gen']);
    header('X-Foto-Total: '    . number_format((float)$reg['val_total_gen'], 0, '', ''));
    header('X-Foto-Descarga: ' . (int)$reg['num_descarga']);
    header('X-Foto-Coincide: ' . (es_verdadero($reg['ind_coincide']) ? '1' : '0'));

    echo $contenido;
    exit;
}

// Evita el "Call to a member function execute() on null" cuando una consulta
// preparada no existe en prepare_tescxp.php: lanza una excepción con el nombre.
function requerir_stmt($stmt, string $nombre): PDOStatement {
    if (!($stmt instanceof PDOStatement)) {
        throw new Exception('La consulta preparada $' . $nombre . ' no está definida en prepare_tescxp.php.');
    }
    return $stmt;
}

// PostgreSQL devuelve los booleanos vía PDO como 't' / 'f' (o true/false).
function es_verdadero($valor): bool {
    return in_array($valor, ['t', 'T', 'true', 'TRUE', '1', 1, true], true);
}

// Booleano listo para mandarlo a PostgreSQL por PDO
function pg_bool($valor): string {
    return es_verdadero($valor) ? 'true' : 'false';
}

// Excel convierte los números largos (cuentas, NIT, documentos) a notación
// científica (1,23457E+15) y les pierde dígitos. Escribirlos como ="123..."
// hace que Excel los trate como texto y los muestre completos.
function texto_excel($valor): string {
    $v = trim((string)$valor);
    return preg_match('/^\d+$/', $v) ? '="' . $v . '"' : $v;
}

function tipo_cuenta_txt($valor): string {
    return es_verdadero($valor) ? 'Corriente' : 'Ahorros';
}

// PROVEEDORES / NOMINA / INVERSION (lo calcula $list_enc_archivo_plano a
// partir de la tabla de detalle; el encabezado no lo guarda)
function tipo_archivo(array $a): string {
    return (string)($a['tipo_archivo'] ?? 'PROVEEDORES');
}

// Archivos que llegan de otro módulo (Nómina o Financiero)
function es_externo(array $a): bool {
    return in_array(tipo_archivo($a), ['NOMINA', 'INVERSION'], true);
}

// Módulo que envió el archivo (para "Devolver a ...")
function modulo_origen(array $a): string {
    return ['NOMINA' => 'Nómina', 'INVERSION' => 'Financiero'][tipo_archivo($a)] ?? 'Tesorería';
}

// "Nómina 2026-11 · periodo 1" o "Inversiones · 2 inversores · vencen hasta 15/11/2026"
function descripcion_origen(array $a): string {
    if (tipo_archivo($a) === 'NOMINA') {
        return 'Nómina ' . (int)$a['ano_nomina'] . '-' . str_pad((string)(int)$a['mes_nomina'], 2, '0', STR_PAD_LEFT)
             . ' · periodo ' . (int)$a['val_periodo']
             . (!empty($a['nom_cronograma']) ? ' · cronograma ' . $a['nom_cronograma'] : '');
    }
    if (tipo_archivo($a) === 'INVERSION') {
        $n = (int)($a['cant_inversores'] ?? 0);
        $txt = 'Inversiones · ' . $n . ' inversor' . ($n !== 1 ? 'es' : '');
        if (!empty($a['max_vencimiento'])) {
            $txt .= ' · vencen hasta ' . date('d/m/Y', strtotime((string)$a['max_vencimiento']));
        }
        return $txt;
    }
    return '';
}

// Foto de la primera descarga, bitácora de descargas e inconsistencias de la
// respuesta del banco de un archivo (para el modal de detalle)
function seguridad_archivo(array $enc, int $id_archivo_plano, $stmt_desc, $stmt_inc): array {
    $stmt_desc = requerir_stmt($stmt_desc, 'list_descargas_archivo');
    $stmt_inc  = requerir_stmt($stmt_inc,  'list_inconsistencias_archivo');
    $stmt_desc->execute([':wid_archivo_plano' => $id_archivo_plano]);
    $stmt_inc->execute([':wid_archivo_plano' => $id_archivo_plano]);

    $descargas = $stmt_desc->fetchAll(PDO::FETCH_ASSOC);
    foreach ($descargas as &$x) {
        $x['ind_coincide'] = es_verdadero($x['ind_coincide']);
    }
    unset($x);

    return [
        'foto' => $enc['cant_lineas_gen'] !== null ? [
            'cant_lineas' => (int)$enc['cant_lineas_gen'],
            'val_total'   => (float)$enc['val_total_gen'],
        ] : null,
        'descargas'       => $descargas,
        'inconsistencias' => $stmt_inc->fetchAll(PDO::FETCH_ASSOC),
    ];
}

// Encabezado de un archivo plano, o excepción si no existe
function leer_enc_archivo(int $id_archivo_plano, $stmt_enc): array {
    $stmt_enc = requerir_stmt($stmt_enc, 'get_enc_archivo_plano');
    $stmt_enc->execute([':wid_archivo_plano' => $id_archivo_plano]);
    $enc = $stmt_enc->fetch(PDO::FETCH_ASSOC);
    if (!$enc) {
        throw new Exception('El archivo plano solicitado no existe.');
    }
    return $enc;
}


// ============================================================
// CUOTAS DISPONIBLES Y CUENTAS DE UN CRONOGRAMA, POR PROVEEDOR
// ============================================================
// $list_cuotas_de_cronograma trae solo las cuotas que todavía pueden ir a un
// archivo: sin pagar y que no estén en otro archivo vigente (las rechazadas
// vuelven a salir, marcadas con es_reintento). $list_ctas_prov_de_cronograma
// trae las cuentas activas de cada proveedor; el cruce se hace aquí.
function cargar_proveedores_cronograma(int $id_cronograma, $stmt_cuotas, $stmt_ctas): array {
    $stmt_cuotas = requerir_stmt($stmt_cuotas, 'list_cuotas_de_cronograma');
    $stmt_ctas   = requerir_stmt($stmt_ctas,   'list_ctas_prov_de_cronograma');

    $stmt_cuotas->execute([':wid_cronograma' => $id_cronograma]);
    $cuotas = $stmt_cuotas->fetchAll(PDO::FETCH_ASSOC);

    $stmt_ctas->execute([':wid_cronograma' => $id_cronograma]);
    $cuentas = $stmt_ctas->fetchAll(PDO::FETCH_ASSOC);

    $ctas_por_prov = [];
    foreach ($cuentas as $c) {
        $ctas_por_prov[(string)$c['id_proveedor']][] = [
            'cta_proveedor'  => $c['cta_proveedor'],
            'id_banco'       => $c['id_banco'],
            'nom_banco'      => $c['nom_banco'],
            'ind_tipocuenta' => es_verdadero($c['ind_tipocuenta']),
        ];
    }

    $proveedores = [];
    foreach ($cuotas as $q) {
        $idp = (string)$q['id_proveedor'];
        if (!isset($proveedores[$idp])) {
            $proveedores[$idp] = [
                'id_proveedor' => $q['id_proveedor'],
                'id_tipo'      => $q['id_tipo'],      // NIT, CC... (tab_terceros)
                'nom_tercero'  => $q['nom_tercero'],
                'cuentas'      => $ctas_por_prov[$idp] ?? [],
                'cuotas'       => [],
                'total'        => 0.0,
            ];
        }
        $proveedores[$idp]['cuotas'][] = [
            'id_cronograma' => (int)$q['id_cronograma'],
            'id_factura'    => (int)$q['id_factura'],
            'id_cuota'      => (int)$q['id_cuota'],
            'val_a_pagar'   => (float)$q['val_a_pagar'],
            'fec_vencimiento' => $q['fec_vencimiento'] ?? null,   // (01-dic) panel «todas las cuotas»
            'es_reintento'  => es_verdadero($q['es_reintento'] ?? false),
        ];
        $proveedores[$idp]['total'] += (float)$q['val_a_pagar'];
    }

    return array_values($proveedores);
}

// (cxp-nomina 30-nov) Nóminas de un cronograma que todavía no tienen archivo
// plano (estado PROGRAMADA): son las que se pueden generar aquí.
function cargar_nominas_cronograma(int $id_cronograma, $stmt_nom): array {
    $stmt_nom = requerir_stmt($stmt_nom, 'list_nominas_de_cronograma');
    $stmt_nom->execute([':wid_cronograma' => $id_cronograma]);
    $nominas = [];
    foreach ($stmt_nom->fetchAll(PDO::FETCH_ASSOC) as $n) {
        if ($n['estado'] !== 'PROGRAMADA') {
            continue;
        }
        $nominas[] = [
            'id_cxp_nomina'  => (int)$n['id_cxp_nomina'],
            'nom_cxp_nomina' => $n['nom_cxp_nomina'],
            'ano_nomina'     => (int)$n['ano_nomina'],
            'mes_nomina'     => (int)$n['mes_nomina'],
            'val_periodo'    => (int)$n['val_periodo'],
            'num_envio'      => (int)$n['num_envio'],
            'cant_empleados' => (int)$n['cant_empleados'],
            'total'          => (float)$n['val_a_pagar'],
            // Nombre sugerido para el archivo: la lista blanca de nombres no
            // admite "_" (NOMINA_2026_11_P2 → NOMINA 2026 11 P2)
            'nom_sugerido'   => substr(str_replace('_', ' ', (string)$n['nom_cxp_nomina']), 0, 30),
        ];
    }
    return $nominas;
}

// ¿El cronograma existe y sigue pendiente? Un cronograma cerrado (el banco ya
// respondió todas sus cuotas) no puede ir en un archivo plano nuevo.
function validar_cronograma_pendiente(int $id_cronograma, $stmt_crono): ?string {
    $stmt_crono = requerir_stmt($stmt_crono, 'get_enc_cronopagos');
    $stmt_crono->execute([':wid_cronograma' => $id_cronograma]);
    $crono = $stmt_crono->fetch(PDO::FETCH_ASSOC);
    if (!$crono) {
        return 'El cronograma seleccionado no existe.';
    }
    if (es_verdadero($crono['ind_estado'])) {
        return 'El cronograma ya fue pagado. Si el banco rechazó cuotas, inclúyalas en un cronograma nuevo.';
    }
    return null;
}

// ============================================================
// CARGAR SELECTS (siempre se cargan para la vista inicial)
// ============================================================
$list_ctas_empresa->execute();
$ctas_empresa_disp = $list_ctas_empresa->fetchAll(PDO::FETCH_ASSOC);

$list_cronogramas_pendientes->execute();
$cronogramas_pend = $list_cronogramas_pendientes->fetchAll(PDO::FETCH_ASSOC);

// Bancos para los modales rápidos de "Nueva cuenta" (empresa y proveedor)
$list_bancos->execute();
$bancos = $list_bancos->fetchAll(PDO::FETCH_ASSOC);

// Días de pago de Parámetros de Tesorería (1 = lunes ... 6 = sábado)
$list_pmtros_tescxp->execute();
$pmtros   = $list_pmtros_tescxp->fetch(PDO::FETCH_ASSOC) ?: null;
$dias_pago = $pmtros
    ? array_values(array_unique(array_map('intval', [$pmtros['fec_diapago1'], $pmtros['fec_diapago2'], $pmtros['fec_diapago3']])))
    : [];

// Festivos activos: 'YYYY-MM-DD' => nombre
$list_festivos->execute();
$festivos = [];
foreach ($list_festivos->fetchAll(PDO::FETCH_ASSOC) as $f) {
    $festivos[date('Y-m-d', strtotime($f['fecha']))] = $f['nom_festivo'];
}

// ¿La fecha es día de pago y no es festivo? Devuelve el motivo si no se puede.
function motivo_fecha_no_valida(string $fecha, array $dias_pago, array $festivos): ?string {
    if (empty($dias_pago)) {
        return 'No hay días de pago configurados en Parámetros de Tesorería.';
    }
    $dia = (int)date('N', strtotime($fecha)); // 1 = lunes ... 7 = domingo
    if (!in_array($dia, $dias_pago, true)) {
        return 'La fecha de aplicación debe caer en un día de pago (' . nombres_dias($dias_pago) . ').';
    }
    if (isset($festivos[$fecha])) {
        return 'La fecha de aplicación es festivo (' . $festivos[$fecha] . ').';
    }
    return null;
}

function nombres_dias(array $dias): string {
    $nombres = [1 => 'lunes', 2 => 'martes', 3 => 'miércoles', 4 => 'jueves', 5 => 'viernes', 6 => 'sábado', 7 => 'domingo'];
    sort($dias);
    return implode(', ', array_map(fn($d) => $nombres[$d] ?? $d, $dias));
}

// Primera fecha válida desde hoy (para precargar el formulario)
function proxima_fecha_valida(array $dias_pago, array $festivos): string {
    $fecha = new DateTime('today');
    for ($i = 0; $i < 120; $i++) {
        $iso = $fecha->format('Y-m-d');
        if (motivo_fecha_no_valida($iso, $dias_pago, $festivos) === null) {
            return $iso;
        }
        $fecha->modify('+1 day');
    }
    return '';
}

// ============================================================
// MANEJO DE PETICIONES POST (SIEMPRE RESPONDEN CON JSON, SALVO LA DESCARGA)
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
        'hid_id_archivo_plano' => ['numero', 'err-hid-archivo', 'Archivo plano no válido.'],
        'hid_edit_id'          => ['numero', 'err-hid-archivo', 'Archivo plano no válido.'],
        'hid_id_cronograma'    => ['numero', 'err-hid-archivo', 'Cronograma no válido.'],
        'hid_id_cxp_nomina'    => ['numero', 'err-hid-archivo', 'Nómina no válida.'],
    ]);
    if ($err_formato) {
        http_response_code(422);
        $respuesta['message'] = reset($err_formato);
        responder_json($respuesta);
        exit;
    }
    // b) Campos del formulario: el error sale debajo de cada campo.
    $err_formato = erp_errores_formato([
        'sel_id_cronograma'    => ['numero', 'err-new-cronograma', 'Seleccione un cronograma válido.'],
        'txt_nom_archivo'      => ['nombre', 'err-new-nombre', erp_msg_lista_blanca('El nombre del archivo', 'nombre')],
        'txt_edit_nom_archivo' => ['nombre', 'err-edit-nombre', erp_msg_lista_blanca('El nombre del archivo', 'nombre')],
        'txt_concepto'         => ['texto', 'err-new-concepto', erp_msg_lista_blanca('El concepto', 'texto')],
        'sel_ctaemp_banco'     => ['sigla', 'err-ctaemp-banco', 'Seleccione un banco válido.'],
        'txt_ctaemp_cta'       => ['numero', 'err-ctaemp-cta', 'El número de cuenta solo admite números.'],
        'txt_banco_id'         => ['sigla', 'err-banco-id', 'El código solo admite letras, números y los signos . - &'],
        'txt_banco_nombre'     => ['nombre', 'err-banco-nombre', erp_msg_lista_blanca('El nombre del banco', 'nombre')],
    ]);
    // Fechas (AAAA-MM-DD): la lista blanca no trae tipo fecha.
    foreach (['dat_fecha_aplicacion' => 'err-new-fecha', 'dat_edit_fecha_aplicacion' => 'err-edit-fecha'] as $campo_fecha => $id_err_fecha) {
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
        responder_json($respuesta);
        exit;
    }

    try {
        // ---------- NUEVO BANCO RÁPIDO (modal anidado de las cuentas rápidas) ----------
        // Crea el banco sin recargar y devuelve sus datos para que el JS lo
        // agregue a los selects de banco y lo deje seleccionado.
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
                responder_json($respuesta);
            }

            // Se crea siempre ACTIVO: un banco inactivo no serviría para la cuenta.
            requerir_stmt($ins_banco ?? null, 'ins_banco')->execute([
                ':wid_banco'   => $id_banco,
                ':wnom_banco'  => $nom_banco,
                ':wind_estado' => 'true',
            ]);

            $respuesta['success'] = true;
            $respuesta['message'] = 'Banco registrado correctamente.';
            $respuesta['banco']   = ['id_banco' => $id_banco, 'nom_banco' => $nom_banco];
            responder_json($respuesta);
        }

        // ---------- NUEVA CUENTA DE ORIGEN (EMPRESA) RÁPIDA ----------
        // El NIT sale de Parámetros Generales. Devuelve la cuenta ya armada
        // (banco, tipo y empresa) para agregarla al select de cuenta de origen.
        if (isset($_POST['btn_nueva_cta_empresa'])) {
            $cta_empresa    = trim($_POST['txt_ctaemp_cta']      ?? '');
            $id_banco       = trim($_POST['sel_ctaemp_banco']    ?? '');
            $ind_tipocuenta = ($_POST['sel_ctaemp_tipocuenta']   ?? 'false') === 'true';

            $stmt_grales = requerir_stmt($list_pmtros_grales ?? null, 'list_pmtros_grales');
            $stmt_grales->execute();
            $id_empresa = (string)(($stmt_grales->fetch(PDO::FETCH_ASSOC) ?: [])['id_empresa'] ?? '');

            $errores = [];
            if ($id_empresa === '') {
                $errores['err-ctaemp-cta'] = 'No se encontró el NIT de la empresa en Parámetros Generales.';
            }
            if (!preg_match('/^[0-9]{10,16}$/', $cta_empresa)) {
                $errores['err-ctaemp-cta'] = 'El número de cuenta debe tener entre 10 y 16 dígitos numéricos.';
            }
            if ($id_banco === '') {
                $errores['err-ctaemp-banco'] = 'Seleccione un banco.';
            }
            if (!empty($errores)) {
                $respuesta['errors'] = $errores;
                responder_json($respuesta);
            }

            requerir_stmt($ins_cta_empresa ?? null, 'ins_cta_empresa')->execute([
                ':wid_empresa'     => $id_empresa,
                ':wcta_empresa'    => $cta_empresa,
                ':wid_banco'       => $id_banco,
                ':wind_tipocuenta' => $ind_tipocuenta ? 'true' : 'false',
            ]);

            // Se relee la lista para devolver la cuenta con nom_banco y nom_empresa
            $list_ctas_empresa->execute();
            $nueva = null;
            foreach ($list_ctas_empresa->fetchAll(PDO::FETCH_ASSOC) as $ce) {
                if ((string)$ce['id_empresa'] === $id_empresa && (string)$ce['cta_empresa'] === $cta_empresa) {
                    $nueva = $ce;
                    break;
                }
            }

            $respuesta['success'] = true;
            $respuesta['message'] = 'Cuenta de la empresa registrada correctamente.';
            $respuesta['cuenta']  = [
                'id_empresa'  => $id_empresa,
                'cta_empresa' => $cta_empresa,
                'nom_banco'   => $nueva['nom_banco']   ?? '',
                'nom_empresa' => $nueva['nom_empresa'] ?? '',
                'tipo_cuenta' => tipo_cuenta_txt($ind_tipocuenta),
            ];
            responder_json($respuesta);
        }

        // (Ya no existe "Nueva cuenta de proveedor rápida": las cuentas de los
        // proveedores solo las registra el líder de Tesorería, en Bancos por
        // proveedor, que es el único que tiene acceso a ese menú.)

        // ---------- CUOTAS + CUENTAS DE UN CRONOGRAMA (para armar el form dinámico) ----------
        if (isset($_POST['btn_cargar_crono'])) {
            $id_cronograma = (int)($_POST['hid_id_cronograma'] ?? 0);
            if ($id_cronograma <= 0) {
                throw new Exception('Cronograma no válido.');
            }
            if (($motivo_crono = validar_cronograma_pendiente($id_cronograma, $get_enc_cronopagos ?? null)) !== null) {
                throw new Exception($motivo_crono);
            }

            $respuesta['success']     = true;
            $respuesta['proveedores'] = cargar_proveedores_cronograma(
                $id_cronograma,
                $list_cuotas_de_cronograma    ?? null,
                $list_ctas_prov_de_cronograma ?? null
            );
            // (cxp-nomina 30-nov) Nóminas del cronograma sin archivo plano
            $respuesta['nominas'] = cargar_nominas_cronograma($id_cronograma, $list_nominas_de_cronograma ?? null);
            responder_json($respuesta);
        }

        // ---------- DETALLE DE UN ARCHIVO PLANO (con la respuesta del banco por línea) ----------
        if (isset($_POST['btn_ver_detalle'])) {
            $id_archivo_plano = (int)($_POST['hid_id_archivo_plano'] ?? 0);
            if ($id_archivo_plano <= 0) {
                throw new Exception('Archivo plano no válido.');
            }

            // Archivo de NÓMINA (una línea por empleado) o de INVERSIONES (una por
            // cuota), con su respuesta del banco. Las consultas ya traen los
            // alias que usa el JS (nom_tercero, id_proveedor, cta_proveedor).
            $enc = leer_enc_archivo($id_archivo_plano, $get_enc_archivo_plano ?? null);
            if (es_externo($enc)) {
                $stmt_ext = tipo_archivo($enc) === 'NOMINA'
                    ? requerir_stmt($list_conciliacion_nomina    ?? null, 'list_conciliacion_nomina')
                    : requerir_stmt($list_conciliacion_inversion ?? null, 'list_conciliacion_inversion');
                $stmt_ext->execute([':wid_archivo_plano' => $id_archivo_plano]);
                $detalle = $stmt_ext->fetchAll(PDO::FETCH_ASSOC);
                foreach ($detalle as &$d) {
                    $d['tipo_cuenta'] = tipo_cuenta_txt($d['ind_tipocuenta']);
                }
                unset($d);

                $respuesta['success']      = true;
                $respuesta['tipo_archivo'] = tipo_archivo($enc);
                $respuesta['es_nomina']    = tipo_archivo($enc) === 'NOMINA';
                $respuesta['es_inversion'] = tipo_archivo($enc) === 'INVERSION';
                $respuesta['detalle']      = $detalle;
                $respuesta['seguridad']    = seguridad_archivo($enc, $id_archivo_plano,
                                                 $list_descargas_archivo ?? null, $list_inconsistencias_archivo ?? null);
                responder_json($respuesta);
            }

            $stmt_det = requerir_stmt($list_det_archivo_plano ?? null, 'list_det_archivo_plano');
            $stmt_det->execute([':wid_archivo_plano' => $id_archivo_plano]);
            $detalle = $stmt_det->fetchAll(PDO::FETCH_ASSOC);

            // Estado del pago de cada línea (sin respuesta / pendiente / aprobado / rechazado)
            $stmt_con = requerir_stmt($list_conciliacion_archivo ?? null, 'list_conciliacion_archivo');
            $stmt_con->execute([':wid_archivo_plano' => $id_archivo_plano]);
            $estados = [];
            foreach ($stmt_con->fetchAll(PDO::FETCH_ASSOC) as $c) {
                $estados[$c['id_factura'] . '-' . $c['id_cuota']] = $c;
            }

            foreach ($detalle as &$d) {
                $c = $estados[$d['id_factura'] . '-' . $d['id_cuota']] ?? null;
                $d['tipo_cuenta']     = tipo_cuenta_txt($d['ind_tipocuenta']);
                $d['estado_pago']     = $c['estado_pago']     ?? null;
                $d['nom_estado_pago'] = $c['nom_estado_pago'] ?? null;
                $d['id_codigo']       = $c['id_codigo']       ?? null;
                $d['des_motivo']      = $c['des_motivo']      ?? null;
            }
            unset($d);

            $respuesta['success']   = true;
            $respuesta['detalle']   = $detalle;
            $respuesta['seguridad'] = seguridad_archivo($enc, $id_archivo_plano,
                                          $list_descargas_archivo ?? null, $list_inconsistencias_archivo ?? null);
            responder_json($respuesta);
        }

        // ---------- DESCARGAR ARCHIVO PLANO (CSV) ----------
        // Si algo falla, la excepción viaja como JSON; el front distingue
        // error (JSON) de éxito (CSV) por el Content-Type.
        if (isset($_POST['btn_descargar_archivo_plano'])) {
            $id_archivo_plano = (int)($_POST['hid_id_archivo_plano'] ?? 0);
            if ($id_archivo_plano <= 0) {
                throw new Exception('Archivo plano no válido.');
            }

            $enc          = leer_enc_archivo($id_archivo_plano, $get_enc_archivo_plano ?? null);
            $es_nomina    = tipo_archivo($enc) === 'NOMINA';
            $es_inversion = tipo_archivo($enc) === 'INVERSION';

            if ($es_nomina) {
                $stmt_det = requerir_stmt($list_det_archivo_nomina ?? null, 'list_det_archivo_nomina');
            } elseif ($es_inversion) {
                $stmt_det = requerir_stmt($list_det_archivo_inversion ?? null, 'list_det_archivo_inversion');
            } else {
                $stmt_det = requerir_stmt($list_det_archivo_plano ?? null, 'list_det_archivo_plano');
            }
            $stmt_det->execute([':wid_archivo_plano' => $id_archivo_plano]);
            $detalle = $stmt_det->fetchAll(PDO::FETCH_ASSOC);
            if (empty($detalle)) {
                throw new Exception('Este archivo plano no tiene pagos para descargar.');
            }

            // La primera descarga lo marca como generado (fec_generacion la pone
            // trg_fecha_generacion_archivo). Cada descarga, la primera y las
            // siguientes, queda en la bitácora (ver entregar_archivo_plano).
            requerir_stmt($upd_generar_archivo_plano ?? null, 'upd_generar_archivo_plano')
                ->execute([':wid_archivo_plano' => $id_archivo_plano]);

            // Formato: una línea con el nombre de las columnas y después una línea
            // por pago (sin registros ENC/DET), con los datos en este orden:
            //   1. NIT de la empresa                 7. Número de documento (proveedor)
            //   2. Nombre de la empresa              8. Nombre del proveedor
            //   3. NIT del banco de origen           9. NIT del banco de destino
            //   4. Tipo de cuenta origen (empresa)  10. Tipo de cuenta destino (proveedor)
            //   5. Número de cuenta origen          11. Número de cuenta destino
            //   6. Tipo de documento (proveedor)    12. Valor a pagar
            // Los datos de origen salen del encabezado guardado y los del proveedor
            // de la copia en el detalle, así el archivo refleja exactamente lo que
            // quedó registrado (trazabilidad). El banco se identifica por id_banco.
            // id_factura e id_cuota no van: al banco no le sirven, son de control interno.
            // Nómina: mismo formato, pero el beneficiario es el EMPLEADO (copia
            // guardada en tab_det_archivo_nomina el día que Nómina lo envió) y
            // las líneas salen en el orden de $list_det_archivo_nomina, que es
            // el que usa la importación de la respuesta del banco.
            if ($es_nomina) {
                $filas = [[
                    'NIT Empresa',
                    'Nombre Empresa',
                    'NIT Banco Origen',
                    'Tipo Cuenta Origen',
                    'Cuenta Origen',
                    'Tipo Documento Empleado',
                    'Documento Empleado',
                    'Nombre Empleado',
                    'NIT Banco Destino',
                    'Tipo Cuenta Destino',
                    'Cuenta Destino',
                    'Valor a Pagar',
                ]];
                foreach ($detalle as $d) {
                    $filas[] = [
                        texto_excel($enc['id_empresa']),
                        $enc['nom_empresa'],
                        texto_excel($enc['id_banco']),
                        tipo_cuenta_txt($enc['ind_tipocuenta']),
                        texto_excel($enc['cta_empresa']),
                        $d['id_tipo'],
                        texto_excel($d['id_empleado']),
                        $d['nom_empleado'],
                        texto_excel($d['id_banco']),
                        tipo_cuenta_txt($d['ind_tipocuenta']),
                        texto_excel($d['num_cuenta']),
                        number_format((float)$d['val_a_pagar'], 0, '', ''),
                    ];
                }

                // (ya quedó marcado como generado arriba, igual que los de proveedores)
                $nombre_archivo = preg_replace('/[^A-Za-z0-9_\-]/', '_', (string)$enc['nom_archivo']);
                entregar_archivo_plano($id_archivo_plano, $nombre_archivo !== '' ? $nombre_archivo : 'nomina_' . $id_archivo_plano,
                                       $filas, $detalle, $registrar_descarga_archivo ?? null);
            }

            // Inversiones: mismo formato; el beneficiario es el INVERSOR (copia
            // guardada en tab_det_archivo_inversion el día que Financiero lo
            // envió), en el orden de $list_det_archivo_inversion.
            if ($es_inversion) {
                $filas = [[
                    'NIT Empresa',
                    'Nombre Empresa',
                    'NIT Banco Origen',
                    'Tipo Cuenta Origen',
                    'Cuenta Origen',
                    'Tipo Documento Inversor',
                    'Documento Inversor',
                    'Nombre Inversor',
                    'NIT Banco Destino',
                    'Tipo Cuenta Destino',
                    'Cuenta Destino',
                    'Valor a Pagar',
                ]];
                foreach ($detalle as $d) {
                    $filas[] = [
                        texto_excel($enc['id_empresa']),
                        $enc['nom_empresa'],
                        texto_excel($enc['id_banco']),
                        tipo_cuenta_txt($enc['ind_tipocuenta']),
                        texto_excel($enc['cta_empresa']),
                        $d['id_tipo'],
                        texto_excel($d['id_inversor']),
                        $d['nom_inversor'],
                        texto_excel($d['id_banco']),
                        tipo_cuenta_txt($d['ind_tipocuenta']),
                        texto_excel($d['num_cuenta']),
                        number_format((float)$d['val_a_pagar'], 0, '', ''),
                    ];
                }

                $nombre_archivo = preg_replace('/[^A-Za-z0-9_\-]/', '_', (string)$enc['nom_archivo']);
                entregar_archivo_plano($id_archivo_plano, $nombre_archivo !== '' ? $nombre_archivo : 'inversiones_' . $id_archivo_plano,
                                       $filas, $detalle, $registrar_descarga_archivo ?? null);
            }

            // Primera línea: el nombre de cada columna
            $filas = [[
                'NIT Empresa',
                'Nombre Empresa',
                'NIT Banco Origen',
                'Tipo Cuenta Origen',
                'Cuenta Origen',
                'Tipo Documento Proveedor',
                'Documento Proveedor',
                'Nombre Proveedor',
                'NIT Banco Destino',
                'Tipo Cuenta Destino',
                'Cuenta Destino',
                'Valor a Pagar',
            ]];
            foreach ($detalle as $d) {
                $filas[] = [
                    texto_excel($enc['id_empresa']),             // 1
                    $enc['nom_empresa'],                         // 2
                    texto_excel($enc['id_banco']),               // 3
                    tipo_cuenta_txt($enc['ind_tipocuenta']),     // 4
                    texto_excel($enc['cta_empresa']),            // 5
                    $d['id_tipo'],                               // 6
                    texto_excel($d['id_proveedor']),             // 7
                    $d['nom_tercero'],                           // 8
                    texto_excel($d['id_banco']),                 // 9
                    tipo_cuenta_txt($d['ind_tipocuenta']),       // 10
                    texto_excel($d['cta_proveedor']),            // 11
                    number_format((float)$d['val_a_pagar'], 0, '', ''),  // 12 (pesos, sin separadores)
                ];
            }

            $nombre_archivo = preg_replace('/[^A-Za-z0-9_\-]/', '_', (string)$enc['nom_archivo']);
            if ($nombre_archivo === '') {
                $nombre_archivo = 'archivo_plano_' . $id_archivo_plano;
            }

            entregar_archivo_plano($id_archivo_plano, $nombre_archivo, $filas, $detalle, $registrar_descarga_archivo ?? null);
        }

        // ---------- NUEVO ARCHIVO PLANO ----------
        if (isset($_POST['btn_nuevo'])) {
            $id_cronograma     = (int)($_POST['sel_id_cronograma']    ?? 0);
            $cta_empresa_combo = trim($_POST['sel_cta_empresa']       ?? '');
            $nom_archivo       = trim($_POST['txt_nom_archivo']       ?? '');
            $fecha_aplicacion  = trim($_POST['dat_fecha_aplicacion']  ?? '');
            $concepto          = trim($_POST['txt_concepto']          ?? '');
            // Por proveedor, la cuenta elegida en JSON: {"id_proveedor": {"cta": "..."}}.
            // Las cuotas y el tipo de documento no viajan por el formulario: se
            // leen en el servidor (cronograma y tab_terceros).
            // Lista JSON: se reconstruye campo por campo y solo con lo que se usa
            // (guía de la librería común §4.2). No se usa el JSON tal como llegó.
            $elegidos_raw = json_decode((string)($_POST['hid_ctas_proveedor'] ?? ''), true);
            $elegidos     = [];
            if (is_array($elegidos_raw)) {
                foreach ($elegidos_raw as $idp_raw => $eleccion_raw) {
                    $idp_raw = (string)$idp_raw;
                    $cta_raw = is_array($eleccion_raw) ? ($eleccion_raw['cta'] ?? '') : null;
                    if ($idp_raw === '' || !erp_texto_valido($idp_raw, 'documento')
                        || !is_string($cta_raw) || !erp_texto_valido($cta_raw, 'numero')) {
                        throw new Exception('La cuenta elegida para uno de los proveedores no es válida. Recargue la página.');
                    }
                    if ($cta_raw !== '') {
                        $elegidos[$idp_raw] = ['cta' => $cta_raw];
                    }
                }
            }

            $errores = [];

            if ($id_cronograma <= 0) {
                $errores['err-new-cronograma'] = 'Seleccione un cronograma.';
            } elseif (($motivo_crono = validar_cronograma_pendiente($id_cronograma, $get_enc_cronopagos ?? null)) !== null) {
                $errores['err-new-cronograma'] = $motivo_crono;
            }
            if (strlen($nom_archivo) < 3 || strlen($nom_archivo) > 30) {
                $errores['err-new-nombre'] = 'El nombre debe tener entre 3 y 30 caracteres.';
            }
            $fecha_ok = DateTime::createFromFormat('Y-m-d', $fecha_aplicacion);
            if (!$fecha_ok || $fecha_ok->format('Y-m-d') !== $fecha_aplicacion) {
                $errores['err-new-fecha'] = 'Indique la fecha de aplicación.';
            } elseif ($fecha_aplicacion < date('Y-m-d')) {
                $errores['err-new-fecha'] = 'La fecha de aplicación no puede ser anterior a hoy.';
            } elseif (($motivo = motivo_fecha_no_valida($fecha_aplicacion, $dias_pago, $festivos)) !== null) {
                $errores['err-new-fecha'] = $motivo;
            }
            if (strlen($concepto) > 80) {
                $errores['err-new-concepto'] = 'El concepto no puede superar 80 caracteres.';
            }

            // Cuenta de origen: "id_empresa:cta_empresa". El banco y el tipo de
            // cuenta del encabezado salen de esa cuenta, no del formulario.
            $cta_origen = null;
            if (strpos($cta_empresa_combo, ':') !== false) {
                [$id_empresa, $cta_empresa] = explode(':', $cta_empresa_combo, 2);
                foreach ($ctas_empresa_disp as $ce) {
                    if ((string)$ce['id_empresa'] === $id_empresa && (string)$ce['cta_empresa'] === $cta_empresa) {
                        $cta_origen = $ce;
                        break;
                    }
                }
            }
            if ($cta_origen === null) {
                $errores['err-new-cuenta-empresa'] = 'Seleccione la cuenta de la empresa de origen.';
            }
            // El nombre de la empresa no se digita: sale de tab_pmtros_grales
            // (viene en $list_ctas_empresa junto con la cuenta).
            $nom_empresa = $cta_origen ? trim((string)$cta_origen['nom_empresa']) : '';

            // ---------------------------------------------------------------
            // (cxp-nomina 30-nov) ARCHIVO DE NÓMINA
            // ---------------------------------------------------------------
            // Si se eligió una nómina del cronograma, el archivo es de esa
            // nómina: sus líneas son los empleados que envió Gestión Humana
            // (las arma fun_crear_archivo_nomina en la base de datos).
            $id_cxp_nomina = (int)($_POST['hid_id_cxp_nomina'] ?? 0);
            if ($id_cxp_nomina > 0) {
                $nomina = null;
                if ($id_cronograma > 0 && !isset($errores['err-new-cronograma'])) {
                    foreach (cargar_nominas_cronograma($id_cronograma, $list_nominas_de_cronograma ?? null) as $n) {
                        if ($n['id_cxp_nomina'] === $id_cxp_nomina) {
                            $nomina = $n;
                            break;
                        }
                    }
                    if ($nomina === null) {
                        $errores['err-new-cronograma'] = 'La nómina elegida ya no está disponible en este cronograma: ya tiene archivo plano o la quitaron del cronograma.';
                    }
                }

                if (!empty($errores)) {
                    $respuesta['errors'] = $errores;
                    responder_json($respuesta);
                }

                $stmt_nom = requerir_stmt($crear_archivo_nomina ?? null, 'crear_archivo_nomina');
                $pdo->beginTransaction();
                $stmt_nom->execute([
                    ':wnom_archivo'      => $nom_archivo,
                    ':wid_empresa'       => $cta_origen['id_empresa'],
                    ':wnom_empresa'      => $nom_empresa,
                    ':wid_banco'         => $cta_origen['id_banco'],
                    ':wind_tipocuenta'   => pg_bool($cta_origen['ind_tipocuenta']),
                    ':wcta_empresa'      => $cta_origen['cta_empresa'],
                    ':wfecha_aplicacion' => $fecha_aplicacion,
                    ':wid_cronograma'    => $id_cronograma,
                    ':wid_cxp_nomina'    => $id_cxp_nomina,
                    ':wconcepto'         => $concepto !== '' ? mb_substr($concepto, 0, 80) : null,
                ]);
                $pdo->commit();

                $respuesta['success']      = true;
                $respuesta['tipo_archivo'] = 'NOMINA';
                $respuesta['message']      = 'Archivo plano de nómina creado con ' . $nomina['cant_empleados']
                    . ' empleado(s). Descárguelo para enviarlo al banco.';
                responder_json($respuesta);
            }

            // ---------------------------------------------------------------
            // ARMAR EL DETALLE EN EL SERVIDOR
            // ---------------------------------------------------------------
            // Una fila por cuota disponible del cronograma. La cuenta del
            // proveedor es la elegida (validada contra sus cuentas activas) o
            // la primera activa; banco y tipo de cuenta salen de la base.
            $filas      = [];
            $sin_cuenta = [];

            if ($id_cronograma > 0 && !isset($errores['err-new-cronograma'])) {
                $proveedores = cargar_proveedores_cronograma(
                    $id_cronograma,
                    $list_cuotas_de_cronograma    ?? null,
                    $list_ctas_prov_de_cronograma ?? null
                );

                foreach ($proveedores as $prov) {
                    if (empty($prov['cuentas'])) {
                        $sin_cuenta[] = $prov['nom_tercero'];
                        continue;
                    }

                    $idp      = (string)$prov['id_proveedor'];
                    $eleccion = $elegidos[$idp] ?? [];

                    $cuenta = $prov['cuentas'][0];
                    foreach ($prov['cuentas'] as $c) {
                        if ((string)$c['cta_proveedor'] === (string)($eleccion['cta'] ?? '')) {
                            $cuenta = $c;
                            break;
                        }
                    }

                    // Tipo de documento del proveedor, tal como está en tab_terceros
                    $tipo_doc = strtoupper(trim((string)$prov['id_tipo']));

                    // nom_tercero en el detalle admite 4..50 caracteres
                    $nom_tercero = substr(trim((string)$prov['nom_tercero']), 0, 50);

                    foreach ($prov['cuotas'] as $q) {
                        $filas[] = [
                            'id_cronograma'  => $q['id_cronograma'],
                            'id_factura'     => $q['id_factura'],
                            'id_cuota'       => $q['id_cuota'],
                            'id_tipo'        => $tipo_doc,
                            'id_proveedor'   => $prov['id_proveedor'],
                            'nom_tercero'    => $nom_tercero,
                            'id_banco'       => $cuenta['id_banco'],
                            'ind_tipocuenta' => $cuenta['ind_tipocuenta'],
                            'cta_proveedor'  => $cuenta['cta_proveedor'],
                            // Concepto: el del formulario, o uno por línea si se dejó vacío
                            'concepto'       => $concepto !== ''
                                ? $concepto
                                : 'Pago factura ' . $q['id_factura'] . ' cuota ' . $q['id_cuota'],
                        ];
                    }
                }

                if (!empty($sin_cuenta)) {
                    $errores['err-new-cronograma'] = 'Sin cuenta bancaria activa: ' . implode(', ', $sin_cuenta)
                        . '. El líder de Tesorería debe registrarla en Bancos por Proveedor antes de generar el archivo.';
                } elseif (empty($filas)) {
                    $errores['err-new-cronograma'] = 'El cronograma no tiene cuotas de proveedores disponibles: ya se enviaron al banco en otro archivo plano.';
                }
            }

            if (!empty($errores)) {
                $respuesta['errors'] = $errores;
                responder_json($respuesta);
            }

            // Encabezado + líneas en UNA sola llamada (fun_crear_archivo_plano),
            // dentro de una transacción: si una línea falla, rollBack y no queda
            // nada creado.
            $stmt_crear = requerir_stmt($crear_archivo_plano ?? null, 'crear_archivo_plano');

            $detalle_json = [];
            foreach ($filas as $fila) {
                $detalle_json[] = [
                    'id_cronograma'  => $fila['id_cronograma'],
                    'id_factura'     => $fila['id_factura'],
                    'id_cuota'       => $fila['id_cuota'],
                    'id_tipo'        => $fila['id_tipo'],
                    'id_proveedor'   => $fila['id_proveedor'],
                    'nom_tercero'    => $fila['nom_tercero'],
                    'id_banco'       => $fila['id_banco'],
                    'ind_tipocuenta' => es_verdadero($fila['ind_tipocuenta']),
                    'cta_proveedor'  => $fila['cta_proveedor'],
                    'concepto'       => mb_substr((string)$fila['concepto'], 0, 80),
                ];
            }

            $pdo->beginTransaction();
            $stmt_crear->execute([
                ':wnom_archivo'      => $nom_archivo,
                ':wid_empresa'       => $cta_origen['id_empresa'],
                ':wnom_empresa'      => $nom_empresa,
                ':wid_banco'         => $cta_origen['id_banco'],
                ':wind_tipocuenta'   => pg_bool($cta_origen['ind_tipocuenta']),
                ':wcta_empresa'      => $cta_origen['cta_empresa'],
                ':wfecha_aplicacion' => $fecha_aplicacion,
                ':wdetalle'          => json_encode($detalle_json, JSON_UNESCAPED_UNICODE),
            ]);
            $pdo->commit();

            $respuesta['success'] = true;
            $respuesta['message'] = 'Archivo plano creado con ' . count($filas) . ' pago(s). Descárguelo para enviarlo al banco.';
            responder_json($respuesta);
        }

        // ---------- EDITAR ARCHIVO PLANO ----------
        // Proveedores: solo el nombre. El banco del encabezado es el de la
        // cuenta de origen: no se cambia aquí (se reenvía el mismo) para que no
        // deje de coincidir con la cuenta.
        // Nómina e inversiones: nombre, cuenta de origen y fecha de aplicación
        // (el módulo que lo envió no eligió de qué cuenta sale el dinero; lo
        // decide Tesorería aquí).
        if (isset($_POST['btn_editar'])) {
            $id_archivo_plano = (int)($_POST['hid_edit_id']          ?? 0);
            $nom_archivo      = trim($_POST['txt_edit_nom_archivo']  ?? '');

            if ($id_archivo_plano <= 0) {
                throw new Exception('Archivo plano no válido.');
            }

            $enc = leer_enc_archivo($id_archivo_plano, $get_enc_archivo_plano ?? null);
            if (es_verdadero($enc['ind_generado'])) {
                throw new Exception('El archivo plano ya fue generado y no se puede editar.');
            }

            $errores = [];
            if (strlen($nom_archivo) < 3 || strlen($nom_archivo) > 30) {
                $errores['err-edit-nombre'] = 'El nombre debe tener entre 3 y 30 caracteres.';
            }

            if (es_externo($enc)) {
                $cta_combo        = trim($_POST['sel_edit_cta_empresa']      ?? '');
                $fecha_aplicacion = trim($_POST['dat_edit_fecha_aplicacion'] ?? '');

                $cta_origen = null;
                if (strpos($cta_combo, ':') !== false) {
                    [$id_emp, $cta_emp] = explode(':', $cta_combo, 2);
                    foreach ($ctas_empresa_disp as $ce) {
                        if ((string)$ce['id_empresa'] === $id_emp && (string)$ce['cta_empresa'] === $cta_emp) {
                            $cta_origen = $ce;
                            break;
                        }
                    }
                }
                if ($cta_origen === null) {
                    $errores['err-edit-cuenta-empresa'] = 'Seleccione la cuenta de la empresa de origen.';
                }

                $fecha_ok = DateTime::createFromFormat('Y-m-d', $fecha_aplicacion);
                if (!$fecha_ok || $fecha_ok->format('Y-m-d') !== $fecha_aplicacion) {
                    $errores['err-edit-fecha'] = 'Indique la fecha de aplicación.';
                } elseif ($fecha_aplicacion < date('Y-m-d')) {
                    $errores['err-edit-fecha'] = 'La fecha de aplicación no puede ser anterior a hoy.';
                } elseif (($motivo = motivo_fecha_no_valida($fecha_aplicacion, $dias_pago, $festivos)) !== null) {
                    $errores['err-edit-fecha'] = $motivo;
                }

                if (!empty($errores)) {
                    $respuesta['errors'] = $errores;
                    responder_json($respuesta);
                }

                $stmt_upd = tipo_archivo($enc) === 'NOMINA'
                    ? requerir_stmt($upd_archivo_nomina    ?? null, 'upd_archivo_nomina')
                    : requerir_stmt($upd_archivo_inversion ?? null, 'upd_archivo_inversion');
                $stmt_upd->execute([
                    ':wid_archivo_plano' => $id_archivo_plano,
                    ':wnom_archivo'      => $nom_archivo,
                    ':wid_empresa'       => $cta_origen['id_empresa'],
                    ':wcta_empresa'      => $cta_origen['cta_empresa'],
                    ':wfecha_aplicacion' => $fecha_aplicacion,
                ]);

                $respuesta['success'] = true;
                $respuesta['message'] = tipo_archivo($enc) === 'NOMINA'
                    ? 'Archivo de nómina actualizado correctamente.'
                    : 'Archivo de inversiones actualizado correctamente.';
                responder_json($respuesta);
            }

            if (!empty($errores)) {
                $respuesta['errors'] = $errores;
                responder_json($respuesta);
            }

            requerir_stmt($upd_enc_archivo_plano ?? null, 'upd_enc_archivo_plano')->execute([
                ':wid_archivo_plano' => $id_archivo_plano,
                ':wid_banco'         => $enc['id_banco'],
                ':wnom_archivo'      => $nom_archivo,
            ]);

            $respuesta['success'] = true;
            $respuesta['message'] = 'Archivo plano actualizado correctamente.';
            responder_json($respuesta);
        }

        // ---------- ANULAR UN ARCHIVO DE NÓMINA / DEVOLVER UNO DE INVERSIONES ----------
        // Solo si no se ha descargado. Se borra el archivo y:
        //   - Nómina (cxp-nomina 30-nov): la nómina vuelve a quedar programada
        //     en su cronograma, para generar otro archivo. Para devolverla a
        //     Gestión Humana: quitarla del cronograma y usar «Devolver» en
        //     Cuentas por pagar → Nómina. (Un archivo viejo, que Nómina enviaba
        //     directo, sí vuelve a Nómina.)
        //   - Inversiones: las cuotas quedan otra vez pendientes en Financiero.
        // (btn_devolver_nomina es el nombre anterior del botón: se sigue aceptando)
        if (isset($_POST['btn_devolver_archivo']) || isset($_POST['btn_devolver_nomina'])) {
            $id_archivo_plano = (int)($_POST['hid_id_archivo_plano'] ?? 0);
            if ($id_archivo_plano <= 0) {
                throw new Exception('Archivo plano no válido.');
            }
            $enc = leer_enc_archivo($id_archivo_plano, $get_enc_archivo_plano ?? null);
            if (!es_externo($enc)) {
                throw new Exception('Solo se pueden anular archivos de nómina o devolver archivos de inversiones.');
            }

            if (tipo_archivo($enc) === 'NOMINA') {
                $stmt_anu = requerir_stmt($anular_archivo_nomina ?? null, 'anular_archivo_nomina');
                $stmt_anu->execute([':wid_archivo_plano' => $id_archivo_plano]);
                $destino = (string)$stmt_anu->fetchColumn();

                $respuesta['success'] = true;
                $respuesta['message'] = $destino === 'NOMINA'
                    ? 'Archivo anulado. Era un archivo enviado directo por Nómina: los empleados vuelven a Liquidar Nómina para corregir y reenviar.'
                    : 'Archivo anulado. La nómina sigue programada en su cronograma: puede generar otro archivo.';
                responder_json($respuesta);
            }

            requerir_stmt($devolver_inversion ?? null, 'devolver_inversion')
                ->execute([':wid_archivo_plano' => $id_archivo_plano]);

            $respuesta['success'] = true;
            $respuesta['message'] = 'Archivo devuelto a ' . modulo_origen($enc) . '. Allá pueden corregir y volver a enviarlo.';
            responder_json($respuesta);
        }

        $respuesta['message'] = 'Acción no válida.';
        responder_json($respuesta);

    } catch (Throwable $e) {
        // Throwable: un TypeError o Error de PHP también debe salir como JSON
        if (isset($pdo) && $pdo instanceof PDO && $pdo->inTransaction()) {
            $pdo->rollBack();
        }
        $mensaje = erp_limpiar_error_pg($e);   // librería común: mensaje claro, detalle técnico al log

        // Errores de los modales rápidos que se muestran debajo de su campo
        if (isset($_POST['btn_nuevo_banco']) &&
            (stripos($mensaje, 'ya existe') !== false ||
             $e->getCode() === '23505')) {   // SQLSTATE llave duplicada
            $respuesta['errors'] = ['err-banco-id' => 'Ya existe un banco registrado con ese código.'];
            responder_json($respuesta);
        }
        if (isset($_POST['btn_nueva_cta_empresa']) && stripos($mensaje, 'ya está registrada') !== false) {
            $respuesta['errors'] = ['err-ctaemp-cta' => $mensaje];
            responder_json($respuesta);
        }

        $respuesta['message']      = $mensaje;
        error_log('archivo_plano.php: ' . basename($e->getFile()) . ':' . $e->getLine());   // el origen va al log, no al usuario
        responder_json($respuesta);
    }
}

// ============================================================
// CARGAR TABLA (SOLO PARA LA VISTA INICIAL)
// ============================================================
$list_enc_archivo_plano->execute();
$archivos = $list_enc_archivo_plano->fetchAll(PDO::FETCH_ASSOC);

// Tres secciones: archivos de proveedores (los arma Tesorería desde un
// cronograma), de nómina (también desde un cronograma) y de inversiones (los
// envía el área Financiera). El tipo sale de la tabla de detalle.
$arch_prov = array_values(array_filter($archivos, fn($a) => tipo_archivo($a) === 'PROVEEDORES'));
$arch_nom  = array_values(array_filter($archivos, fn($a) => tipo_archivo($a) === 'NOMINA'));
$arch_inv  = array_values(array_filter($archivos, fn($a) => tipo_archivo($a) === 'INVERSION'));

// Estado de un archivo de nómina o de inversiones según la respuesta del banco
//   por_generar | esperando (generado y con líneas sin respuesta)
//   pagado (todas aprobadas) | rechazos (todo respondido, con al menos un rechazo)
function estado_archivo_externo(array $a): string {
    if (!es_verdadero($a['ind_generado'])) return 'por_generar';
    $cant = (int)$a['cant_lineas'];
    $apr  = (int)$a['nom_aprobados'];
    $rec  = (int)$a['nom_rechazados'];
    if ($apr + $rec < $cant) return 'esperando';
    return $rec > 0 ? 'rechazos' : 'pagado';
}

$st_prov = [
    'total'      => count($arch_prov),
    'generados'  => count(array_filter($arch_prov, fn($a) => es_verdadero($a['ind_generado']))),
    'valor_pend' => array_sum(array_map(fn($a) => es_verdadero($a['ind_generado']) ? 0 : (float)$a['total'], $arch_prov)),
];
$st_prov['pendientes'] = $st_prov['total'] - $st_prov['generados'];

function stats_externos(array $lista): array {
    $st = ['total' => count($lista), 'por_generar' => 0, 'esperando' => 0, 'rechazos' => 0];
    foreach ($lista as $a) {
        $e = estado_archivo_externo($a);
        if (isset($st[$e])) $st[$e]++;
    }
    return $st;
}
$st_nom = stats_externos($arch_nom);
$st_inv = stats_externos($arch_inv);

// Datos que usa el JS para pintar la lista (y para detalle, editar, devolver, descargar)
function datos_archivo(array $a): array {
    return [
        'id_archivo_plano' => $a['id_archivo_plano'],
        'nom_archivo'      => $a['nom_archivo'],
        'id_empresa'       => $a['id_empresa'],
        'nom_empresa'      => $a['nom_empresa'],
        'cta_empresa'      => $a['cta_empresa'],
        'nom_banco'        => $a['nom_banco'],
        'tipo_cuenta'      => tipo_cuenta_txt($a['ind_tipocuenta']),
        'nom_tipo_pago'    => $a['nom_tipo_pago'],      // PROVEEDORES / NÓMINA / INVERSIONES (sale del detalle)
        'fecha_aplicacion' => $a['fecha_aplicacion'],
        'fec_generacion'   => $a['fec_generacion'],
        'generado'         => es_verdadero($a['ind_generado']),
        'tipo_archivo'     => tipo_archivo($a),
        'es_nomina'        => tipo_archivo($a) === 'NOMINA',
        'es_inversion'     => tipo_archivo($a) === 'INVERSION',
        'es_externo'       => es_externo($a),
        'modulo_origen'    => modulo_origen($a),
        'periodo_nomina'   => descripcion_origen($a),   // descripción del origen (nómina o inversiones)
        'cta_combo'        => $a['id_empresa'] . ':' . $a['cta_empresa'],
        // Para la lista
        'total'            => (float)$a['total'],
        'cant_lineas'      => (int)$a['cant_lineas'],
        'cant_descargas'   => (int)($a['cant_descargas'] ?? 0),
        // Alertas de seguridad (banner, filtro "Con alertas" y etiqueta en la fila)
        'cant_desc_distintas'  => (int)($a['cant_desc_distintas'] ?? 0),
        'cant_inconsistencias' => (int)($a['cant_inconsistencias'] ?? 0),
        'cant_con_respuesta'   => (int)($a['cant_con_respuesta'] ?? 0),
        'foto_cant'        => $a['cant_lineas_gen'] !== null ? (int)$a['cant_lineas_gen'] : null,
        'foto_total'       => $a['val_total_gen']   !== null ? (float)$a['val_total_gen'] : null,
        'nom_aprobados'    => (int)($a['nom_aprobados'] ?? 0),
        'nom_rechazados'   => (int)($a['nom_rechazados'] ?? 0),
        // (cxp-nomina 30-nov) Cronograma y nómina por pagar de la que salió
        // (vacíos en los archivos viejos que Nómina enviaba directo)
        'id_cronograma'    => $a['id_cronograma'] ?? null,
        'nom_cronograma'   => $a['nom_cronograma'] ?? null,
        'id_cxp_nomina'    => $a['id_cxp_nomina'] ?? null,
        'nom_cxp_nomina'   => $a['nom_cxp_nomina'] ?? null,
        'ano_nomina'       => $a['ano_nomina'] ?? null,
        'mes_nomina'       => $a['mes_nomina'] ?? null,
        'val_periodo'      => $a['val_periodo'] ?? null,
        'cant_inversores'  => (int)($a['cant_inversores'] ?? 0),
        'cant_proyectos'   => (int)($a['cant_proyectos'] ?? 0),
        'max_vencimiento'  => $a['max_vencimiento'] ?? null,
        'estado'           => es_externo($a) ? estado_archivo_externo($a) : (es_verdadero($a['ind_generado']) ? 'generado' : 'por_generar'),
    ];
}

function ap_fecha_corta($iso): string {
    return $iso ? date('d/m/Y', strtotime((string)$iso)) : '—';
}

function ap_pesos($v): string {
    return '$' . number_format((float)$v, 0, ',', '.');
}

$hoy = date('Y-m-d');
$fecha_sugerida = proxima_fecha_valida($dias_pago, $festivos);

// ============================================================
// INICIO DEL HTML
// ============================================================
ob_start();
?>

<div id="mod-archivo-plano" class="app-view active tcx-pantalla" data-lista-fija>

    <!-- ENCABEZADO -->
    <div class="module-header">
        <div class="module-header-text">
            <h1>Archivo plano</h1>
            <p>Archivos de pago para el banco: proveedores y nómina (se arman aquí desde un cronograma) e inversiones (las envía Financiero).</p>
        </div>
        <div class="module-header-acciones">
            <button type="button" id="btn-add-archivo" class="btn btn-primary"><i class="fas fa-plus"></i> Nuevo archivo plano</button>
        </div>
    </div>

    <!-- ALERTAS DE SEGURIDAD: solo aparece si algún archivo (de cualquier sección)
         tiene inconsistencias en la respuesta del banco o descargas distintas a la
         foto. Lo llena archivo_plano.js (pintarAlertasSeguridad). -->
    <div id="ap-banner-seguridad" class="ap-banner-seg" role="alert" hidden></div>

    <!-- SECCIONES -->
    <div class="ap-tabs" role="tablist" aria-label="Tipo de archivo">
        <button type="button" class="ap-tab active" role="tab" aria-selected="true" data-tab="proveedores">
            <i class="fas fa-truck"></i> Proveedores
            <span class="ap-tab-count"><?= $st_prov['total'] ?></span>
            <span class="ap-tab-seg" id="ap-tab-seg-proveedores" hidden></span>
        </button>
        <button type="button" class="ap-tab" role="tab" aria-selected="false" data-tab="nomina">
            <i class="fas fa-users"></i> Nómina
            <span class="ap-tab-count"><?= $st_nom['total'] ?></span>
            <span class="ap-tab-seg" id="ap-tab-seg-nomina" hidden></span>
            <?php if ($st_nom['por_generar'] > 0): ?>
                <span class="ap-tab-alerta" title="Archivos de nómina que aún no se han descargado"><?= $st_nom['por_generar'] ?> por generar</span>
            <?php endif; ?>
        </button>
        <button type="button" class="ap-tab" role="tab" aria-selected="false" data-tab="inversiones">
            <i class="fas fa-hand-holding-dollar"></i> Inversiones
            <span class="ap-tab-count"><?= $st_inv['total'] ?></span>
            <span class="ap-tab-seg" id="ap-tab-seg-inversiones" hidden></span>
            <?php if ($st_inv['por_generar'] > 0): ?>
                <span class="ap-tab-alerta" title="Archivos enviados por el área Financiera que aún no se han descargado"><?= $st_inv['por_generar'] ?> por generar</span>
            <?php endif; ?>
        </button>
    </div>

    <!-- Indicadores de la sección activa: los calcula archivo_plano.js sobre todos sus archivos -->
    <div class="stats-grid">
        <div class="stat-card" style="--i:0">
            <div class="stat-icon blue"><i class="fas fa-file-invoice" id="stat-1-icono"></i></div>
            <div class="stat-info">
                <div class="stat-label" id="stat-1-label">Total archivos</div>
                <div class="stat-value" id="stat-1">0</div>
                <div class="stat-hint" id="stat-1-hint"></div>
            </div>
        </div>
        <div class="stat-card" style="--i:1">
            <div class="stat-icon amber"><i class="fas fa-clock"></i></div>
            <div class="stat-info">
                <div class="stat-label">Por generar</div>
                <div class="stat-value" id="stat-2">0</div>
                <div class="stat-hint">Falta descargar el CSV</div>
            </div>
        </div>
        <div class="stat-card" style="--i:2">
            <div class="stat-icon green"><i class="fas fa-check-circle" id="stat-3-icono"></i></div>
            <div class="stat-info">
                <div class="stat-label" id="stat-3-label">Generados</div>
                <div class="stat-value" id="stat-3">0</div>
                <div class="stat-hint" id="stat-3-hint"></div>
            </div>
        </div>
        <div class="stat-card" style="--i:3">
            <div class="stat-icon rose"><i class="fas fa-coins" id="stat-4-icono"></i></div>
            <div class="stat-info">
                <div class="stat-label" id="stat-4-label">Valor por generar</div>
                <div class="stat-value" id="stat-4">0</div>
                <div class="stat-hint" id="stat-4-hint"></div>
            </div>
        </div>
    </div>

    <!-- Filtros (componente "filtros": píldoras con conteo). Aplican a la sección activa -->
    <div class="filter-bar">
        <div class="filter-row">
            <div class="search-wrapper">
                <span class="search-icon"><i class="fas fa-search"></i></span>
                <input type="search" id="archivo-search" class="search-input" maxlength="60" autocomplete="off" placeholder="Buscar por nombre, banco o cuenta..." data-texto="busqueda">
            </div>
            <div class="filter-toggle-group" role="group" aria-label="Estado" data-para="archivo-filtro-estado">
                <button type="button" class="filter-toggle active" data-valor="all" aria-pressed="true">Todos <span class="count" id="arc-cnt-all"></span></button>
                <button type="button" class="filter-toggle" data-valor="generado" aria-pressed="false">Generados <span class="count" id="arc-cnt-generado"></span></button>
                <button type="button" class="filter-toggle" data-valor="pendiente" aria-pressed="false">Por generar <span class="count" id="arc-cnt-pendiente"></span></button>
                <button type="button" class="filter-toggle ap-filtro-alertas" data-valor="alertas" aria-pressed="false" id="arc-btn-alertas" hidden><i class="fas fa-shield-halved" aria-hidden="true"></i> Con alertas <span class="count" id="arc-cnt-alertas"></span></button>
            </div>
            <input type="hidden" id="archivo-filtro-estado" value="all">
            <button type="button" id="btn-clear-filters" class="btn-clear-filter" hidden><i class="fas fa-eraser"></i> Limpiar</button>
        </div>
        <div class="filter-info" id="archivos-count" aria-live="polite">0 resultados</div>
    </div>

    <!-- Listas (una por sección): las pinta archivo_plano.js; clic en la fila abre el detalle -->
    <div class="table-container" data-lista>
        <div data-lista-scroll>
            <table class="data-table" id="tabla-proveedores" data-erp-movil data-erp-movil-titulo="1">
                <thead>
                    <tr>
                        <th>Archivo</th>
                        <th>Cuenta de origen</th>
                        <th>Pagos</th>
                        <th>Aplicación</th>
                        <th>Generación</th>
                        <th>Estado</th>
                        <th class="col-acciones">Acciones</th>
                    </tr>
                </thead>
                <tbody id="tbody-proveedores"></tbody>
            </table>
            <table class="data-table" id="tabla-nomina" data-erp-movil data-erp-movil-titulo="1" hidden>
                <thead>
                    <tr>
                        <th>Archivo</th>
                        <th>Periodo</th>
                        <th>Cuenta de origen</th>
                        <th>Empleados</th>
                        <th>Aplicación</th>
                        <th>Generación</th>
                        <th>Estado</th>
                        <th class="col-acciones">Acciones</th>
                    </tr>
                </thead>
                <tbody id="tbody-nomina"></tbody>
            </table>
            <table class="data-table" id="tabla-inversiones" data-erp-movil data-erp-movil-titulo="1" hidden>
                <thead>
                    <tr>
                        <th>Archivo</th>
                        <th>Inversores</th>
                        <th>Cuenta de origen</th>
                        <th>Cuotas</th>
                        <th>Aplicación</th>
                        <th>Generación</th>
                        <th>Estado</th>
                        <th class="col-acciones">Acciones</th>
                    </tr>
                </thead>
                <tbody id="tbody-inversiones"></tbody>
            </table>
        </div>
    </div>
</div>

<!-- MODAL: NUEVO ARCHIVO PLANO -->
<!-- (01-dic) Ventana de tamaño fijo: arriba los datos del archivo en una fila;
     luego el cronograma y qué se paga; una barra con el resumen (pagos,
     proveedores y total) y los avisos; y la tabla de proveedores con 4 por
     página (paginador en el pie). No crece con la cantidad de proveedores. -->
<div id="modal-new-archivo" class="modal-overlay hidden">
    <div class="modal-box modal-box-xl ap-nuevo-box">
        <div class="modal-header">
            <div>
                <h3>Nuevo archivo plano</h3>
                <p>Arme el archivo de pagos (proveedores o nómina) a partir de un cronograma</p>
            </div>
            <button type="button" class="modal-close btn-close-new-modal" aria-label="Cerrar"><i class="fas fa-times"></i></button>
        </div>
        <div class="modal-body ap-nuevo-body">
            <form id="new-archivo-form" class="ap-nuevo" novalidate>
                <input type="hidden" name="btn_nuevo" value="1">
                <input type="hidden" name="hid_ctas_proveedor" id="hid-ctas-proveedor" value="">
                <!-- (cxp-nomina 30-nov) > 0: el archivo es de esta nómina del cronograma -->
                <input type="hidden" name="hid_id_cxp_nomina" id="hid-id-cxp-nomina" value="">

                <!-- (01-dic) Ventana de TAMAÑO FIJO: los datos del archivo, el cronograma y qué se
                     paga, una barra (resumen + avisos) y la tabla de proveedores con 4 por página
                     (paginador en el pie). Todas las filas siguen en la página y el JS solo
                     oculta las de otras páginas: la cuenta elegida de cada proveedor no se pierde. -->

                <!-- DATOS DEL ARCHIVO (cada campo con una línea de ayuda de alto fijo) -->
                <section class="ap-bloque" aria-label="Datos del archivo">
                    <div class="ap-datos-grid">
                        <div class="form-field ap-campo-cuenta">
                            <div class="label-row">
                                <label class="form-label" for="new-cta-empresa">Cuenta de origen (empresa) <span class="required">*</span></label>
                                <button type="button" class="btn-link-inline" id="btn-open-ctaemp-rapida">
                                    <i class="fas fa-plus"></i> Nueva cuenta
                                </button>
                            </div>
                            <select id="new-cta-empresa" name="sel_cta_empresa" class="form-input" title="El archivo se envía al banco de esta cuenta, y de ella sale el dinero">
                                <option value=""><?= empty($ctas_empresa_disp) ? 'No hay cuentas registradas' : 'Seleccione...' ?></option>
                                <?php foreach ($ctas_empresa_disp as $ce): ?>
                                    <option value="<?= htmlspecialchars($ce['id_empresa']) ?>:<?= htmlspecialchars($ce['cta_empresa']) ?>"
                                            data-empresa="<?= htmlspecialchars($ce['nom_empresa'] . ' · ' . $ce['id_empresa']) ?>">
                                        <?= htmlspecialchars($ce['nom_banco']) ?> — <?= htmlspecialchars($ce['cta_empresa']) ?> (<?= tipo_cuenta_txt($ce['ind_tipocuenta']) ?>)
                                    </option>
                                <?php endforeach; ?>
                            </select>
                            <span class="ap-empresa field-hint" id="new-empresa-info"></span>
                            <span class="field-error" id="err-new-cuenta-empresa"></span>
                        </div>

                        <div class="form-field">
                            <label class="form-label" for="new-fecha-aplicacion-btn">Fecha de aplicación <span class="required">*</span></label>
                            <input type="hidden" id="new-fecha-aplicacion" name="dat_fecha_aplicacion" value="<?= $fecha_sugerida ?>" data-sugerida="<?= $fecha_sugerida ?>">
                            <button type="button" class="form-input dp-trigger" id="new-fecha-aplicacion-btn"
                                    data-target="new-fecha-aplicacion" data-min="<?= $hoy ?>" data-formato="corto"
                                    title="Solo <?= $dias_pago ? htmlspecialchars(nombres_dias($dias_pago)) : 'días de pago' ?> que no sean festivo">
                                <span class="dp-trigger-texto vacio">Seleccione una fecha</span>
                                <i class="fas fa-calendar-alt"></i>
                            </button>
                            <span class="field-hint" title="Solo <?= $dias_pago ? htmlspecialchars(nombres_dias($dias_pago)) : 'días de pago' ?> que no sean festivo.">Solo <?= $dias_pago ? htmlspecialchars(nombres_dias($dias_pago)) : 'días de pago' ?> que no sean festivo.</span>
                            <span class="field-error" id="err-new-fecha"></span>
                        </div>

                        <div class="form-field">
                            <label class="form-label" for="new-nom-archivo">Nombre del archivo <span class="required">*</span></label>
                            <input type="text" id="new-nom-archivo" name="txt_nom_archivo" class="form-input" placeholder="Ej: Pagos julio" minlength="3" maxlength="30" data-texto="nombre" data-error="err-new-nombre">
                            <span class="field-hint">Entre 3 y 30 caracteres.</span>
                            <span class="field-error" id="err-new-nombre"></span>
                        </div>

                        <div class="form-field">
                            <label class="form-label" for="new-concepto">Concepto</label>
                            <input type="text" id="new-concepto" name="txt_concepto" class="form-input" placeholder="Opcional" maxlength="80" data-texto="texto">
                            <span class="field-hint" id="new-concepto-hint">Si lo deja vacío, cada pago lleva "Pago factura N cuota N".</span>
                            <span class="field-error" id="err-new-concepto"></span>
                        </div>
                    </div>
                </section>

                <!-- PAGOS A INCLUIR -->
                <section class="ap-bloque ap-bloque-pagos" aria-label="Pagos a incluir">
                    <div class="ap-pagos-grid">
                        <div class="form-field ap-campo-crono">
                            <label class="form-label" for="new-id-cronograma">Cronograma pendiente <span class="required">*</span></label>
                            <select id="new-id-cronograma" class="form-input" name="sel_id_cronograma">
                                <option value="">Seleccione...</option>
                                <?php foreach ($cronogramas_pend as $cr): ?>
                                    <option value="<?= htmlspecialchars($cr['id_cronograma']) ?>">
                                        <?= htmlspecialchars($cr['nom_cronograma']) ?> — <?= htmlspecialchars(date('d/m/Y', strtotime($cr['fec_programacion']))) ?> — $<?= number_format((float)$cr['total_a_pagar'], 0, ',', '.') ?>
                                    </option>
                                <?php endforeach; ?>
                            </select>
                            <span class="field-error" id="err-new-cronograma"></span>
                        </div>
                        <!-- (cxp-nomina 30-nov) Qué se paga en este archivo: las cuotas de proveedores
                             o una de las nóminas del cronograma. (01-dic) Ahora es un selector (antes una
                             tarjeta por opción, que hacía crecer la ventana). Lo llena archivo_plano.js -->
                        <div class="form-field ap-campo-origen">
                            <label class="form-label" for="ap-origen-sel">¿Qué se paga en este archivo?</label>
                            <select id="ap-origen-sel" class="form-input" disabled>
                                <option value="">Elija primero el cronograma</option>
                            </select>
                        </div>
                    </div>

                    <!-- Barra de alto fijo: resumen (pagos, proveedores, total) y avisos cortos -->
                    <div class="ap-barra">
                        <div id="prov-cuentas-total" class="ap-resumen" style="display:none" aria-live="polite"></div>
                        <div id="ap-avisos" class="ap-avisos" role="status"></div>
                    </div>

                    <!-- Área de alto fijo: la tabla, o el mensaje (vacío / cargando / error) en su lugar -->
                    <div class="ap-area">
                        <div id="prov-cuentas-hint" class="ap-pagos-msg vacio" role="status"></div>
                        <div id="prov-cuentas-list" class="ap-prov-tabla" style="display:none"></div>
                    </div>
                </section>
            </form>
        </div>
        <div class="modal-footer">
            <!-- (01-dic) Paginador de los proveedores (4 por página), el mismo de las otras ventanas -->
            <div class="cxpn-emp-pag-slot" id="ap-pag-slot"></div>
            <div class="ap-footer-btns">
                <button type="button" class="btn btn-secondary btn-cancel-new-modal">Cancelar</button>
                <button type="button" id="new-btn-save" class="btn btn-primary"><i class="fas fa-save"></i> Crear archivo plano</button>
            </div>
        </div>
    </div>
</div>

<!-- MODAL RÁPIDO: NUEVA CUENTA DE ORIGEN (EMPRESA) SIN SALIR DEL ARCHIVO -->
<div id="modal-ctaemp-rapida" class="modal-overlay modal-nested hidden">
    <div class="modal-box modal-box-sm">
        <div class="modal-header">
            <div>
                <h3>Nueva cuenta de la empresa</h3>
                <p>Queda seleccionada como cuenta de origen</p>
            </div>
            <button type="button" class="modal-close btn-close-ctaemp-modal" aria-label="Cerrar"><i class="fas fa-times"></i></button>
        </div>
        <div class="modal-body">
            <form id="ctaemp-rapida-form" novalidate>
                <input type="hidden" name="btn_nueva_cta_empresa" value="1">
                <div class="form-field">
                    <div class="label-row">
                        <label class="form-label" for="ctaemp-banco">Banco <span class="required">*</span></label>
                        <button type="button" class="btn-link-inline btn-open-banco-rapido" data-destino="ctaemp-banco">
                            <i class="fas fa-plus"></i> Nuevo banco
                        </button>
                    </div>
                    <select id="ctaemp-banco" name="sel_ctaemp_banco" class="form-input select-banco">
                        <option value=""><?= empty($bancos) ? 'No hay bancos registrados' : 'Seleccione...' ?></option>
                        <?php foreach ($bancos as $b): ?>
                            <option value="<?= htmlspecialchars($b['id_banco']) ?>"><?= htmlspecialchars($b['nom_banco']) ?></option>
                        <?php endforeach; ?>
                    </select>
                    <span class="field-error" id="err-ctaemp-banco"></span>
                </div>
                <div class="form-field">
                    <label class="form-label" for="ctaemp-cta">Número de Cuenta <span class="required">*</span></label>
                    <input type="text" id="ctaemp-cta" name="txt_ctaemp_cta" class="form-input" placeholder="Ej: 1234567890" minlength="10" maxlength="16" inputmode="numeric" data-texto="numero" data-error="err-ctaemp-cta">
                    <span class="field-error" id="err-ctaemp-cta"></span>
                </div>
                <div class="form-field">
                    <label class="form-label" for="ctaemp-tipocuenta">Tipo de Cuenta</label>
                    <select id="ctaemp-tipocuenta" name="sel_ctaemp_tipocuenta" class="form-input">
                        <option value="false">Ahorros</option>
                        <option value="true">Corriente</option>
                    </select>
                    <p class="field-hint">El NIT de la empresa se toma de Parámetros Generales.</p>
                </div>
            </form>
        </div>
        <div class="modal-footer">
            <button type="button" class="btn btn-secondary btn-cancel-ctaemp-modal">Cancelar</button>
            <button type="button" id="ctaemp-rapida-save" class="btn btn-primary"><i class="fas fa-save"></i> Guardar</button>
        </div>
    </div>
</div>

<!-- MODAL ANIDADO: NUEVO BANCO (lo abren los dos modales de cuenta) -->
<div id="modal-banco-rapido" class="modal-overlay modal-nested modal-nested-2 hidden">
    <div class="modal-box modal-box-sm">
        <div class="modal-header">
            <div>
                <h3>Nuevo banco</h3>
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

<!-- MODAL: EDITAR ARCHIVO PLANO -->
<div id="modal-edit-archivo" class="modal-overlay hidden">
    <div class="modal-box">
        <div class="modal-header">
            <div>
                <h3>Editar archivo plano</h3>
                <p id="edit-subtitulo">Solo se puede cambiar el nombre mientras no se haya generado</p>
            </div>
            <button type="button" class="modal-close btn-close-edit-modal" aria-label="Cerrar"><i class="fas fa-times"></i></button>
        </div>
        <div class="modal-body">
            <form id="edit-archivo-form" novalidate>
                <input type="hidden" name="btn_editar" value="1">
                <input type="hidden" name="hid_edit_id" id="edit-archivo-id" value="">
                <!-- Archivos de proveedores: la cuenta de origen no se cambia -->
                <div class="form-field" id="edit-origen-fijo">
                    <label class="form-label">Cuenta de Origen</label>
                    <input type="text" id="edit-origen-display" class="form-input" disabled="disabled">
                    <p class="field-hint">Para usar otra cuenta de origen, cree un archivo nuevo.</p>
                </div>
                <!-- Archivos de nómina e inversiones: Tesorería elige cuenta de origen y fecha -->
                <div id="edit-nomina-campos" style="display:none">
                    <p class="config-hint" id="edit-nomina-periodo"></p>
                    <div class="form-field">
                        <label class="form-label" for="edit-cta-empresa">Cuenta de Origen (Empresa) <span class="required">*</span></label>
                        <select id="edit-cta-empresa" name="sel_edit_cta_empresa" class="form-input" disabled>
                            <option value=""><?= empty($ctas_empresa_disp) ? 'No hay cuentas registradas' : 'Seleccione...' ?></option>
                            <?php foreach ($ctas_empresa_disp as $ce): ?>
                                <option value="<?= htmlspecialchars($ce['id_empresa']) ?>:<?= htmlspecialchars($ce['cta_empresa']) ?>">
                                    <?= htmlspecialchars($ce['nom_banco']) ?> — <?= htmlspecialchars($ce['cta_empresa']) ?> (<?= tipo_cuenta_txt($ce['ind_tipocuenta']) ?>)
                                </option>
                            <?php endforeach; ?>
                        </select>
                        <span class="field-error" id="err-edit-cuenta-empresa"></span>
                    </div>
                    <div class="form-field">
                        <label class="form-label">Fecha de Aplicación <span class="required">*</span></label>
                        <input type="hidden" id="edit-fecha-aplicacion" name="dat_edit_fecha_aplicacion" value="" disabled>
                        <button type="button" class="form-input dp-trigger" id="edit-fecha-aplicacion-btn"
                                data-target="edit-fecha-aplicacion" data-min="<?= $hoy ?>" data-formato="corto"
                                title="Solo <?= $dias_pago ? htmlspecialchars(nombres_dias($dias_pago)) : 'días de pago' ?> que no sean festivo">
                            <span class="dp-trigger-texto vacio">Seleccione una fecha</span>
                            <i class="fas fa-calendar-alt"></i>
                        </button>
                        <span class="field-error" id="err-edit-fecha"></span>
                    </div>
                </div>
                <div class="form-field">
                    <label class="form-label">Nombre del Archivo <span class="required">*</span></label>
                    <input type="text" id="edit-nom-archivo" name="txt_edit_nom_archivo" class="form-input" minlength="3" maxlength="30" data-texto="nombre" data-error="err-edit-nombre">
                    <span class="field-error" id="err-edit-nombre"></span>
                </div>
            </form>
        </div>
        <div class="modal-footer">
            <button type="button" class="btn btn-secondary btn-cancel-edit-modal">Cancelar</button>
            <button type="button" id="edit-btn-save" class="btn btn-primary"><i class="fas fa-save"></i> Guardar</button>
        </div>
    </div>
</div>

<!-- MODAL: ANULAR ARCHIVO DE NÓMINA / DEVOLVER ARCHIVO A FINANCIERO -->
<div id="modal-devolver-nomina" class="modal-overlay hidden">
    <div class="modal-box modal-box-sm">
        <div class="modal-header">
            <div>
                <h3 id="devolver-titulo">Devolver a Nómina</h3>
                <p id="devolver-subtitulo">El archivo vuelve al módulo que lo envió</p>
            </div>
            <button type="button" class="modal-close" id="close-devolver-modal" aria-label="Cerrar"><i class="fas fa-times"></i></button>
        </div>
        <div class="modal-body">
            <p class="config-hint">
                <i class="fas fa-info-circle"></i>
                <span id="devolver-texto">El archivo se elimina de Tesorería y los empleados vuelven a quedar
                pendientes en el módulo de Nómina, para que corrijan y lo envíen otra vez.</span>
            </p>
        </div>
        <div class="modal-footer">
            <button type="button" class="btn btn-secondary" id="cancel-devolver-modal">Cancelar</button>
            <button type="button" class="btn btn-primary" id="devolver-btn-ok"><i class="fas fa-rotate-left"></i> Devolver</button>
        </div>
    </div>
</div>

<!-- MODAL: DETALLE DE ARCHIVO PLANO -->
<!-- Arriba, fija, la ficha del archivo (estado, total y datos). Debajo, tres
     pestañas para no saturar: "Pagos" (lo incluido y la respuesta del banco
     por línea), "Seguridad" (inconsistencias de la respuesta del banco) y
     "Foto y descargas" (foto de la primera descarga y bitácora de descargas).
     Si una pestaña tiene alertas, lo muestra con una etiqueta roja.
     (01-dic) Tamaño fijo (960px): cada pestaña tiene el mismo alto y se pagina
     (4 pagos, 4 inconsistencias o 4 descargas por página). Todo lo llena
     archivo_plano.js (openDetailModal, renderSeguridadDetalle y
     activarPestanaDetalle). -->
<div id="modal-detail" class="modal-overlay hidden">
    <div class="modal-box modal-box-lg det-box">
        <div class="modal-header">
            <div><h3 id="detail-title">Detalle de archivo plano</h3><p id="detail-subtitle">Pagos incluidos y respuesta del banco</p></div>
            <button type="button" class="modal-close" id="close-detail-modal" aria-label="Cerrar"><i class="fas fa-times"></i></button>
        </div>
        <div class="modal-body det-body">
            <div id="detail-content"></div>

            <div class="det-tabs" role="tablist" aria-label="Secciones del detalle">
                <button type="button" class="det-tab active" role="tab" id="det-tab-pagos" aria-selected="true" aria-controls="det-panel-pagos" data-det-tab="pagos">
                    <i class="fas fa-list" aria-hidden="true"></i> <span id="detail-pagos-titulo">Pagos</span>
                    <span class="det-tab-count" id="det-tab-pagos-count"></span>
                </button>
                <button type="button" class="det-tab" role="tab" id="det-tab-seguridad" aria-selected="false" aria-controls="det-panel-seguridad" data-det-tab="seguridad" tabindex="-1">
                    <i class="fas fa-shield-halved" aria-hidden="true"></i> Seguridad
                    <span class="det-tab-alerta" id="det-tab-seg-alerta" hidden></span>
                </button>
                <button type="button" class="det-tab" role="tab" id="det-tab-descargas" aria-selected="false" aria-controls="det-panel-descargas" data-det-tab="descargas" tabindex="-1">
                    <i class="fas fa-camera" aria-hidden="true"></i> Foto y descargas
                    <span class="det-tab-count" id="det-tab-desc-count"></span>
                    <span class="det-tab-alerta" id="det-tab-desc-alerta" hidden></span>
                </button>
            </div>

            <!-- Pestaña 1: pagos incluidos.
                 (01-dic) Barra de una línea: respuesta del banco (izquierda) y botones
                 de alerta (derecha); debajo la tabla con 4 pagos por página. -->
            <div class="det-panel" id="det-panel-pagos" role="tabpanel" aria-labelledby="det-tab-pagos">
                <div class="det-barra">
                    <div class="det-panel-cab" id="detail-pagos-estados"></div>
                    <div id="detail-aviso-seguridad"></div>
                </div>
                <div id="detalle-pagos-list" class="det-area">
                    <div class="empty-state"><i class="fas fa-spinner fa-spin"></i><p>Cargando...</p></div>
                </div>
            </div>

            <!-- Pestaña 2: seguridad (inconsistencias de la respuesta del banco) -->
            <div class="det-panel" id="det-panel-seguridad" role="tabpanel" aria-labelledby="det-tab-seguridad" hidden>
                <div id="detail-alertas"></div>
            </div>

            <!-- Pestaña 3: foto de la primera descarga y descargas -->
            <div class="det-panel" id="det-panel-descargas" role="tabpanel" aria-labelledby="det-tab-descargas" hidden>
                <div id="detail-seguridad"></div>
            </div>
        </div>
        <div class="modal-footer">
            <!-- (01-dic) Paginador de la pestaña abierta (pagos, inconsistencias o descargas) -->
            <div class="cxpn-emp-pag-slot" id="det-pag-slot"></div>
            <div class="det-footer-btns">
                <button type="button" class="btn btn-secondary" id="close-detail-btn">Cerrar</button>
                <button type="button" id="detail-btn-download" class="btn btn-primary"><i class="fas fa-download"></i> Descargar CSV</button>
            </div>
        </div>
    </div>
</div>

<!-- MODAL: FOTO DE LA DESCARGA (se muestra después de descargar el CSV).
     Sin botón de cerrar a propósito: se sale solo con "Entendido".
     data-estado (ok | warn | bad) lo pone archivo_plano.js según la descarga. -->
<div id="modal-foto" class="modal-overlay hidden">
    <div class="modal-box modal-box-sm ap-foto-box" id="foto-box" data-estado="ok"
         role="alertdialog" aria-modal="true" aria-labelledby="foto-titulo" aria-describedby="foto-instruccion">
        <div class="modal-header">
            <div>
                <h3 id="foto-titulo">Antes de aprobar en el banco</h3>
                <p>Verifique el lote en el portal del banco antes de aprobarlo</p>
            </div>
        </div>
        <div class="modal-body ap-foto-body">
            <!-- Archivo descargado -->
            <div class="ap-foto-archivo">
                <span class="ap-foto-archivo-ico" aria-hidden="true"><i class="fas fa-file-csv"></i></span>
                <div class="ap-foto-archivo-info">
                    <small>Archivo descargado</small>
                    <b id="foto-nombre"></b>
                </div>
            </div>

            <!-- Los dos números que se comparan con el portal -->
            <section class="ap-foto-comparar" aria-labelledby="foto-instruccion">
                <p class="ap-foto-instruccion" id="foto-instruccion">
                    <i class="fas fa-scale-balanced" aria-hidden="true"></i>
                    <span>Compare estos dos números con el <strong>resumen del lote</strong> que muestra el portal del banco.</span>
                </p>
                <div class="ap-foto-kpis">
                    <div class="ap-foto-kpi">
                        <span class="ap-foto-kpi-ico" aria-hidden="true"><i class="fas fa-list-ol"></i></span>
                        <small>Cantidad de pagos</small>
                        <strong id="foto-cant">0</strong>
                    </div>
                    <div class="ap-foto-kpi">
                        <span class="ap-foto-kpi-ico" aria-hidden="true"><i class="fas fa-sack-dollar"></i></span>
                        <small>Valor total</small>
                        <strong id="foto-total">$0</strong>
                    </div>
                </div>
            </section>

            <!-- Regla: si no coinciden, no se aprueba -->
            <div class="ap-foto-regla">
                <span class="ap-foto-regla-ico" aria-hidden="true"><i class="fas fa-shield-halved"></i></span>
                <p><strong>Si no son iguales, no apruebe.</strong> Significa que alguien modificó el archivo.</p>
            </div>

            <!-- Estado de esta descarga (lo llena archivo_plano.js) -->
            <div id="foto-aviso-descarga" class="ap-foto-estado" role="status"></div>
        </div>
        <div class="modal-footer">
            <button type="button" class="btn btn-primary" id="foto-btn-ok"><i class="fas fa-check"></i> Entendido</button>
        </div>
    </div>
</div>

<!-- TOAST -->
<div id="toast" class="tcx-toast hidden" role="status" aria-live="polite"><span id="toast-message"></span></div>

<!-- CALENDARIO FLOTANTE (mismo estilo que Festivos). Solo deja elegir los días
     de pago de Parámetros de Tesorería que no sean festivo — lo arma archivo_plano.js -->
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
    <div class="dp-info" id="dp-info"></div>
    <div class="dp-leyenda">
        <span><i class="l-pago"></i>Día de pago</span>
        <span><i class="l-festivo"></i>Festivo</span>
        <span><i class="l-hoy"></i>Hoy</span>
    </div>
    <div class="dp-acciones">
        <button type="button" class="dp-accion" id="dp-hoy">Próxima fecha válida</button>
        <button type="button" class="dp-accion secundaria" id="dp-borrar">Borrar</button>
    </div>
</div>

<!-- Días de pago y festivos para el calendario (los usa el JS) -->
<script>
const archivosData = <?= json_encode([
    'proveedores' => array_map('datos_archivo', $arch_prov),
    'nomina'      => array_map('datos_archivo', $arch_nom),
    'inversiones' => array_map('datos_archivo', $arch_inv),
], JSON_HEX_TAG | JSON_HEX_APOS | JSON_HEX_QUOT | JSON_HEX_AMP) ?>;
</script>
<script type="application/json" id="calendario-pagos-json"><?= json_encode([
    'dias_pago' => $dias_pago,
    'festivos'  => (object)$festivos,
], JSON_UNESCAPED_UNICODE | JSON_HEX_TAG) ?></script>


<?php
$moduleContent = ob_get_clean();
echo $moduleContent;
?>
