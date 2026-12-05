<?php
// ========== PERSONALIZAR PÁGINA ==========
$pageTitle        = 'ERP ADSO — Tesorería';
$activeModule     = 'tescxp';
$page_title       = "ADSOERP | Historial de Pagos";
$page_description = "Pagos registrados con la respuesta del banco: proveedores, nómina e inversiones";
$page_icon        = "bi-receipt";
$page_extra_css   = ['modules/tescxp/css/tcx_pantalla.css', 'modules/tescxp/css/tcx_modales.css', 'modules/tescxp/css/pagos_tescxp.css'];
$page_extra_js    = ['modules/tescxp/js/pagos_tescxp.js'];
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
// Así nadie más puede importar la respuesta del banco ni marcar pagos como pagados o rechazados. La regla está en acceso_tesoreria.php (la misma de Bancos por
// proveedor). Va antes de cualquier acción POST.
require_once(__DIR__ . '/acceso_tesoreria.php');
if (!tescxp_exigir_lider_tesoreria($es_lider_tesoreria ?? null, 'mod-historial',
        'Historial de pagos',
        'Respuesta del banco a los pagos de proveedores, nómina e inversiones. Haga clic en un pago para ver su detalle.',
        'Solo el líder del área de Tesorería puede ver los pagos e importar la respuesta del banco.')) {
    return;
}

// ============================================================
// RESPONDER JSON
// ------------------------------------------------------------
// menu_principal.php ya imprimió el layout antes de incluir esta página:
// se descarta todo lo que haya en los buffers y se envía SOLO el JSON.
// ============================================================
if (!function_exists('responder_json')) {
    function responder_json(array $respuesta): void {
        $previo = '';
        while (ob_get_level() > 0) {
            $previo = ((string)ob_get_clean()) . $previo;
        }
        $previo = trim(strip_tags($previo));
        if ($previo !== '' && preg_match('/(fatal|error|warning|notice|deprecated|exception)/i', $previo)) {
            $respuesta['debug_salida_previa'] = substr($previo, 0, 800);
        }
        if (!headers_sent()) {
            header('Content-Type: application/json; charset=utf-8');
        }
        echo json_encode($respuesta, JSON_UNESCAPED_UNICODE | JSON_INVALID_UTF8_SUBSTITUTE);
        exit;
    }
}

// PostgreSQL devuelve los booleanos vía PDO como 't' / 'f' (o true/false).
if (!function_exists('es_verdadero')) {
    function es_verdadero($valor): bool {
        return in_array($valor, ['t', 'T', 'true', 'TRUE', '1', 1, true], true);
    }
}

// ="900123456" (formato texto para Excel) -> 900123456
function limpiar_celda($valor): string {
    $v = trim((string)$valor);
    if (preg_match('/^="(.*)"$/s', $v, $m) || preg_match('/^=([0-9A-Za-z]+)$/', $v, $m)) {
        $v = trim($m[1]);
    }
    return $v;
}

// Acepta AAAA-MM-DD o DD/MM/AAAA (si alguien guardó la respuesta desde Excel)
// Fecha de la respuesta del banco -> AAAA-MM-DD (o null si no es válida).
// Acepta AAAA-MM-DD y fechas con "/" en dos órdenes:
//   'DMY' = día/mes/año (Colombia: 26/11/2026)
//   'MDY' = mes/día/año (Estados Unidos: 11/26/2026; Excel lo deja así si
//           el computador está en inglés)
// El orden lo decide detectar_formato_fechas() mirando TODO el archivo.
function fecha_iso(string $f, string $orden = 'DMY'): ?string {
    if (preg_match('/^\d{4}-\d{2}-\d{2}$/', $f)) {
        $d = DateTime::createFromFormat('Y-m-d', $f);
        return ($d && $d->format('Y-m-d') === $f) ? $f : null;
    }
    if (preg_match('/^(\d{1,2})\/(\d{1,2})\/(\d{4})$/', $f, $m)) {
        [$dia, $mes] = $orden === 'MDY' ? [(int)$m[2], (int)$m[1]] : [(int)$m[1], (int)$m[2]];
        return checkdate($mes, $dia, (int)$m[3])
            ? sprintf('%04d-%02d-%02d', $m[3], $mes, $dia) : null;
    }
    return null;
}

// ¿Las fechas con "/" del archivo vienen día/mes o mes/día? Se decide con
// las fechas que no dejan duda (un número mayor que 12 solo puede ser el
// día): 26/11/2026 -> DMY; 11/26/2026 -> MDY. Si el archivo trae de las dos
// clases, no se adivina: devuelve null (error). Si todas son dudosas (por
// ejemplo 05/11/2026), se toma día/mes, el formato de Colombia.
function detectar_formato_fechas(array $fechas): ?string {
    $hay_dmy = false;
    $hay_mdy = false;
    foreach ($fechas as $f) {
        if (preg_match('/^(\d{1,2})\/(\d{1,2})\/\d{4}$/', (string)$f, $m)) {
            if ((int)$m[1] > 12) $hay_dmy = true;
            if ((int)$m[2] > 12) $hay_mdy = true;
        }
    }
    if ($hay_dmy && $hay_mdy) {
        return null;
    }
    return $hay_mdy ? 'MDY' : 'DMY';
}

// ============================================================
// MANEJO DE PETICIONES POST (SIEMPRE RESPONDEN CON JSON)
// ============================================================
if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    erp_validar_csrf();   // SEC-08: token de la sesión + origen
    $respuesta = ['success' => false, 'message' => '', 'errors' => []];

    // ---------- LISTA BLANCA (librería común erpadso/lib, paso 4) ----------
    // Primero se valida el FORMATO de todo lo que llega y solo después se
    // convierte con (int)/(float) o se manda a la base. Un campo vacío pasa
    // aquí: lo obligatorio lo sigue validando cada acción más abajo.
    // a) Datos que no digita el usuario (ocultos): aviso general.
    $err_formato = erp_errores_formato([
        'hid_id_pago' => ['numero', 'err-hid-pago', 'Pago no válido.'],
    ]);
    if ($err_formato) {
        http_response_code(422);
        $respuesta['message'] = reset($err_formato);
        responder_json($respuesta);
        exit;
    }

    try {
        // ---------- VER DETALLE DE UN PAGO ----------
        if (isset($_POST['btn_ver_pago'])) {
            $id_pago = trim($_POST['hid_id_pago'] ?? '');

            if ($id_pago === '' || !ctype_digit($id_pago)) {
                throw new Exception('Pago no válido.');
            }

            $get_pago_cxp->execute([':wid_pago' => (int)$id_pago]);
            $pago = $get_pago_cxp->fetch(PDO::FETCH_ASSOC);

            if (!$pago) {
                throw new Exception('El pago no existe.');
            }

            $respuesta['success'] = true;
            $respuesta['pago']    = $pago;
            responder_json($respuesta);
        }

        // ---------- APLICAR RESPUESTA DEL BANCO (CSV) ----------
        // El archivo plano que se envía al banco NO lleva factura ni cuota, así
        // que el banco identifica cada pago por su CONSECUTIVO: la posición de
        // la línea dentro del archivo (1, 2, 3...). Aquí se vuelve a leer el
        // detalle con $list_det_archivo_plano, que tiene el MISMO orden que la
        // descarga (nom_tercero, id_factura, id_cuota), y la línea N es la
        // fila N. Además se comparan documento, cuenta y valor, para no aplicar
        // la respuesta a otro pago si el orden no coincide.
        //
        // El valor del pago NUNCA se toma del archivo del banco: lo pone
        // fun_insert_pagos_cxp desde tab_det_archivo_plano.val_a_pagar.
        //
        // El tipo del archivo (PROVEEDORES / NOMINA / INVERSION) no está en el
        // encabezado: lo calcula $get_enc_archivo_plano según su tabla de detalle.
        //
        // ARCHIVOS DE NÓMINA: las líneas salen de $list_det_archivo_nomina
        // (mismo orden que la descarga), el documento es el del empleado y el
        // pago se registra con fun_insert_pagos_nomina, que deja la nómina del
        // empleado PAGADA (2) o RECHAZADA (3) en tab_nomina.
        //
        // ARCHIVOS DE INVERSIONES: igual, con $list_det_archivo_inversion; el
        // documento es el del inversor y fun_insert_pagos_inversion deja la
        // cuota PAGADA (2) o RECHAZADA (3) en tab_cuotas_inversion (Financiero).
        //
        // SEGURIDAD (tablas en tescxp_db.sql):
        // - La respuesta DEBE traer la cuenta destino y el valor de cada línea.
        // - Si la cuenta, el valor o el documento no coinciden con lo que tiene
        //   el ERP, la línea NO se da por pagada: queda en
        //   tab_inconsistencias_respuesta y se muestra como alerta roja.
        // - La suma que respondió el banco por archivo no puede superar el
        //   total de la "foto" tomada en la primera descarga.
        // - Solo se acepta respuesta de archivos que ya se descargaron.
        if (isset($_POST['btn_importar'])) {
            $filas = json_decode($_POST['hid_filas_importar'] ?? '', true);

            if (!is_array($filas) || count($filas) === 0) {
                throw new Exception('No se recibió ninguna fila para aplicar.');
            }

            $aplicadas = 0;
            $aplicadas_tipo = ['proveedores' => 0, 'nomina' => 0, 'inversiones' => 0];   // para abrir la pestaña que corresponde
            $omitidas  = [];
            $detalles  = [];   // id_archivo_plano => líneas en el orden de la descarga
            $inconsistencias = [];   // líneas con datos distintos a los del ERP (alerta roja)
            $sumas_banco     = [];   // id_archivo_plano => suma de valores que respondió el banco
            $fotos           = [];   // id_archivo_plano => foto de la primera descarga

            $stmt_inc   = $ins_inconsistencia_respuesta ?? null;
            $stmt_total = $validar_total_respuesta ?? null;
            if (!($stmt_inc instanceof PDOStatement) || !($stmt_total instanceof PDOStatement)) {
                throw new Exception('Faltan las consultas de inconsistencias en prepare_tescxp.php.');
            }

            // TODO O NADA: si una sola línea tiene un problema, NO se aplica
            // ningún pago (el usuario podría no darse cuenta de que faltó uno).
            //   Paso 1. Se revisan TODAS las líneas sin escribir nada. Cada pago
            //           válido se deja preparado en $acciones.
            //   Paso 2. Las inconsistencias (alerta roja) se guardan en su propia
            //           transacción: quedan registradas aunque no se aplique nada.
            //   Paso 3. Si no hubo ningún problema, se aplican TODOS los pagos en
            //           una sola transacción; si la base rechaza uno, rollBack de
            //           todos.
            // Orden de las fechas del archivo (día/mes o mes/día), una sola vez
            $orden_fechas = detectar_formato_fechas(array_map(
                fn($f) => limpiar_celda($f['fecha_pago'] ?? ''), $filas
            ));
            if ($orden_fechas === null) {
                throw new Exception('Las fechas de pago del archivo mezclan día/mes/año y mes/día/año. '
                    . 'Use un solo formato (mejor AAAA-MM-DD) y vuelva a importarlo.');
            }

            $acciones = [];   // pagos listos para aplicar en el paso 3
            $vistas   = [];   // "archivo|línea" ya leídas (una línea repetida es un error)

            // En el paso 1 la inconsistencia solo se anota; se guarda en el paso 2
            $registrar_inconsistencia = function (string $id_archivo, int $num_linea, string $beneficiario, string $campo,
                                                  string $val_banco, string $val_erp, string $estado) use (&$inconsistencias): void {
                $inconsistencias[] = [
                    'id_archivo_plano' => $id_archivo,
                    'linea'            => $num_linea,
                    'beneficiario'     => $beneficiario,
                    'campo'            => $campo,
                    'banco'            => $val_banco,
                    'erp'              => $val_erp,
                    'estado'           => $estado,
                ];
            };


            foreach ($filas as $f) {
                $id_archivo = limpiar_celda($f['id_archivo_plano'] ?? '');
                $consec     = limpiar_celda($f['consecutivo'] ?? '');
                $estado_txt = strtoupper(limpiar_celda($f['estado'] ?? ''));
                $id_codigo  = limpiar_celda($f['codigo_respuesta'] ?? '');
                $fec_txt    = limpiar_celda($f['fecha_pago'] ?? '');
                $doc        = limpiar_celda($f['documento_proveedor'] ?? '');
                $cuenta     = limpiar_celda($f['cuenta_destino'] ?? '');
                $valor      = limpiar_celda($f['valor_a_pagar'] ?? '');

                $etiqueta = "Archivo {$id_archivo} / línea {$consec}";

                // Cuenta y valor son obligatorios: sin ellos no se puede comprobar
                // que el banco pagó lo mismo que el ERP mandó a pagar.
                if ($cuenta === '' || $valor === '') {
                    $omitidas[] = "{$etiqueta}: la respuesta del banco no trae la cuenta destino o el valor; no se puede verificar el pago.";
                    continue;
                }

                if (!ctype_digit($id_archivo) || !ctype_digit($consec) || (int)$consec < 1) {
                    $omitidas[] = "{$etiqueta}: ID de archivo o consecutivo no válido.";
                    continue;
                }

                // La misma línea dos veces en la respuesta: no se sabe cuál vale
                $clave_vista = (int)$id_archivo . '|' . (int)$consec;
                if (isset($vistas[$clave_vista])) {
                    $omitidas[] = "{$etiqueta}: la línea aparece repetida en la respuesta del banco.";
                    continue;
                }
                $vistas[$clave_vista] = true;

                // 2 = APROBADO, 3 = RECHAZADO (1 = PENDIENTE no llega en una respuesta)
                $estados = ['APROBADO' => 2, 'RECHAZADO' => 3];
                if (!isset($estados[$estado_txt])) {
                    $omitidas[] = "{$etiqueta}: el estado '{$estado_txt}' no es APROBADO ni RECHAZADO.";
                    continue;
                }
                $estado_pago = $estados[$estado_txt];

                // id_codigo VARCHAR(10), obligatorio también en los aprobados
                if ($id_codigo === '' || strlen($id_codigo) > 10) {
                    $omitidas[] = "{$etiqueta}: falta el código de respuesta del banco o supera 10 caracteres.";
                    continue;
                }
                // Lista blanca (librería común): el código se guarda en el pago
                if (!erp_texto_valido($id_codigo, 'sigla')) {
                    $omitidas[] = "{$etiqueta}: " . erp_msg_lista_blanca('El código de respuesta', 'sigla');
                    continue;
                }

                $fec_pago = $fec_txt === '' ? date('Y-m-d') : fecha_iso($fec_txt, $orden_fechas);
                if ($fec_pago === null) {
                    $omitidas[] = "{$etiqueta}: la fecha de pago '{$fec_txt}' no es válida (use AAAA-MM-DD, DD/MM/AAAA o MM/DD/AAAA).";
                    continue;
                }

                // Detalle del archivo, una sola consulta por archivo. Primero se
                // mira de qué es (proveedores, nómina o inversiones).
                if (!isset($detalles[$id_archivo])) {
                    $get_enc_archivo_plano->execute([':wid_archivo_plano' => (int)$id_archivo]);
                    $enc_imp = $get_enc_archivo_plano->fetch(PDO::FETCH_ASSOC);
                    $tipo    = $enc_imp ? (string)$enc_imp['tipo_archivo'] : '';

                    if ($tipo === 'NOMINA') {
                        $list_det_archivo_nomina->execute([':wid_archivo_plano' => (int)$id_archivo]);
                        $lineas = $list_det_archivo_nomina->fetchAll(PDO::FETCH_ASSOC);
                    } elseif ($tipo === 'INVERSION') {
                        $list_det_archivo_inversion->execute([':wid_archivo_plano' => (int)$id_archivo]);
                        $lineas = $list_det_archivo_inversion->fetchAll(PDO::FETCH_ASSOC);
                    } elseif ($enc_imp) {
                        $list_det_archivo_plano->execute([':wid_archivo_plano' => (int)$id_archivo]);
                        $lineas = $list_det_archivo_plano->fetchAll(PDO::FETCH_ASSOC);
                    } else {
                        $lineas = [];
                    }
                    $detalles[$id_archivo] = ['tipo' => $tipo, 'lineas' => $lineas];
                    $fotos[$id_archivo]    = $enc_imp ? [
                        'generado'  => es_verdadero($enc_imp['ind_generado']),
                        'cant'      => $enc_imp['cant_lineas_gen'],
                        'total'     => $enc_imp['val_total_gen'],
                    ] : null;
                }
                $es_nomina    = $detalles[$id_archivo]['tipo'] === 'NOMINA';
                $es_inversion = $detalles[$id_archivo]['tipo'] === 'INVERSION';
                $detalle      = $detalles[$id_archivo]['lineas'];

                if (empty($detalle)) {
                    $omitidas[] = "{$etiqueta}: el archivo plano {$id_archivo} no existe o no tiene pagos.";
                    continue;
                }

                // Un archivo que nunca se descargó no pudo llegar al banco
                if (empty($fotos[$id_archivo]['generado'])) {
                    $omitidas[] = "{$etiqueta}: el archivo plano {$id_archivo} nunca se descargó; el banco no pudo haberlo recibido.";
                    continue;
                }

                $linea = $detalle[(int)$consec - 1] ?? null;
                if (!$linea) {
                    $omitidas[] = "{$etiqueta}: el archivo plano solo tiene " . count($detalle) . " línea(s).";
                    continue;
                }

                // Documento y cuenta del beneficiario: proveedor, empleado o inversor
                if ($es_nomina) {
                    $doc_linea    = trim((string)$linea['id_empleado']);
                    $cuenta_linea = trim((string)$linea['num_cuenta']);
                } elseif ($es_inversion) {
                    $doc_linea    = trim((string)$linea['id_inversor']);
                    $cuenta_linea = trim((string)$linea['num_cuenta']);
                } else {
                    $doc_linea    = trim((string)$linea['id_proveedor']);
                    $cuenta_linea = trim((string)$linea['cta_proveedor']);
                }

                // Control cruzado: la línea N del ERP debe ser el mismo pago que
                // respondió el banco. Si algo no coincide, puede que alguien haya
                // modificado el archivo antes de subirlo: la línea NO se da por
                // pagada y queda como INCONSISTENCIA (alerta roja), no como una
                // simple fila omitida.
                $beneficiario = (string)($linea['nom_empleado'] ?? $linea['nom_inversor'] ?? $linea['nom_tercero'] ?? '');
                $valor_erp    = number_format((float)$linea['val_a_pagar'], 0, '', '');
                // Lista blanca (librería común) en las celdas del banco: un dato con
                // caracteres no permitidos también es INCONSISTENCIA (alerta roja),
                // pero a la base de datos solo llega el aviso, no el texto tal cual.
                $fmt_malo   = 'FORMATO NO VÁLIDO';
                $cuenta_ok  = erp_texto_valido($cuenta, 'numero');
                $valor_ok   = erp_texto_valido($valor, 'decimal') && is_numeric($valor);
                $doc_ok     = erp_texto_valido($doc, 'documento');

                if ($valor_ok) {
                    $sumas_banco[$id_archivo] = ($sumas_banco[$id_archivo] ?? 0) + (float)$valor;
                }

                $hay_inconsistencia = false;
                if (!$cuenta_ok || $cuenta !== $cuenta_linea) {
                    $registrar_inconsistencia($id_archivo, (int)$consec, $beneficiario, 'CUENTA', $cuenta_ok ? $cuenta : $fmt_malo, $cuenta_linea, $estado_txt);
                    $hay_inconsistencia = true;
                }
                if (!$valor_ok || abs((float)$valor - (float)$linea['val_a_pagar']) > 0.5) {
                    $registrar_inconsistencia($id_archivo, (int)$consec, $beneficiario, 'VALOR', $valor_ok ? $valor : $fmt_malo, $valor_erp, $estado_txt);
                    $hay_inconsistencia = true;
                }
                if ($doc !== '' && (!$doc_ok || $doc !== $doc_linea)) {
                    $registrar_inconsistencia($id_archivo, (int)$consec, $beneficiario, 'DOCUMENTO', $doc_ok ? $doc : $fmt_malo, $doc_linea, $estado_txt);
                    $hay_inconsistencia = true;
                }
                if ($hay_inconsistencia) {
                    continue;
                }

                // ---------- LÍNEA DE NÓMINA ----------
                if ($es_nomina) {
                    $clave_nom = [
                        ':wid_archivo_plano' => (int)$id_archivo,
                        ':wano_nomina'       => (int)$linea['ano_nomina'],
                        ':wmes_nomina'       => (int)$linea['mes_nomina'],
                        ':wval_periodo'      => (int)$linea['val_periodo'],
                        ':wid_empleado'      => $linea['id_empleado'],
                    ];
                    $check_pago_nomina_de_linea->execute($clave_nom);
                    $previo = $check_pago_nomina_de_linea->fetch(PDO::FETCH_ASSOC);

                    if ($previo && (int)$previo['estado_pago'] !== 1) {
                        $ya = (int)$previo['estado_pago'] === 2 ? 'APROBADO' : 'RECHAZADO';
                        $omitidas[] = "{$etiqueta}: ya tiene respuesta registrada ({$ya}).";
                        continue;
                    }

                    // Se aplica en el paso 3, solo si TODO está bien
                    $acciones[] = [
                        'tipo'     => 'nomina',
                        'etiqueta' => "{$etiqueta} (nómina de {$linea['nom_empleado']})",
                        'stmt'     => $previo ? $upd_estado_pago_nomina : $ins_pago_nomina,
                        'params'   => $previo
                            ? [':wid_pago_nomina' => (int)$previo['id_pago_nomina'], ':westado_pago' => $estado_pago, ':wid_codigo' => $id_codigo]
                            : $clave_nom + [':wfec_pago' => $fec_pago, ':westado_pago' => $estado_pago, ':wid_codigo' => $id_codigo],
                    ];
                    continue;
                }

                // ---------- LÍNEA DE INVERSIONES ----------
                if ($es_inversion) {
                    $clave_inv = [
                        ':wid_archivo_plano' => (int)$id_archivo,
                        ':wid_proyecto'      => $linea['id_proyecto'],
                        ':wid_inversor'      => $linea['id_inversor'],
                        ':wid_cuota'         => (int)$linea['id_cuota'],
                    ];
                    $check_pago_inversion_de_linea->execute($clave_inv);
                    $previo = $check_pago_inversion_de_linea->fetch(PDO::FETCH_ASSOC);

                    if ($previo && (int)$previo['estado_pago'] !== 1) {
                        $ya = (int)$previo['estado_pago'] === 2 ? 'APROBADO' : 'RECHAZADO';
                        $omitidas[] = "{$etiqueta}: ya tiene respuesta registrada ({$ya}).";
                        continue;
                    }

                    // Se aplica en el paso 3, solo si TODO está bien
                    $acciones[] = [
                        'tipo'     => 'inversiones',
                        'etiqueta' => "{$etiqueta} (inversión {$linea['id_proyecto']} cuota {$linea['id_cuota']} de {$linea['nom_inversor']})",
                        'stmt'     => $previo ? $upd_estado_pago_inversion : $ins_pago_inversion,
                        'params'   => $previo
                            ? [':wid_pago_inversion' => (int)$previo['id_pago_inversion'], ':westado_pago' => $estado_pago, ':wid_codigo' => $id_codigo]
                            : $clave_inv + [':wfec_pago' => $fec_pago, ':westado_pago' => $estado_pago, ':wid_codigo' => $id_codigo],
                    ];
                    continue;
                }

                // ¿Esa línea ya tiene respuesta? Si está PENDIENTE (1) se actualiza;
                // si ya está resuelta, se omite (archivo importado dos veces).
                $check_pago_de_linea->execute([
                    ':wid_archivo_plano' => (int)$id_archivo,
                    ':wid_factura'       => (int)$linea['id_factura'],
                    ':wid_cuota'         => (int)$linea['id_cuota'],
                ]);
                $previo = $check_pago_de_linea->fetch(PDO::FETCH_ASSOC);

                if ($previo && (int)$previo['estado_pago'] !== 1) {
                    $ya = (int)$previo['estado_pago'] === 2 ? 'APROBADO' : 'RECHAZADO';
                    $omitidas[] = "{$etiqueta}: ya tiene respuesta registrada ({$ya}).";
                    continue;
                }

                // Se aplica en el paso 3, solo si TODO está bien
                $acciones[] = [
                    'tipo'     => 'proveedores',
                    'etiqueta' => "{$etiqueta} (factura {$linea['id_factura']}, cuota {$linea['id_cuota']})",
                    'stmt'     => $previo ? $upd_estado_pago_cxp : $ins_pago_cxp,
                    'params'   => $previo
                        ? [':wid_pago' => (int)$previo['id_pago'], ':westado_pago' => $estado_pago, ':wid_codigo' => $id_codigo]
                        : [
                            ':wid_archivo_plano' => (int)$id_archivo,
                            ':wid_factura'       => (int)$linea['id_factura'],
                            ':wid_cuota'         => (int)$linea['id_cuota'],
                            ':wfec_pago'         => $fec_pago,
                            ':westado_pago'      => $estado_pago,
                            ':wid_codigo'        => $id_codigo,
                        ],
                ];
            }

            // ---------- PASO 2: GUARDAR LAS INCONSISTENCIAS ----------
            // En su propia transacción, para que la alerta roja quede registrada
            // aunque no se aplique ningún pago. Aquí también se compara la suma
            // que respondió el banco con la "foto" (fun_validar_total_respuesta):
            // si el banco respondió por más dinero, la función guarda la
            // inconsistencia TOTAL.
            $pdo->beginTransaction();
            foreach ($inconsistencias as $inc) {
                $stmt_inc->execute([
                    ':wid_archivo_plano' => (int)$inc['id_archivo_plano'],
                    ':wnum_linea'        => (int)$inc['linea'],
                    ':wnom_beneficiario' => $inc['beneficiario'],
                    ':wnom_campo'        => $inc['campo'],
                    ':wval_banco'        => $inc['banco'],
                    ':wval_erp'          => $inc['erp'],
                    ':westado_respuesta' => $inc['estado'],
                ]);
            }
            foreach ($sumas_banco as $id_arch => $suma) {
                $stmt_total->execute([
                    ':wid_archivo_plano' => (int)$id_arch,
                    ':wsuma_banco'       => number_format($suma, 0, '.', ''),
                ]);
                if ($stmt_total->fetchColumn() !== false) {
                    $inconsistencias[] = [
                        'id_archivo_plano' => (string)$id_arch,
                        'linea'            => 0,
                        'beneficiario'     => '(todo el archivo)',
                        'campo'            => 'TOTAL',
                        'banco'            => number_format($suma, 0, '', ''),
                        'erp'              => number_format((float)($fotos[$id_arch]['total'] ?? 0), 0, '', ''),
                    ];
                }
            }
            $pdo->commit();

            // ¿Algún problema? Entonces NO se aplica ningún pago
            if (!empty($omitidas) || !empty($inconsistencias)) {
                $respuesta['success']         = false;
                $respuesta['aplicadas']       = 0;
                $respuesta['omitidas']        = $omitidas;
                $respuesta['inconsistencias'] = $inconsistencias;
                $respuesta['message']         = 'No se aplicó ningún pago: la respuesta del banco tiene '
                    . (count($omitidas) + count($inconsistencias)) . ' problema(s). Corríjalos y vuelva a importar el archivo completo.';
                responder_json($respuesta);
            }

            if (empty($acciones)) {
                throw new Exception('No se recibió ninguna fila para aplicar.');
            }

            // ---------- PASO 3: APLICAR TODOS LOS PAGOS ----------
            // Una sola transacción: si la base rechaza un pago, rollBack de
            // TODOS y se informa cuál falló.
            $pdo->beginTransaction();
            foreach ($acciones as $accion) {
                try {
                    $accion['stmt']->execute($accion['params']);
                } catch (Throwable $e) {
                    $pdo->rollBack();
                    $respuesta['success']   = false;
                    $respuesta['aplicadas'] = 0;
                    $respuesta['omitidas']  = [$accion['etiqueta'] . ': ' . erp_limpiar_error_pg($e)];
                    $respuesta['message']   = 'No se aplicó ningún pago: la base de datos rechazó una línea. Corríjala y vuelva a importar el archivo completo.';
                    responder_json($respuesta);
                }
                $aplicadas++;
                $aplicadas_tipo[$accion['tipo']]++;
            }
            // (04-dic) Al confirmar, la base genera el comprobante contable de los
            // pagos aprobados (un trigger diferido por archivo plano). Si no lo puede
            // armar (falta una cuenta en Parámetros › Cuentas PUC, un empleado no está
            // en Terceros...), el COMMIT falla y no se aplica ningún pago.
            try {
                $pdo->commit();
            } catch (Throwable $e) {
                if ($pdo->inTransaction()) $pdo->rollBack();
                $respuesta['success']   = false;
                $respuesta['aplicadas'] = 0;
                $respuesta['omitidas']  = ['Comprobante contable: ' . erp_limpiar_error_pg($e)];
                $respuesta['message']   = 'No se aplicó ningún pago: no se pudo generar el comprobante contable. Corrija lo indicado y vuelva a importar el archivo completo.';
                responder_json($respuesta);
            }

            $respuesta['success']         = true;
            $respuesta['aplicadas']       = $aplicadas;
            $respuesta['aplicadas_tipo']  = $aplicadas_tipo;
            $respuesta['omitidas']        = [];
            $respuesta['inconsistencias'] = [];
            $respuesta['message']         = "Se registraron los {$aplicadas} pago(s) de la respuesta del banco. "
                                          . "El comprobante contable de los aprobados quedó en Comprobantes Contables, pendiente por enviar.";
            responder_json($respuesta);
        }

        $respuesta['message'] = 'Acción no válida.';
        responder_json($respuesta);

    } catch (Throwable $e) {
        if (isset($pdo) && $pdo instanceof PDO && $pdo->inTransaction()) {
            $pdo->rollBack();
        }
        $mensaje = erp_limpiar_error_pg($e);   // librería común: mensaje claro, detalle técnico al log
        $respuesta['message'] = $mensaje;
        responder_json($respuesta);
    }
}

// ============================================================
// CARGAR TABLA (SOLO PARA LA VISTA INICIAL)
// ============================================================
// $list_pagos_cxp trae estado_pago numérico (1, 2, 3) y nom_estado_pago
// ('PENDIENTE', 'APROBADO', 'RECHAZADO'); la vista usa el nombre.
// Tres secciones: pagos de proveedores (tab_pagos_cxp), de nómina
// (tab_pagos_nomina) y de inversiones (tab_pagos_inversion). Los id_pago de
// las tablas se repiten, así que cada fila lleva una clave única
// (CXP-12 / NOM-12 / INV-12) para el detalle en el JS.
$list_pagos_cxp->execute();
$pagos_prov = [];
foreach ($list_pagos_cxp->fetchAll(PDO::FETCH_ASSOC) as $p) {
    $p['tipo_pago'] = 'CXP';
    $p['clave']     = 'CXP-' . (int)$p['id_pago'];
    $pagos_prov[] = $p;
}
$pagos_nom = [];
if (isset($list_pagos_nomina) && $list_pagos_nomina instanceof PDOStatement) {
    $list_pagos_nomina->execute();
    foreach ($list_pagos_nomina->fetchAll(PDO::FETCH_ASSOC) as $p) {
        $p['clave'] = 'NOM-' . (int)$p['id_pago'];
        $pagos_nom[] = $p;
    }
}
$pagos_inv = [];
if (isset($list_pagos_inversion) && $list_pagos_inversion instanceof PDOStatement) {
    $list_pagos_inversion->execute();
    foreach ($list_pagos_inversion->fetchAll(PDO::FETCH_ASSOC) as $p) {
        $p['clave'] = 'INV-' . (int)$p['id_pago'];
        $pagos_inv[] = $p;
    }
}
$pagos = array_merge($pagos_prov, $pagos_nom, $pagos_inv);   // para el detalle en el JS (pagosData)

// ============================================================
// TOTALES POR ESTADO (por sección)
// ============================================================
function totales_pagos(array $lista): array {
    $t = ['total' => count($lista), 'APROBADO' => 0, 'PENDIENTE' => 0, 'RECHAZADO' => 0, 'valor' => 0.0];
    foreach ($lista as $p) {
        $e = (string)$p['nom_estado_pago'];
        if (isset($t[$e])) $t[$e]++;
        if ($e === 'APROBADO') $t['valor'] += (float)$p['val_pago'];
    }
    return $t;
}
$tot_prov = totales_pagos($pagos_prov);
$tot_nom  = totales_pagos($pagos_nom);
$tot_inv  = totales_pagos($pagos_inv);

// ============================================================
// INICIO DEL HTML
// ============================================================
ob_start();
?>

<div id="mod-historial" class="app-view active tcx-pantalla" data-lista-fija>

    <!-- ENCABEZADO -->
    <div class="module-header">
        <div class="module-header-text">
            <h1>Historial de pagos</h1>
            <p>Respuesta del banco a los pagos de proveedores, nómina e inversiones. Haga clic en un pago para ver su detalle.</p>
        </div>
        <div class="module-header-acciones">
            <button type="button" id="btn-import-historial" class="btn btn-primary"><i class="fas fa-upload"></i> Importar respuesta del banco</button>
            <input type="file" id="csv-input" accept=".csv,text/csv" hidden>
        </div>
    </div>

    <!-- SECCIONES (la importación sirve para las tres: cada línea se aplica según su archivo plano) -->
    <div class="ap-tabs" role="tablist" aria-label="Tipo de pago">
        <button type="button" class="ap-tab active" role="tab" aria-selected="true" data-tab="proveedores">
            <i class="fas fa-truck"></i> Proveedores
            <span class="ap-tab-count"><?= $tot_prov['total'] ?></span>
        </button>
        <button type="button" class="ap-tab" role="tab" aria-selected="false" data-tab="nomina">
            <i class="fas fa-users"></i> Nómina
            <span class="ap-tab-count"><?= $tot_nom['total'] ?></span>
            <?php if ($tot_nom['RECHAZADO'] > 0): ?>
                <span class="ap-tab-alerta" title="Pagos de nómina que el banco rechazó: Gestión Humana debe corregir la cuenta y reenviarlos"><?= $tot_nom['RECHAZADO'] ?> rechazado<?= $tot_nom['RECHAZADO'] !== 1 ? 's' : '' ?></span>
            <?php endif; ?>
        </button>
        <button type="button" class="ap-tab" role="tab" aria-selected="false" data-tab="inversiones">
            <i class="fas fa-hand-holding-dollar"></i> Inversiones
            <span class="ap-tab-count"><?= $tot_inv['total'] ?></span>
            <?php if ($tot_inv['RECHAZADO'] > 0): ?>
                <span class="ap-tab-alerta" title="Pagos de inversiones que el banco rechazó: Financiero debe corregir la cuenta del inversor y reenviarlos"><?= $tot_inv['RECHAZADO'] ?> rechazado<?= $tot_inv['RECHAZADO'] !== 1 ? 's' : '' ?></span>
            <?php endif; ?>
        </button>
    </div>

    <!-- Indicadores de la sección activa: los calcula pagos_tescxp.js sobre todos sus pagos -->
    <div class="stats-grid">
        <div class="stat-card" style="--i:0">
            <div class="stat-icon blue"><i class="fas fa-receipt" id="stat-total-icono"></i></div>
            <div class="stat-info">
                <div class="stat-label" id="stat-total-label">Total pagos</div>
                <div class="stat-value" id="stat-total">0</div>
                <div class="stat-hint" id="stat-total-hint">Con respuesta registrada</div>
            </div>
        </div>
        <div class="stat-card" style="--i:1">
            <div class="stat-icon green"><i class="fas fa-circle-check"></i></div>
            <div class="stat-info">
                <div class="stat-label">Aprobados</div>
                <div class="stat-value" id="stat-aprobados">0</div>
                <div class="stat-hint" id="stat-aprobados-hint">Descontaron saldo</div>
            </div>
        </div>
        <div class="stat-card" style="--i:2">
            <div class="stat-icon rose"><i class="fas fa-circle-xmark"></i></div>
            <div class="stat-info">
                <div class="stat-label">Rechazados</div>
                <div class="stat-value" id="stat-rechazados">0</div>
                <div class="stat-hint">Se deben corregir y reenviar</div>
            </div>
        </div>
        <div class="stat-card" style="--i:3">
            <div class="stat-icon amber"><i class="fas fa-coins"></i></div>
            <div class="stat-info">
                <div class="stat-label">Valor aprobado</div>
                <div class="stat-value" id="stat-valor">$0</div>
                <div class="stat-hint">Pagado por el banco</div>
            </div>
        </div>
    </div>

    <!-- Filtros (componente "filtros": píldoras con conteo) -->
    <div class="filter-bar">
        <div class="filter-row">
            <div class="search-wrapper">
                <span class="search-icon"><i class="fas fa-search"></i></span>
                <input type="search" id="pago-search" class="search-input" maxlength="80" autocomplete="off" placeholder="Buscar por pago, factura, proveedor o código del banco..." data-texto="busqueda">
            </div>
            <div class="filter-toggle-group" role="group" aria-label="Estado" data-para="pago-filtro-estado">
                <button type="button" class="filter-toggle active" data-valor="all" aria-pressed="true">Todos <span class="count" id="pag-cnt-all"></span></button>
                <button type="button" class="filter-toggle" data-valor="APROBADO" aria-pressed="false">Aprobados <span class="count" id="pag-cnt-APROBADO"></span></button>
                <button type="button" class="filter-toggle" data-valor="PENDIENTE" aria-pressed="false">Pendientes <span class="count" id="pag-cnt-PENDIENTE"></span></button>
                <button type="button" class="filter-toggle" data-valor="RECHAZADO" aria-pressed="false">Rechazados <span class="count" id="pag-cnt-RECHAZADO"></span></button>
            </div>
            <input type="hidden" id="pago-filtro-estado" value="all">
            <div class="filter-dates">
                <label for="fec-desde">Desde</label>
                <input type="date" id="fec-desde" class="filter-date-input" aria-label="Fecha de pago desde" title="Desde">
                <label for="fec-hasta">Hasta</label>
                <span class="filter-dates-sep" aria-hidden="true">–</span>
                <input type="date" id="fec-hasta" class="filter-date-input" aria-label="Fecha de pago hasta" title="Hasta">
            </div>
            <button type="button" id="btn-clear-filters" class="btn-clear-filter" hidden><i class="fas fa-eraser"></i> Limpiar</button>
        </div>
        <div class="filter-info" id="pagos-count" aria-live="polite">0 resultados</div>
    </div>

    <!-- Listas (una por sección): las pinta pagos_tescxp.js; clic en la fila abre el detalle -->
    <div class="table-container" data-lista>
        <div data-lista-scroll>
            <table class="data-table" id="tabla-proveedores" data-seccion="proveedores" data-erp-movil data-erp-movil-titulo="2">
                <thead>
                    <tr>
                        <th>Pago</th>
                        <th>Factura / cuota</th>
                        <th>Archivo plano</th>
                        <th>Fecha de pago</th>
                        <th class="text-center">Valor</th>
                        <th>Respuesta del banco</th>
                        <th>Estado</th>
                    </tr>
                </thead>
                <tbody id="tbody-proveedores"></tbody>
            </table>
            <table class="data-table" id="tabla-nomina" data-seccion="nomina" data-erp-movil data-erp-movil-titulo="2" hidden>
                <thead>
                    <tr>
                        <th>Pago</th>
                        <th>Empleado</th>
                        <th>Periodo</th>
                        <th>Archivo plano</th>
                        <th>Fecha de pago</th>
                        <th class="text-center">Valor</th>
                        <th>Respuesta del banco</th>
                        <th>Estado</th>
                    </tr>
                </thead>
                <tbody id="tbody-nomina"></tbody>
            </table>
            <table class="data-table" id="tabla-inversiones" data-seccion="inversiones" data-erp-movil data-erp-movil-titulo="2" hidden>
                <thead>
                    <tr>
                        <th>Pago</th>
                        <th>Inversor</th>
                        <th>Proyecto / cuota</th>
                        <th>Archivo plano</th>
                        <th>Fecha de pago</th>
                        <th class="text-center">Valor</th>
                        <th>Respuesta del banco</th>
                        <th>Estado</th>
                    </tr>
                </thead>
                <tbody id="tbody-inversiones"></tbody>
            </table>
        </div>
    </div>
</div>

<!-- MODAL: IMPORTAR RESPUESTA DEL BANCO
     (01-dic) Tamaño fijo: la tabla muestra 5 pagos por página. -->
<!-- Lo que le importa a quien aplica: qué archivo cargó, cuántos pagos
     quedan aprobados y rechazados (y por cuánto), qué filas tienen error y
     el detalle por beneficiario. La explicación técnica de las columnas va
     plegada al final ("¿Qué debe traer el archivo?"). Todo lo llena
     pagos_tescxp.js (renderImportacion). -->
<div id="modal-import" class="modal-overlay hidden">
    <div class="modal-box imp-box">
        <div class="modal-header">
            <div>
                <h3>Importar respuesta del banco</h3>
                <p id="import-subtitle">Revise los pagos antes de aplicarlos</p>
            </div>
            <button type="button" class="modal-close" id="close-import-modal" aria-label="Cerrar"><i class="fas fa-times"></i></button>
        </div>
        <div class="modal-body imp-body">
            <form id="import-form" class="imp-form" novalidate>
                <input type="hidden" name="btn_importar" value="1">
                <input type="hidden" name="hid_filas_importar" id="hid-filas-importar" value="">

                <!-- Archivo cargado. (01-dic) La ayuda «¿Qué debe traer el archivo?» va aquí y se
                     abre como panel flotante: ya no empuja la ventana hacia abajo. -->
                <div class="imp-archivo">
                    <span class="imp-archivo-ico" aria-hidden="true"><i class="fas fa-file-csv"></i></span>
                    <div class="imp-archivo-info">
                        <small>Respuesta del banco</small>
                        <b id="import-nombre-archivo">—</b>
                    </div>
                    <span class="imp-archivo-filas" id="import-total"></span>
                    <details class="imp-ayuda">
                        <summary><i class="fas fa-circle-question" aria-hidden="true"></i> ¿Qué debe traer el archivo?</summary>
                        <p>Las columnas <strong>ID Archivo Plano</strong>, <strong>Consecutivo</strong> (número de línea del pago en el archivo plano),
                        <strong>Estado</strong> (APROBADO o RECHAZADO), <strong>Código Respuesta</strong> y <strong>Fecha Pago</strong>.
                        Se verifica que documento, cuenta y valor coincidan con la línea del archivo plano. Si esa línea ya tiene respuesta, se omite.</p>
                    </details>
                </div>

                <!-- Resumen: aprobados, rechazados y errores -->
                <div class="imp-resumen">
                    <div class="imp-kpi ok">
                        <span class="imp-kpi-ico" aria-hidden="true"><i class="fas fa-circle-check"></i></span>
                        <div>
                            <small>Aprobados</small>
                            <b id="import-aprobados">0</b>
                            <em id="import-aprobados-valor">$0</em>
                        </div>
                    </div>
                    <div class="imp-kpi bad">
                        <span class="imp-kpi-ico" aria-hidden="true"><i class="fas fa-circle-xmark"></i></span>
                        <div>
                            <small>Rechazados</small>
                            <b id="import-rechazados">0</b>
                            <em id="import-rechazados-valor">$0</em>
                        </div>
                    </div>
                    <div class="imp-kpi" id="import-kpi-errores">
                        <span class="imp-kpi-ico" aria-hidden="true"><i class="fas fa-triangle-exclamation"></i></span>
                        <div>
                            <small>Con errores</small>
                            <b id="import-invalidas">0</b>
                            <em id="import-errores-txt">Todo el archivo es válido</em>
                        </div>
                    </div>
                </div>

                <!-- Pagos del archivo: 5 por página (primero los que tienen error); paginador en el pie -->
                <div id="import-filas-list" class="imp-tabla"></div>
            </form>
        </div>
        <div class="modal-footer">
            <!-- (01-dic) Paginador de los pagos del archivo. Lo que va a pasar al aplicar
                 («Se aplicarán N pagos…») ahora va en el subtítulo de la ventana. -->
            <div class="cxpn-emp-pag-slot" id="imp-pag-slot"></div>
            <div class="pg-footer-btns">
                <button type="button" class="btn btn-secondary" id="cancel-import-modal">Cancelar</button>
                <button type="button" id="import-btn-apply" class="btn btn-primary" disabled>
                    <i class="fas fa-check"></i> <span id="import-btn-texto">Aplicar pagos</span>
                </button>
            </div>
        </div>
    </div>
</div>

<!-- MODAL: DETALLE DEL PAGO
     (01-dic) Franja con el estado (y el motivo si se rechazó), el beneficiario
     con el valor y los datos en tarjetas. Alto fijo. Lo llena openDetailModal. -->
<div id="modal-detail" class="modal-overlay hidden">
    <div class="modal-box pg-det-box">
        <div class="modal-header">
            <div>
                <h3 id="detail-title">Detalle del pago</h3>
                <p id="detail-subtitle">Respuesta del banco para este pago</p>
            </div>
            <button type="button" class="modal-close" id="close-detail-modal" aria-label="Cerrar"><i class="fas fa-times"></i></button>
        </div>
        <div class="modal-body">
            <div id="detail-content"></div>
        </div>
        <div class="modal-footer">
            <button type="button" class="btn btn-secondary" id="close-detail-btn">Cerrar</button>
        </div>
    </div>
</div>

<!-- MODAL: LA IMPORTACIÓN NO SE APLICÓ (todo o nada) -->
<!-- Si una sola línea tiene un problema no se aplica ningún pago: aquí se
     listan TODOS los problemas para corregirlos. Cada dato que no coincide
     con el ERP va en una tarjeta "El banco dice / El ERP tiene" (quedan
     registrados); los demás problemas, en una lista. Lo llena
     pagos_tescxp.js (mostrarAlertaInconsistencias). -->
<div id="modal-alerta-inc" class="modal-overlay hidden">
    <div class="modal-box modal-box-lg inc-box" role="alertdialog" aria-modal="true"
         aria-labelledby="inc-titulo" aria-describedby="inc-intro">
        <div class="modal-header">
            <div>
                <h3 id="inc-titulo">No se aplicó ningún pago</h3>
                <p>La importación se detuvo para proteger los pagos</p>
            </div>
        </div>
        <div class="modal-body inc-body">
            <!-- Qué pasó -->
            <div class="inc-intro" id="inc-intro">
                <span class="inc-intro-ico" aria-hidden="true"><i class="fas fa-ban"></i></span>
                <div>
                    <b>Ningún pago del archivo quedó aplicado</b>
                    <span>Basta con que una línea tenga un problema para que no se aplique ninguno.
                    Corrija lo que aparece abajo y vuelva a importar el archivo completo.</span>
                </div>
            </div>

            <!-- (01-dic) Las dos clases de problema en pestañas, cada una paginada
                 (4 datos o 6 problemas por página): la ventana mide siempre lo mismo -->
            <div class="inc-tabs" role="tablist">
                <button type="button" class="inc-tab activa" role="tab" data-inc-tab="datos" id="inc-tab-datos" aria-selected="true">
                    <i class="fas fa-code-compare" aria-hidden="true"></i> Datos que no coinciden <span class="inc-tab-cnt" id="inc-cnt-datos">0</span>
                </button>
                <button type="button" class="inc-tab" role="tab" data-inc-tab="otros" id="inc-tab-otros" aria-selected="false">
                    <i class="fas fa-list-ul" aria-hidden="true"></i> Otros problemas <span class="inc-tab-cnt" id="inc-cnt-otros">0</span>
                </button>
            </div>

            <!-- Datos que no coinciden con el ERP -->
            <section id="alerta-inc-bloque" class="inc-seccion" data-inc-panel="datos">
                <div class="inc-aviso" title="Puede que alguien haya modificado el archivo plano antes de subirlo al banco. Avise al jefe de Tesorería. Estas diferencias quedaron registradas con su usuario, fecha y hora: puede consultarlas en Archivo plano, en el detalle del archivo.">
                    <i class="fas fa-shield-halved" aria-hidden="true"></i>
                    <p id="alerta-inc-resumen"><span id="alerta-inc-titulo">Datos que no coinciden con el ERP</span> · puede que alguien haya modificado el archivo plano antes de subirlo al banco. <strong>Avise al jefe de Tesorería.</strong></p>
                </div>
                <div class="inc-lista" id="alerta-inc-lista"></div>
                <p class="inc-nota"><i class="fas fa-clock-rotate-left" aria-hidden="true"></i>
                    Quedaron registradas con su usuario, fecha y hora: puede consultarlas en Archivo plano, en el detalle del archivo.</p>
            </section>

            <!-- Otros problemas (formato, líneas repetidas o ya respondidas…) -->
            <section id="alerta-otros-bloque" class="inc-seccion" data-inc-panel="otros" hidden>
                <p class="inc-otros-titulo" id="alerta-otros-titulo">Otros problemas</p>
                <ul class="inc-otros" id="alerta-otros-lista"></ul>
            </section>
        </div>
        <div class="modal-footer">
            <div class="cxpn-emp-pag-slot" id="inc-pag-slot"></div>
            <button type="button" class="btn btn-primary" id="alerta-inc-btn-ok"><i class="fas fa-check"></i> Entendido</button>
        </div>
    </div>
</div>

<!-- TOAST -->
<div id="toast" class="tcx-toast hidden" role="status" aria-live="polite"><span id="toast-message"></span></div>

<script>
// Datos completos para el detalle y los totales filtrados
const pagosData = <?= json_encode($pagos, JSON_UNESCAPED_UNICODE | JSON_HEX_TAG) ?>;
</script>

<?php
$moduleContent = ob_get_clean();
echo $moduleContent;
?>
