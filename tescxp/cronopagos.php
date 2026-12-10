<?php
// ========== PERSONALIZAR PÁGINA ==========
$pageTitle        = 'ERP ADSO — Tesorería';
$activeModule     = 'tescxp';
$page_title       = "ADSOERP | Cronograma de Pagos";
$page_description = "Programación de pagos: cuotas de facturas y nóminas por pagar";
$page_icon        = "bi-calendar2-check";
$page_extra_css   = ['modules/tescxp/css/tcx_pantalla.css', 'modules/tescxp/css/tcx_modales.css', 'modules/tescxp/css/cronopagos.css'];
$page_extra_js    = ['modules/tescxp/js/cronopagos.js'];
$page_erp_ui      = ['modales', 'indicadores', 'filtros', 'paginador', 'lista_fija', 'movil', 'botones', 'orden'];   // GUIA_PANTALLAS_ERP §2
$show_welcome     = false;
// ==========================================

if (!defined('INCLUDE_MENU_PRINCIPAL')) {
    header("Location: menu_principal.php");
    exit();
}

require_once('prepare_tescxp.php');

// ============================================================
// DÍAS DE PAGO (Parámetros de Tesorería) Y FESTIVOS
// ------------------------------------------------------------
// fec_diapago1..3 usan 1 = lunes ... 6 = sábado, igual que
// date('N') de PHP (1 = lunes ... 7 = domingo).
// ============================================================
const NOMBRES_DIA_PAGO = [
    1 => 'Lunes', 2 => 'Martes', 3 => 'Miércoles',
    4 => 'Jueves', 5 => 'Viernes', 6 => 'Sábado', 7 => 'Domingo',
];

$list_pmtros_tescxp->execute();
$pmtros_crono = $list_pmtros_tescxp->fetch(PDO::FETCH_ASSOC) ?: [];

$dias_pago = array_values(array_unique(array_filter(
    array_map('intval', [
        $pmtros_crono['fec_diapago1'] ?? 0,
        $pmtros_crono['fec_diapago2'] ?? 0,
        $pmtros_crono['fec_diapago3'] ?? 0,
    ]),
    fn($d) => $d >= 1 && $d <= 6
)));
sort($dias_pago);

$dias_pago_texto = $dias_pago
    ? implode(' · ', array_map(fn($d) => NOMBRES_DIA_PAGO[$d], $dias_pago))
    : '';

// Mapa 'YYYY-MM-DD' => nombre del festivo
$list_festivos->execute();
$festivos_map = [];
foreach ($list_festivos->fetchAll(PDO::FETCH_ASSOC) as $fst) {
    $festivos_map[$fst['fecha']] = $fst['nom_festivo'];
}

/**
 * Devuelve null si la fecha es válida para programar pagos,
 * o el mensaje de error si no lo es.
 */
function validar_fecha_pago(string $fecha, array $dias_pago, array $festivos_map): ?string {
    $dt = DateTime::createFromFormat('!Y-m-d', $fecha);
    if (!$dt || $dt->format('Y-m-d') !== $fecha) {
        return 'La fecha de programación no es válida.';
    }
    if (empty($dias_pago)) {
        return 'No hay días de pago configurados en Parámetros de Tesorería.';
    }
    $dia = (int)$dt->format('N');
    if (!in_array($dia, $dias_pago, true)) {
        $permitidos = implode(', ', array_map(fn($d) => NOMBRES_DIA_PAGO[$d], $dias_pago));
        return 'El ' . mb_strtolower(NOMBRES_DIA_PAGO[$dia]) . ' no es día de pago. Días permitidos: ' . $permitidos . '.';
    }
    if (isset($festivos_map[$fecha])) {
        return 'La fecha es festivo (' . $festivos_map[$fecha] . '). Elija otro día de pago.';
    }
    return null;
}

/**
 * Devuelve true si el cronograma ya fue pagado (cerrado).
 * Se cierra cuando el banco ya respondió todas sus cuotas, aunque algunas
 * hayan sido rechazadas (ver fun_cerrar_cronograma_procesado).
 * Un cronograma pagado no se puede editar ni eliminar.
 */
function cronograma_pagado(PDOStatement $get_estado_cronograma, int $id_cronograma): bool {
    $get_estado_cronograma->execute([':wid_cronograma' => $id_cronograma]);   // prepare_tescxp.php §15
    $estado = $get_estado_cronograma->fetchColumn();
    return $estado === 't' || $estado === true;
}

// (09-dic) Lee las notas crédito elegidas a mano por cuota. Entrada (JSON):
//   {"idf:idc": {"notas": [{"id_devolucion": 4, "id_conformidad": 5, "valor": 40000}, ...]}, ...}
// Devuelve ["idf:idc" => [[...nota...], ...]] o null si algo no tiene el formato.
// Los saldos y que la nota sea del proveedor los valida la base (fun_aplicar_nc_compro).
function nc_leer_seleccion(string $json): ?array {
    $datos = json_decode($json, true);
    if (!is_array($datos)) return null;
    $salida = [];
    foreach ($datos as $clave => $cuota) {
        if (!preg_match('/^(\d{1,8}:\d{1,2}|x)$/', (string)$clave) || !is_array($cuota) || !isset($cuota['notas']) || !is_array($cuota['notas'])) return null;
        $notas = [];
        foreach ($cuota['notas'] as $n) {
            if (!is_array($n)) return null;
            $dev  = (string)($n['id_devolucion']  ?? '');
            $conf = (string)($n['id_conformidad'] ?? '');
            $val  = (string)($n['valor']          ?? '');
            if (!preg_match('/^\d{1,6}$/', $dev) || !preg_match('/^\d{1,8}$/', $conf) || !preg_match('/^\d{1,11}$/', $val)) return null;
            if ((int)$val > 0) {
                $notas[] = ['id_devolucion' => (int)$dev, 'id_conformidad' => (int)$conf, 'valor' => (int)$val];
            }
        }
        $salida[(string)$clave] = $notas;
    }
    return $salida;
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
        'hid_id_cronograma'     => ['numero', 'err-hid-crono', 'Cronograma no válido.'],
        'hid_edit_id'           => ['numero', 'err-hid-crono', 'Cronograma no válido.'],
        'hid_del_id'            => ['numero', 'err-hid-crono', 'Cronograma no válido.'],
        'hid_det_id_cronograma' => ['numero', 'err-hid-crono', 'Datos de la cuota no válidos.'],
        'hid_det_id_factura'    => ['numero', 'err-hid-crono', 'Datos de la cuota no válidos.'],
        'hid_det_id_cuota'      => ['numero', 'err-hid-crono', 'Datos de la cuota no válidos.'],
        'hid_det_id_cxp_nomina' => ['numero', 'err-hid-crono', 'Nómina no válida.'],
        'hid_nom_id_cronograma' => ['numero', 'err-hid-crono', 'Cronograma no válido.'],
        'sel_id_cxp_nomina'     => ['numero', 'err-hid-crono', 'Seleccione una nómina válida.'],
    ]);
    if ($err_formato) {
        http_response_code(422);
        $respuesta['message'] = reset($err_formato);
        echo json_encode($respuesta);
        exit;
    }
    // b) Campos del formulario: el error sale debajo de cada campo.
    $err_formato = erp_errores_formato([
        'txt_nom_cronograma'      => ['nombre', 'err-new-nombre', erp_msg_lista_blanca('El nombre del cronograma', 'nombre')],
        'txt_edit_nom_cronograma' => ['nombre', 'err-edit-nombre', erp_msg_lista_blanca('El nombre del cronograma', 'nombre')],
    ]);
    // Fechas (AAAA-MM-DD): la lista blanca no trae tipo fecha.
    foreach (['txt_fec_programacion' => 'err-new-fecha', 'txt_edit_fec_programacion' => 'err-edit-fecha', 'hid_edit_fec_original' => 'err-edit-fecha'] as $campo_fecha => $id_err_fecha) {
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
        // ---------- OBTENER DETALLE DE UN CRONOGRAMA (para el modal de detalle) ----------
        if (isset($_POST['btn_ver_detalle'])) {
            $id_cronograma = (int)($_POST['hid_id_cronograma'] ?? 0);
            if ($id_cronograma <= 0) {
                throw new Exception('Cronograma no válido.');
            }

            $list_det_cronopagos->execute([':wid_cronograma' => $id_cronograma]);
            $detalle = $list_det_cronopagos->fetchAll(PDO::FETCH_ASSOC);

            // (cxp-nomina 30-nov) Nóminas programadas en el cronograma y, si sigue
            // pendiente, las que se le pueden agregar
            $list_nominas_de_cronograma->execute([':wid_cronograma' => $id_cronograma]);
            $nominas = $list_nominas_de_cronograma->fetchAll(PDO::FETCH_ASSOC);

            $disponibles = [];
            if (!cronograma_pagado($get_estado_cronograma, $id_cronograma)) {
                $list_cxp_nomina_por_programar->execute();
                $disponibles = $list_cxp_nomina_por_programar->fetchAll(PDO::FETCH_ASSOC);
            }

            // (09-dic) Notas crédito aplicadas en las cuotas del cronograma
            $list_nc_de_cronograma->execute([':wid_cronograma' => $id_cronograma]);

            $respuesta['success']             = true;
            $respuesta['detalle']             = $detalle;
            $respuesta['notas_credito']       = $list_nc_de_cronograma->fetchAll(PDO::FETCH_ASSOC);
            $respuesta['nominas']             = $nominas;
            $respuesta['nominas_disponibles'] = $disponibles;
            echo json_encode($respuesta);
            exit;
        }

        // ---------- NUEVO CRONOGRAMA ----------
        if (isset($_POST['btn_nuevo'])) {
            $nom_cronograma   = trim($_POST['txt_nom_cronograma']  ?? '');
            $fec_programacion = trim($_POST['txt_fec_programacion'] ?? '');
            $cuotas_raw       = $_POST['hid_cuotas_seleccionadas']  ?? '';
            $nominas_raw      = $_POST['hid_nominas_seleccionadas'] ?? '';   // (cxp-nomina 30-nov) "id,id,..."

            $errores = [];

            if (strlen($nom_cronograma) < 3 || strlen($nom_cronograma) > 30) {
                $errores['err-new-nombre'] = 'El nombre debe tener entre 3 y 30 caracteres.';
            }
            $hoy = date('Y-m-d');
            if (empty($fec_programacion)) {
                $errores['err-new-fecha'] = 'La fecha de programación es obligatoria.';
            } elseif ($fec_programacion < $hoy) {
                $errores['err-new-fecha'] = 'La fecha de programación no puede ser anterior a hoy.';
            } elseif (($err_fecha = validar_fecha_pago($fec_programacion, $dias_pago, $festivos_map)) !== null) {
                $errores['err-new-fecha'] = $err_fecha;
            }

            // Decodificar las cuotas seleccionadas: "id_factura:id_cuota,id_factura:id_cuota,..."
            // Cada parte se valida como 'numero' ANTES de convertirla: (int)"12abc" daría 12.
            $cuotas_seleccionadas = [];
            if (!is_string($cuotas_raw)) {
                $cuotas_raw = '';
            }
            if ($cuotas_raw !== '') {
                foreach (explode(',', $cuotas_raw) as $par) {
                    [$idf, $idc] = array_pad(explode(':', $par, 2), 2, '');
                    if ($idf === '' || $idc === '' || !erp_texto_valido($idf, 'numero') || !erp_texto_valido($idc, 'numero')) {
                        $errores['err-new-cuotas'] = 'Una de las cuotas seleccionadas no es válida. Recargue la página.';
                        break;
                    }
                    if ((int)$idf > 0 && (int)$idc > 0) {
                        $cuotas_seleccionadas[] = [(int)$idf, (int)$idc];
                    }
                }
            }
            // Nóminas por pagar seleccionadas: "id_cxp_nomina,id_cxp_nomina,..."
            // Igual que las cuotas: un id con otro formato es error, no se ignora.
            $nominas_seleccionadas = [];
            if (!is_string($nominas_raw)) {
                $nominas_raw = '';
            }
            if ($nominas_raw !== '' && !isset($errores['err-new-cuotas'])) {
                foreach (explode(',', $nominas_raw) as $idn) {
                    $idn = trim($idn);
                    if ($idn === '' || !erp_texto_valido($idn, 'numero')) {
                        $errores['err-new-cuotas'] = 'Una de las nóminas seleccionadas no es válida. Recargue la página.';
                        break;
                    }
                    if ((int)$idn > 0) {
                        $nominas_seleccionadas[] = (int)$idn;
                    }
                }
            }
            $nominas_seleccionadas = array_values(array_unique($nominas_seleccionadas));

            // (09-dic) Notas crédito elegidas a mano por cuota:
            // {"idf:idc": {"modo":"M","notas":[{"id_devolucion":..,"id_conformidad":..,"valor":..}]}}
            // Las cuotas que no aparecen van con la sugerencia automática (la calcula la base).
            $notas_cuotas = [];
            $notas_raw    = $_POST['hid_notas_cuotas'] ?? '';
            if (is_string($notas_raw) && $notas_raw !== '' && !isset($errores['err-new-cuotas'])) {
                $notas_cuotas = nc_leer_seleccion($notas_raw);
                if ($notas_cuotas === null) {
                    $errores['err-new-cuotas'] = 'Las notas crédito elegidas no son válidas. Vuelva a elegirlas.';
                    $notas_cuotas = [];
                }
            }

            if (empty($cuotas_seleccionadas) && empty($nominas_seleccionadas) && !isset($errores['err-new-cuotas'])) {
                $errores['err-new-cuotas'] = 'Seleccione al menos una cuota o una nómina para el cronograma.';
            }

            if (!empty($errores)) {
                $respuesta['errors'] = $errores;
                echo json_encode($respuesta);
                exit;
            }

            // Encabezado + cuotas en UNA sola llamada (fun_crear_cronograma),
            // dentro de una transacción: si una cuota falla, rollBack y no
            // queda nada creado.
            $pdo->beginTransaction();
            $crear_cronograma->execute([
                ':wnom_cronograma'   => $nom_cronograma,
                ':wfec_programacion' => $fec_programacion,
                ':wcuotas'           => json_encode(array_map(
                    function ($c) use ($notas_cuotas) {
                        $cuota = ['id_factura' => $c[0], 'id_cuota' => $c[1]];
                        $clave = $c[0] . ':' . $c[1];
                        if (isset($notas_cuotas[$clave])) {        // (09-dic) notas elegidas a mano
                            $cuota['modo']  = 'M';
                            $cuota['notas'] = $notas_cuotas[$clave];
                        }
                        return $cuota;
                    },
                    $cuotas_seleccionadas
                )),
                ':wnominas'          => json_encode(array_map(
                    fn($n) => ['id_cxp_nomina' => $n],
                    $nominas_seleccionadas
                )),
            ]);
            $pdo->commit();

            $partes = [];
            if ($cuotas_seleccionadas)  $partes[] = count($cuotas_seleccionadas) . ' cuota(s)';
            if ($nominas_seleccionadas) $partes[] = count($nominas_seleccionadas) . ' nómina(s)';
            $respuesta['success'] = true;
            $respuesta['message'] = 'Cronograma creado correctamente con ' . implode(' y ', $partes) . '.';
            echo json_encode($respuesta);
            exit;
        }

        // ---------- (09-dic) CAMBIAR LAS NOTAS CRÉDITO DE UNA CUOTA ----------
        if (isset($_POST['btn_cambiar_notas'])) {
            $id_cronograma = (int)($_POST['hid_nc_cronograma'] ?? 0);
            $id_factura    = (int)($_POST['hid_nc_factura']    ?? 0);
            $id_cuota      = (int)($_POST['hid_nc_cuota']      ?? 0);
            $modo          = ($_POST['hid_nc_modo'] ?? 'A') === 'M' ? 'M' : 'A';
            if ($id_cronograma <= 0 || $id_factura <= 0 || $id_cuota <= 0) {
                throw new Exception('La cuota no es válida. Recargue la página.');
            }
            $notas = [];
            if ($modo === 'M') {
                $sel = nc_leer_seleccion(json_encode(['x' => ['notas' => json_decode((string)($_POST['hid_nc_notas'] ?? '[]'), true)]]));
                if ($sel === null) {
                    throw new Exception('Las notas crédito elegidas no son válidas. Vuelva a elegirlas.');
                }
                $notas = $sel['x'] ?? [];
            }
            $pdo->beginTransaction();
            $cambiar_nc_cronograma->execute([
                ':wid_cronograma' => $id_cronograma,
                ':wid_factura'    => $id_factura,
                ':wid_cuota'      => $id_cuota,
                ':wmodo'          => $modo,
                ':wnotas'         => json_encode($notas),
            ]);
            $total = (float)$cambiar_nc_cronograma->fetchColumn();
            $pdo->commit();
            $respuesta['success'] = true;
            $respuesta['message'] = $total > 0
                ? 'Notas crédito actualizadas: se descuentan $' . number_format($total, 0, ',', '.') . ' de la cuota.'
                : 'La cuota quedó sin notas crédito.';
            echo json_encode($respuesta);
            exit;
        }

        // ---------- EDITAR CRONOGRAMA (nombre y fecha) ----------
        if (isset($_POST['btn_editar'])) {
            $id_cronograma    = (int)($_POST['hid_edit_id']             ?? 0);
            $nom_cronograma   = trim($_POST['txt_edit_nom_cronograma']  ?? '');
            $fec_programacion = trim($_POST['txt_edit_fec_programacion'] ?? '');
            $fec_original     = trim($_POST['hid_edit_fec_original']    ?? '');

            $errores = [];

            if ($id_cronograma <= 0) {
                $errores['err-edit-nombre'] = 'Cronograma no válido.';
            }

            // Un cronograma ya pagado no se puede editar
            if ($id_cronograma > 0 && cronograma_pagado($get_estado_cronograma, $id_cronograma)) {
                $respuesta['message'] = 'El cronograma ya fue pagado y no se puede editar.';
                echo json_encode($respuesta);
                exit;
            }

            if (strlen($nom_cronograma) < 3 || strlen($nom_cronograma) > 30) {
                $errores['err-edit-nombre'] = 'El nombre debe tener entre 3 y 30 caracteres.';
            }
            if (empty($fec_programacion)) {
                $errores['err-edit-fecha'] = 'La fecha de programación es obligatoria.';
            } elseif ($fec_programacion !== $fec_original) {
                // Solo se valida si la fecha cambió (igual que el trigger):
                // así se puede renombrar un cronograma viejo sin problema.
                if ($fec_programacion < date('Y-m-d')) {
                    $errores['err-edit-fecha'] = 'La fecha de programación no puede ser anterior a hoy.';
                } elseif (($err_fecha = validar_fecha_pago($fec_programacion, $dias_pago, $festivos_map)) !== null) {
                    $errores['err-edit-fecha'] = $err_fecha;
                }
            }

            if (!empty($errores)) {
                $respuesta['errors'] = $errores;
                echo json_encode($respuesta);
                exit;
            }

            $upd_enc_cronopagos->execute([
                ':wid_cronograma'    => $id_cronograma,
                ':wnom_cronograma'   => $nom_cronograma,
                ':wfec_programacion' => $fec_programacion,
            ]);

            $respuesta['success'] = true;
            $respuesta['message'] = 'Cronograma actualizado correctamente.';
            echo json_encode($respuesta);
            exit;
        }

        // ---------- ELIMINAR CRONOGRAMA ----------
        if (isset($_POST['btn_eliminar'])) {
            $id_cronograma = (int)($_POST['hid_del_id'] ?? 0);
            if ($id_cronograma <= 0) {
                throw new Exception('Cronograma no válido.');
            }

            // Un cronograma ya pagado no se puede eliminar
            if (cronograma_pagado($get_estado_cronograma, $id_cronograma)) {
                throw new Exception('El cronograma ya fue pagado y no se puede eliminar.');
            }

            $del_enc_cronopagos->execute([':wid_cronograma' => $id_cronograma]);

            $respuesta['success'] = true;
            $respuesta['message'] = 'Cronograma eliminado correctamente.';
            echo json_encode($respuesta);
            exit;
        }

        // ---------- ELIMINAR LÍNEA DE DETALLE DEL CRONOGRAMA ----------
        if (isset($_POST['btn_eliminar_detalle'])) {
            $id_cronograma = (int)($_POST['hid_det_id_cronograma'] ?? 0);
            $id_factura    = (int)($_POST['hid_det_id_factura']    ?? 0);
            $id_cuota      = (int)($_POST['hid_det_id_cuota']      ?? 0);

            if ($id_cronograma <= 0 || $id_factura <= 0 || $id_cuota <= 0) {
                throw new Exception('Datos de la cuota no válidos.');
            }

            // No se quitan cuotas de un cronograma que ya fue pagado
            if (cronograma_pagado($get_estado_cronograma, $id_cronograma)) {
                throw new Exception('El cronograma ya fue pagado y no se pueden quitar cuotas.');
            }

            $del_det_cronopagos->execute([
                ':wid_cronograma' => $id_cronograma,
                ':wid_factura'    => $id_factura,
                ':wid_cuota'      => $id_cuota,
            ]);

            $respuesta['success'] = true;
            $respuesta['message'] = 'Cuota eliminada del cronograma correctamente.';
            echo json_encode($respuesta);
            exit;
        }

        // ---------- AGREGAR UNA NÓMINA A UN CRONOGRAMA PENDIENTE ----------
        // (cxp-nomina 30-nov) La nómina llega cuando el cronograma ya existe:
        // se puede sumar a uno pendiente en vez de crear otro.
        if (isset($_POST['btn_agregar_nomina'])) {
            $id_cronograma = (int)($_POST['hid_nom_id_cronograma'] ?? 0);
            $id_cxp_nomina = (int)($_POST['sel_id_cxp_nomina']     ?? 0);

            if ($id_cronograma <= 0) {
                throw new Exception('Cronograma no válido.');
            }
            if ($id_cxp_nomina <= 0) {
                throw new Exception('Seleccione la nómina que va a programar.');
            }
            if (cronograma_pagado($get_estado_cronograma, $id_cronograma)) {
                throw new Exception('El cronograma ya fue pagado: no admite más pagos.');
            }

            $ins_det_cronopagos_nomina->execute([
                ':wid_cronograma' => $id_cronograma,
                ':wid_cxp_nomina' => $id_cxp_nomina,
            ]);

            $respuesta['success'] = true;
            $respuesta['message'] = 'Nómina agregada al cronograma. Ya puede generar su archivo plano.';
            echo json_encode($respuesta);
            exit;
        }

        // ---------- QUITAR UNA NÓMINA DEL CRONOGRAMA ----------
        // Solo si no tiene archivo plano y no es el último pago del cronograma.
        if (isset($_POST['btn_eliminar_detalle_nomina'])) {
            $id_cronograma = (int)($_POST['hid_det_id_cronograma'] ?? 0);
            $id_cxp_nomina = (int)($_POST['hid_det_id_cxp_nomina'] ?? 0);

            if ($id_cronograma <= 0 || $id_cxp_nomina <= 0) {
                throw new Exception('Datos de la nómina no válidos.');
            }
            if (cronograma_pagado($get_estado_cronograma, $id_cronograma)) {
                throw new Exception('El cronograma ya fue pagado y no se pueden quitar pagos.');
            }

            $del_det_cronopagos_nomina->execute([
                ':wid_cronograma' => $id_cronograma,
                ':wid_cxp_nomina' => $id_cxp_nomina,
            ]);

            $respuesta['success'] = true;
            $respuesta['message'] = 'Nómina quitada del cronograma. Vuelve a quedar por programar.';
            echo json_encode($respuesta);
            exit;
        }

        // Si no se reconoce ninguna acción
        $respuesta['message'] = 'Acción no válida.';
        echo json_encode($respuesta);
        exit;

    } catch (Exception $e) {
        if ($pdo->inTransaction()) $pdo->rollBack();
        $mensaje = erp_limpiar_error_pg($e);   // librería común: mensaje claro, detalle técnico al log
        $respuesta['message'] = $mensaje;
        echo json_encode($respuesta);
        exit;
    }
}

// ============================================================
// CARGAR DATOS PARA LA VISTA INICIAL
// ============================================================
$list_enc_cronopagos->execute();
$cronogramas = $list_enc_cronopagos->fetchAll(PDO::FETCH_ASSOC);

$list_cuotas_pendientes->execute();
$cuotas_pendientes = $list_cuotas_pendientes->fetchAll(PDO::FETCH_ASSOC);

// (09-dic) Notas crédito por aplicar (de Compras) y si se pueden elegir a mano
$list_notas_credito_por_aplicar->execute();
$notas_credito = $list_notas_credito_por_aplicar->fetchAll(PDO::FETCH_ASSOC);
$get_nc_manual->execute();
$fila_nc   = $get_nc_manual->fetch(PDO::FETCH_ASSOC);   // fetch y no fetchColumn: PDO devuelve FALSE si el parámetro está apagado
$nc_manual = ($fila_nc === false) ? true : !in_array($fila_nc['ind_nc_manual'], [false, 'f', 'false', 0, '0'], true);   // sin parámetros: se permite

// (cxp-nomina 30-nov) Nóminas recibidas de Gestión Humana que aún no están en un cronograma
$list_cxp_nomina_por_programar->execute();
$nominas_por_programar = $list_cxp_nomina_por_programar->fetchAll(PDO::FETCH_ASSOC);

const MESES_CORTO_NOM = [1 => 'Ene', 'Feb', 'Mar', 'Abr', 'May', 'Jun', 'Jul', 'Ago', 'Sep', 'Oct', 'Nov', 'Dic'];
function periodo_nomina_txt(array $n): string {
    return (MESES_CORTO_NOM[(int)$n['mes_nomina']] ?? $n['mes_nomina']) . ' ' . (int)$n['ano_nomina']
         . ' · ' . ((int)$n['val_periodo'] === 1 ? '1.ª quincena' : '2.ª quincena');
}

// ============================================================
// INICIO DEL HTML
// ============================================================
ob_start();
?>

<div id="mod-cronograma" class="app-view active tcx-pantalla" data-lista-fija>

    <!-- ENCABEZADO -->
    <div class="module-header">
        <div class="module-header-text">
            <h1>Cronograma de pagos</h1>
            <p>Agrupe cuotas de facturas y nóminas por pagar para programar su pago. Haga clic en un cronograma para ver lo que incluye.</p>
        </div>
        <div class="module-header-acciones">
            <button type="button" id="btn-add-crono" class="btn btn-primary"><i class="fas fa-plus"></i> Nuevo cronograma</button>
        </div>
    </div>

    <!-- Indicadores: los calcula cronopagos.js sobre todos los cronogramas -->
    <div class="stats-grid">
        <div class="stat-card" style="--i:0">
            <div class="stat-icon blue"><i class="fas fa-calendar-alt"></i></div>
            <div class="stat-info">
                <div class="stat-label">Total cronogramas</div>
                <div class="stat-value" id="stat-total">0</div>
                <div class="stat-hint">Programados</div>
            </div>
        </div>
        <div class="stat-card" style="--i:1">
            <div class="stat-icon amber"><i class="fas fa-clock"></i></div>
            <div class="stat-info">
                <div class="stat-label">Pendientes</div>
                <div class="stat-value" id="stat-pendientes">0</div>
                <div class="stat-hint">Esperan la respuesta del banco</div>
            </div>
        </div>
        <div class="stat-card" style="--i:2">
            <div class="stat-icon green"><i class="fas fa-check-circle"></i></div>
            <div class="stat-info">
                <div class="stat-label">Pagados</div>
                <div class="stat-value" id="stat-pagados">0</div>
                <div class="stat-hint" id="stat-pagados-hint">El banco ya respondió</div>
            </div>
        </div>
        <div class="stat-card" style="--i:3">
            <div class="stat-icon rose"><i class="fas fa-coins"></i></div>
            <div class="stat-info">
                <div class="stat-label">Por pagar</div>
                <div class="stat-value" id="stat-programado">$0</div>
                <div class="stat-hint">De los cronogramas pendientes</div>
            </div>
        </div>
    </div>

    <!-- Filtros (componente "filtros": píldoras con conteo). Solo aplican a la vista Tabla -->
    <div class="filter-bar">
        <div class="filter-row">
            <div class="search-wrapper">
                <span class="search-icon"><i class="fas fa-search"></i></span>
                <input type="search" id="crono-search" class="search-input" maxlength="60" autocomplete="off" placeholder="Buscar por nombre o número de cronograma..." data-texto="busqueda">
            </div>
            <div class="filter-toggle-group" role="group" aria-label="Estado" data-para="crono-filtro-estado">
                <button type="button" class="filter-toggle active" data-valor="all" aria-pressed="true">Todos <span class="count" id="cro-cnt-all"></span></button>
                <button type="button" class="filter-toggle" data-valor="pendiente" aria-pressed="false">Pendientes <span class="count" id="cro-cnt-pendiente"></span></button>
                <button type="button" class="filter-toggle" data-valor="pagado" aria-pressed="false">Pagados <span class="count" id="cro-cnt-pagado"></span></button>
            </div>
            <input type="hidden" id="crono-filtro-estado" value="all">
            <button type="button" id="btn-clear-filters" class="btn-clear-filter" hidden><i class="fas fa-eraser"></i> Limpiar</button>
        </div>
        <div class="filter-info" id="cronos-count" aria-live="polite">0 resultados</div>
    </div>

    <!-- TOGGLE DE VISTA -->
    <div class="view-toggle-group" role="group" aria-label="Vista">
        <button type="button" class="view-toggle active" data-view="tabla" aria-pressed="true"><i class="fas fa-table"></i> Tabla</button>
        <button type="button" class="view-toggle" data-view="calendario" aria-pressed="false"><i class="fas fa-calendar-days"></i> Calendario</button>
    </div>

    <!-- VISTA: TABLA (la pinta cronopagos.js; clic en la fila abre el detalle; el paginador agrega su pie) -->
    <div id="view-tabla" class="view-pane active" data-lista>
        <div class="table-container" data-lista-flex>
            <div data-lista-scroll>
                <table id="cronos-table" class="data-table" data-erp-movil data-erp-movil-titulo="1">
                    <thead>
                        <tr>
                            <th>Cronograma</th>
                            <th>Fecha programada</th>
                            <th>Pagos</th>
                            <th class="text-center">Total a pagar</th>
                            <th>Archivo plano</th>
                            <th>Avance del pago</th>
                            <th>Estado</th>
                            <th class="col-acciones">Acciones</th>
                        </tr>
                    </thead>
                    <tbody id="cronos-tbody"></tbody>
                </table>
            </div>
        </div>
    </div>
    <!-- /VISTA: TABLA -->

    <!-- VISTA: CALENDARIO -->
    <div id="view-calendario" class="view-pane">
        <div class="cal-shell">

            <!-- Panel del día seleccionado -->
            <aside class="cal-side">
                <div>
                    <span class="cal-side-day" id="cal-sel-day">—</span>
                    <span class="cal-side-weekday" id="cal-sel-weekday"></span>
                    <span class="cal-side-month" id="cal-sel-month"></span>
                </div>

                <div class="cal-side-events">
                    <span class="cal-side-label">Cronogramas del día</span>
                    <ul class="cal-side-list" id="cal-side-list"></ul>
                </div>

                <button type="button" class="cal-side-action" id="cal-side-detail" disabled="disabled">
                    <span>Ver detalle del día</span>
                    <i class="fas fa-circle-plus"></i>
                </button>
            </aside>

            <!-- Rejilla del mes -->
            <div class="cal-main">
                <div class="cal-year-nav">
                    <button type="button" id="cal-prev-year" class="cal-arrow" title="Año anterior"><i class="fas fa-chevron-left"></i></button>
                    <h3 id="cal-year-label">—</h3>
                    <button type="button" id="cal-next-year" class="cal-arrow" title="Año siguiente"><i class="fas fa-chevron-right"></i></button>
                </div>

                <div class="cal-months" id="cal-months"></div>

                <div class="cal-weekdays">
                    <span>Dom</span><span>Lun</span><span>Mar</span><span>Mié</span><span>Jue</span><span>Vie</span><span>Sáb</span>
                </div>

                <div id="calendar-grid" class="cal-grid"></div>

                <div class="cal-legend">
                    <span class="cal-legend-item"><i class="cal-dot pendiente"></i> Con pendientes</span>
                    <span class="cal-legend-item"><i class="cal-dot pagado"></i> Pagados</span>
                    <span class="cal-legend-item"><i class="cal-dot festivo"></i> Festivo</span>
                </div>
            </div>
        </div>
    </div>
    <!-- /VISTA: CALENDARIO -->
</div>

<!-- DATOS PARA EL JS (calendario + validación de fechas de pago) -->
<script>
const cronogramasData    = <?= json_encode(array_values($cronogramas), JSON_HEX_TAG | JSON_HEX_APOS | JSON_HEX_QUOT | JSON_HEX_AMP) ?>;
// Días de la semana permitidos para pagos (1 = lunes ... 6 = sábado)
const diasPagoPermitidos = <?= json_encode($dias_pago) ?>;
// Festivos activos: { 'YYYY-MM-DD': 'Nombre del festivo' }
const festivosMap        = <?= json_encode((object)$festivos_map, JSON_HEX_TAG | JSON_HEX_APOS | JSON_HEX_QUOT | JSON_HEX_AMP) ?>;
// (09-dic) Notas crédito de los proveedores con saldo por aplicar (Compras) y
// si Parámetros de Tesorería deja elegirlas a mano
const notasCreditoData   = <?= json_encode(array_values($notas_credito), JSON_HEX_TAG | JSON_HEX_APOS | JSON_HEX_QUOT | JSON_HEX_AMP) ?>;
const ncManualPermitido  = <?= json_encode((bool)$nc_manual) ?>;
</script>

<!-- MODAL: CRONOGRAMAS DE UN DÍA -->
<div id="modal-day" class="modal-overlay hidden">
    <div class="modal-box">
        <div class="modal-header">
            <div><h3 id="day-modal-title">Cronogramas del día</h3><p id="day-modal-subtitle">Cronogramas programados para esta fecha</p></div>
            <button type="button" class="modal-close" id="close-day-modal" aria-label="Cerrar"><i class="fas fa-times"></i></button>
        </div>
        <div class="modal-body">
            <div id="day-modal-list"></div>
        </div>
        <div class="modal-footer">
            <button type="button" class="btn btn-secondary" id="close-day-btn">Cerrar</button>
        </div>
    </div>
</div>

<!-- MODAL: NUEVO CRONOGRAMA -->
<div id="modal-new-crono" class="modal-overlay hidden">
    <div class="modal-box">
        <div class="modal-header">
            <div>
                <h3>Nuevo cronograma de pagos</h3>
                <p>Seleccione las cuotas y las nóminas a incluir</p>
            </div>
            <button type="button" class="modal-close btn-close-new-modal" aria-label="Cerrar"><i class="fas fa-times"></i></button>
        </div>
        <div class="modal-body">
            <form id="new-crono-form" novalidate>
                <input type="hidden" name="btn_nuevo" value="1">
                <input type="hidden" name="hid_cuotas_seleccionadas" id="hid-cuotas-seleccionadas" value="">
                <input type="hidden" name="hid_nominas_seleccionadas" id="hid-nominas-seleccionadas" value="">
                <input type="hidden" name="hid_notas_cuotas" id="hid-notas-cuotas" value="">
                <div class="form-grid">
                    <div class="form-field">
                        <label class="form-label">Nombre del Cronograma <span class="required">*</span></label>
                        <input type="text" id="new-nom-crono" name="txt_nom_cronograma" class="form-input" placeholder="Ej: Pagos viernes" minlength="3" maxlength="30" data-texto="nombre" data-error="err-new-nombre">
                        <span class="field-error" id="err-new-nombre"></span>
                    </div>
                    <div class="form-field">
                        <label class="form-label">Fecha de Programación <span class="required">*</span></label>
                        <input type="hidden" id="new-fec-prog" name="txt_fec_programacion" value="">
                        <button type="button" class="form-input fecha-pago-trigger" id="new-fec-prog-btn"
                                data-target="new-fec-prog" <?= $dias_pago ? '' : 'disabled' ?>>
                            <span class="fecha-pago-texto vacio">Seleccione una fecha</span>
                            <i class="fas fa-calendar-alt"></i>
                        </button>
                        <span class="field-error" id="err-new-fecha"></span>
                    </div>
                </div>

                <?php if (!$dias_pago): ?>
                    <span class="fechas-pago-hint sin-config">
                        <i class="fas fa-exclamation-triangle"></i>
                        No hay días de pago configurados. Configúrelos en Parámetros de Tesorería antes de crear un cronograma.
                    </span>
                <?php endif; ?>

                <!-- (01-dic) Cuotas y nóminas en pestañas, con filtros y paginación (5 por página).
                     Todas las filas siguen en la página: el JS solo oculta las que no van en la
                     página o el filtro, así la selección y lo que se envía no cambian. -->
                <div class="picker-tabs" role="tablist">
                    <button type="button" class="picker-tab activa" role="tab" data-picker="cuotas" aria-selected="true">
                        <i class="fas fa-file-invoice-dollar"></i> Cuotas<span class="picker-tab-largo"> de facturas</span>
                        <span class="picker-tab-cnt" id="picker-cnt-cuotas">0 de <?= count($cuotas_pendientes) ?></span>
                    </button>
                    <button type="button" class="picker-tab" role="tab" data-picker="nominas" aria-selected="false">
                        <i class="fas fa-users"></i> Nóminas
                        <span class="picker-tab-cnt" id="picker-cnt-nominas">0 de <?= count($nominas_por_programar) ?></span>
                    </button>
                    <div class="cuota-picker-total">
                        <span>Total a pagar</span>
                        <strong id="crono-total-seleccionado">$0</strong>
                        <small id="crono-total-nc" class="cuota-picker-total-nc" hidden></small>
                    </div>
                </div>
                <span class="field-error" id="err-new-cuotas"></span>

                <!-- ===== PESTAÑA: CUOTAS DE FACTURAS ===== -->
                <div class="picker-panel" id="picker-panel-cuotas" data-picker="cuotas">
                    <div class="picker-filtros">
                        <div class="picker-buscar">
                            <i class="fas fa-search"></i>
                            <input type="search" class="picker-buscar-input" data-picker="cuotas" placeholder="Buscar proveedor o número de factura..." autocomplete="off">
                        </div>
                        <div class="picker-chips">
                            <button type="button" class="picker-chip activa" data-picker="cuotas" data-filtro="todas">Todas</button>
                            <button type="button" class="picker-chip" data-picker="cuotas" data-filtro="seleccionadas">Seleccionadas</button>
                            <button type="button" class="picker-chip chip-vence" data-picker="cuotas" data-filtro="vence-antes" disabled
                                    title="Elija primero la fecha de programación">Vencen antes del pago <span id="picker-cnt-vence">0</span></button>
                            <button type="button" class="picker-chip" data-picker="cuotas" data-filtro="rechazadas">Rechazadas antes</button>
                        </div>
                    </div>
                    <div id="cuotas-pendientes-list" class="cuota-picker-list" data-picker="cuotas">
                        <?php if (empty($cuotas_pendientes)): ?>
                            <p class="tcx-lista-msg">No hay cuotas pendientes disponibles para programar.</p>
                        <?php else: ?>
                            <div class="cuota-picker-row cuota-picker-cab">
                                <input type="checkbox" class="picker-todas" data-picker="cuotas" title="Seleccionar todas las que coinciden con el filtro" aria-label="Seleccionar todas las cuotas que coinciden con el filtro">
                                <span>Cuota</span>
                                <span class="cuota-picker-cab-nc">Notas crédito</span>
                                <span class="der">Valor</span>
                            </div>
                            <?php foreach ($cuotas_pendientes as $cu):
                                $clave     = $cu['id_factura'] . ':' . $cu['id_cuota'];
                                $rechazada = $cu['fue_rechazada'] === 't' || $cu['fue_rechazada'] === true;
                            ?>
                            <label class="cuota-picker-row" data-buscar="<?= htmlspecialchars($cu['nom_tercero'] . ' factura #' . $cu['id_factura'] . ' ' . $cu['id_factura'] . ' cuota ' . $cu['id_cuota']) ?>"<?= $rechazada ? ' data-rechazada="1"' : '' ?>>
                                <input type="checkbox" class="cuota-checkbox"
                                       value="<?= htmlspecialchars($clave) ?>"
                                       data-valor="<?= htmlspecialchars($cu['val_cuota']) ?>"
                                       data-vence="<?= htmlspecialchars($cu['fec_vencimiento']) ?>"
                                       data-proveedor="<?= htmlspecialchars($cu['id_proveedor']) ?>"
                                       data-orden="<?= htmlspecialchars($cu['id_ordencompra']) ?>">
                                <div class="cuota-picker-info">
                                    <span class="cuota-picker-prov" title="<?= htmlspecialchars($cu['nom_tercero']) ?> — Factura #<?= htmlspecialchars($cu['id_factura']) ?>, Cuota <?= htmlspecialchars($cu['id_cuota']) ?>"><?= htmlspecialchars($cu['nom_tercero']) ?> — Factura #<?= htmlspecialchars($cu['id_factura']) ?>, Cuota <?= htmlspecialchars($cu['id_cuota']) ?></span>
                                    <span class="cuota-picker-sub">
                                        <span class="cuota-picker-fecha">Vence: <?= htmlspecialchars(date('d/m/Y', strtotime($cu['fec_vencimiento']))) ?></span>
                                        <span class="cuota-picker-motivo">Vence antes de la fecha programada</span>
                                        <?php if ($rechazada): ?><span class="tag-reintento" title="El banco rechazó esta cuota en un cronograma anterior">Rechazada antes</span><?php endif; ?>
                                    </span>
                                </div>
                                <!-- (10-dic) Notas crédito del proveedor: columna propia de ancho fijo, la fila no crece.
                                     Lo pinta el JS (ncPintarNuevo) con un botón que abre «Notas crédito de la cuota». -->
                                <span class="cuota-picker-nc"></span>
                                <span class="cuota-picker-valor">$<?= number_format((float)$cu['val_cuota'], 0, ',', '.') ?></span>
                            </label>
                            <?php endforeach; ?>
                        <?php endif; ?>
                    </div>
                </div>

                <!-- ===== PESTAÑA: NÓMINAS ===== (cxp-nomina 30-nov) -->
                <div class="picker-panel" id="picker-panel-nominas" data-picker="nominas" hidden>
                    <div class="picker-filtros">
                        <div class="picker-buscar">
                            <i class="fas fa-search"></i>
                            <input type="search" class="picker-buscar-input" data-picker="nominas" placeholder="Buscar nómina o periodo..." autocomplete="off">
                        </div>
                        <div class="picker-chips">
                            <button type="button" class="picker-chip activa" data-picker="nominas" data-filtro="todas">Todas</button>
                            <button type="button" class="picker-chip" data-picker="nominas" data-filtro="seleccionadas">Seleccionadas</button>
                            <button type="button" class="picker-chip" data-picker="nominas" data-filtro="reenvios">Reenvíos</button>
                        </div>
                    </div>
                    <div id="nominas-pendientes-list" class="cuota-picker-list cuota-picker-nominas" data-picker="nominas">
                        <?php if (empty($nominas_por_programar)): ?>
                            <p class="tcx-lista-msg">No hay nóminas por programar. Llegan cuando Gestión Humana pulsa «Enviar a Tesorería».</p>
                        <?php else: ?>
                            <div class="cuota-picker-row cuota-picker-cab">
                                <input type="checkbox" class="picker-todas" data-picker="nominas" title="Seleccionar todas las que coinciden con el filtro" aria-label="Seleccionar todas las nóminas que coinciden con el filtro">
                                <span>Nómina</span>
                                <span class="der">Valor</span>
                            </div>
                            <?php foreach ($nominas_por_programar as $nm): ?>
                            <label class="cuota-picker-row" data-buscar="<?= htmlspecialchars($nm['nom_cxp_nomina'] . ' ' . periodo_nomina_txt($nm)) ?>"<?= (int)$nm['num_envio'] > 1 ? ' data-reenvio="1"' : '' ?>>
                                <input type="checkbox" class="nomina-checkbox"
                                       value="<?= (int)$nm['id_cxp_nomina'] ?>"
                                       data-valor="<?= htmlspecialchars($nm['val_total']) ?>">
                                <div class="cuota-picker-info">
                                    <span class="cuota-picker-prov"><?= htmlspecialchars($nm['nom_cxp_nomina']) ?> — <?= htmlspecialchars(periodo_nomina_txt($nm)) ?></span>
                                    <span class="cuota-picker-sub">
                                        <span class="cuota-picker-fecha"><?= (int)$nm['cant_empleados'] ?> empleado<?= (int)$nm['cant_empleados'] === 1 ? '' : 's' ?> · recibida el <?= htmlspecialchars(date('d/m/Y', strtotime($nm['fec_envio']))) ?></span>
                                        <?php if ((int)$nm['num_envio'] > 1): ?><span class="tag-reintento" title="Reenvío de Gestión Humana (empleados rechazados por el banco o nómina devuelta)">Reenvío <?= (int)$nm['num_envio'] ?></span><?php endif; ?>
                                    </span>
                                </div>
                                <span class="cuota-picker-valor">$<?= number_format((float)$nm['val_total'], 0, ',', '.') ?></span>
                            </label>
                            <?php endforeach; ?>
                        <?php endif; ?>
                    </div>
                </div>
            </form>
        </div>
        <div class="modal-footer">
            <!-- (01-dic) Paginador de la pestaña abierta (cuotas o nóminas) -->
            <div class="cxpn-emp-pag-slot" id="picker-pag-slot"></div>
            <div class="picker-footer-btns">
                <button type="button" class="btn btn-secondary btn-cancel-new-modal">Cancelar</button>
                <button type="button" id="new-btn-save" class="btn btn-primary"><i class="fas fa-save"></i> Guardar</button>
            </div>
        </div>
    </div>
</div>

<!-- MODAL: EDITAR CRONOGRAMA -->
<div id="modal-edit-crono" class="modal-overlay hidden">
    <div class="modal-box">
        <div class="modal-header">
            <div>
                <h3>Editar cronograma</h3>
                <p>Modifique el nombre o la fecha programada</p>
            </div>
            <button type="button" class="modal-close btn-close-edit-modal" aria-label="Cerrar"><i class="fas fa-times"></i></button>
        </div>
        <div class="modal-body">
            <form id="edit-crono-form" novalidate>
                <input type="hidden" name="btn_editar" value="1">
                <input type="hidden" name="hid_edit_id" id="edit-crono-id" value="">
                <input type="hidden" name="hid_edit_fec_original" id="edit-fec-original" value="">
                <div class="form-field">
                    <label class="form-label">Nombre del Cronograma <span class="required">*</span></label>
                    <input type="text" id="edit-nom-crono" name="txt_edit_nom_cronograma" class="form-input" minlength="3" maxlength="30" data-texto="nombre" data-error="err-edit-nombre">
                    <span class="field-error" id="err-edit-nombre"></span>
                </div>
                <div class="form-field">
                    <label class="form-label">Fecha de Programación <span class="required">*</span></label>
                    <input type="hidden" id="edit-fec-prog" name="txt_edit_fec_programacion" value="">
                    <button type="button" class="form-input fecha-pago-trigger" id="edit-fec-prog-btn" data-target="edit-fec-prog">
                        <span class="fecha-pago-texto vacio">Seleccione una fecha</span>
                        <i class="fas fa-calendar-alt"></i>
                    </button>
                    <span class="field-error" id="err-edit-fecha"></span>
                </div>
            </form>
        </div>
        <div class="modal-footer">
            <button type="button" class="btn btn-secondary btn-cancel-edit-modal">Cancelar</button>
            <button type="button" id="edit-btn-save" class="btn btn-primary"><i class="fas fa-save"></i> Guardar</button>
        </div>
    </div>
</div>

<!-- MODAL: DETALLE DE CRONOGRAMA
     (01-dic) Tamaño fijo (960px, como los detalles de Cuentas por pagar): aviso,
     datos, pestañas Cuotas / Nóminas y lista de 4 filas por página con el
     paginador en el pie. Lo llena cronopagos.js (openDetailModal). -->
<div id="modal-detail" class="modal-overlay hidden">
    <div class="modal-box">
        <div class="modal-header">
            <div><h3 id="detail-title">Detalle de cronograma</h3><p id="detail-subtitle">Cuotas incluidas y respuesta del banco</p></div>
            <button type="button" class="modal-close" id="close-detail-modal" aria-label="Cerrar"><i class="fas fa-times"></i></button>
        </div>
        <div class="modal-body">
            <div id="detail-content"></div>

            <div class="cd-tabs" role="tablist">
                <button type="button" class="cd-tab activa" role="tab" data-cd-tab="cuotas" aria-selected="true">
                    <i class="fas fa-file-invoice-dollar"></i> Cuotas <span class="cd-tab-cnt" id="cd-cnt-cuotas">0</span>
                </button>
                <button type="button" class="cd-tab" role="tab" data-cd-tab="nominas" aria-selected="false">
                    <i class="fas fa-users"></i> Nóminas <span class="cd-tab-cnt" id="cd-cnt-nominas">0</span>
                </button>
            </div>

            <!-- Barra de la pestaña: resumen de estados o «Agregar una nómina» (alto fijo) -->
            <div class="cd-barra">
                <div class="cd-resumen" id="cd-resumen"></div>
                <!-- (cxp-nomina 30-nov) Agregar una nómina por pagar (solo cronograma pendiente) -->
                <form id="agregar-nomina-form" class="crono-agregar-nomina" novalidate hidden>
                    <input type="hidden" name="btn_agregar_nomina" value="1">
                    <input type="hidden" name="hid_nom_id_cronograma" id="agregar-nomina-crono" value="">
                    <label class="form-label" for="agregar-nomina-sel">Agregar nómina</label>
                    <select id="agregar-nomina-sel" name="sel_id_cxp_nomina" class="form-input"></select>
                    <button type="button" class="btn btn-primary" id="agregar-nomina-btn"><i class="fas fa-plus"></i> Agregar</button>
                </form>
            </div>

            <div id="detalle-cuotas-list" class="cd-lista">
                <div class="empty-state"><i class="fas fa-spinner fa-spin"></i><p>Cargando...</p></div>
            </div>
        </div>
        <div class="modal-footer">
            <div class="cxpn-emp-pag-slot" id="cd-pag-slot"></div>
            <button type="button" class="btn btn-secondary" id="close-detail-btn">Cerrar</button>
        </div>
    </div>
</div>

<!-- (09-dic) MODAL: NOTAS CRÉDITO DE UNA CUOTA.
     (10-dic) Lo usan el nuevo cronograma y el detalle. Tamaño fijo (720px):
     resumen de la cuota, modo y lista de 4 notas por página con el paginador
     en el pie. Después del nuevo y del detalle para quedar encima.
     Lo llena cronopagos.js (ncAbrirModal). -->
<div id="modal-nc-cuota" class="modal-overlay hidden">
    <div class="modal-box nc-modal-box">
        <div class="modal-header">
            <div><h3 id="nc-modal-titulo">Notas crédito de la cuota</h3><p id="nc-modal-sub">Elija qué notas del proveedor descontar y cuánto de cada una</p></div>
            <button type="button" class="modal-close" id="nc-modal-cerrar-x" aria-label="Cerrar"><i class="fas fa-times"></i></button>
        </div>
        <div class="modal-body">
            <div id="nc-modal-editor"></div>
        </div>
        <div class="modal-footer">
            <div class="cxpn-emp-pag-slot" id="nc-modal-pag"></div>
            <div class="picker-footer-btns">
                <button type="button" class="btn btn-secondary" id="nc-modal-cancelar">Cancelar</button>
                <button type="button" class="btn btn-primary" id="nc-modal-guardar"><i class="fas fa-check"></i> <span id="nc-modal-guardar-txt">Aplicar a la cuota</span></button>
            </div>
        </div>
    </div>
</div>

<!-- MODAL: CONFIRMAR ELIMINACIÓN (después del detalle: queda encima) -->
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

<!-- MODAL: CONFIRMAR CUOTAS QUE VENCEN ANTES DE LA FECHA PROGRAMADA -->
<div id="modal-confirm-vencidas" class="modal-overlay hidden">
    <div class="modal-box confirm-box confirm-vencidas-box">
        <div class="confirm-icon confirm-icon-danger"><i class="fas fa-exclamation-triangle"></i></div>
        <h4>Cuotas que vencen antes del pago</h4>
        <p id="confirm-vencidas-body"></p>
        <!-- (01-dic) Lista de alto fijo (4 por página) con la fila de total al final,
             dentro del mismo recuadro, y el paginador debajo -->
        <div class="cv-tabla">
            <ul id="confirm-vencidas-list" class="confirm-vencidas-list"></ul>
            <div class="cv-total">
                <span id="confirm-vencidas-total-txt">Total</span>
                <strong id="confirm-vencidas-total"></strong>
            </div>
        </div>
        <div class="confirm-vencidas-pie">
            <div class="cxpn-emp-pag-slot" id="confirm-vencidas-pag"></div>
        </div>
        <p class="confirm-vencidas-pregunta">¿Desea guardar el cronograma de todas formas?</p>
        <div class="modal-footer">
            <button type="button" class="btn btn-secondary" id="confirm-vencidas-cancel-btn">Revisar cuotas</button>
            <button type="button" class="btn btn-primary" id="confirm-vencidas-ok-btn">Guardar de todas formas</button>
        </div>
    </div>
</div>

<!-- CALENDARIO FLOTANTE PARA ELEGIR LA FECHA DE PAGO (lo arma cronopagos.js) -->
<div id="dp-pop" class="dp-pop hidden" role="dialog" aria-label="Seleccionar fecha de pago">
    <div class="dp-head">
        <button type="button" class="dp-nav" id="dp-prev" aria-label="Mes anterior"><i class="fas fa-chevron-left"></i></button>
        <strong id="dp-titulo"></strong>
        <button type="button" class="dp-nav" id="dp-next" aria-label="Mes siguiente"><i class="fas fa-chevron-right"></i></button>
    </div>
    <div class="dp-semana">
        <span>Dom</span><span>Lun</span><span>Mar</span><span>Mié</span><span>Jue</span><span>Vie</span><span>Sáb</span>
    </div>
    <div class="dp-grid" id="dp-grid"></div>
    <div class="dp-festivo-info" id="dp-festivo-info"></div>
    <div class="dp-leyenda">
        <span><i class="l-pago"></i>Día de pago</span>
        <span><i class="l-festivo"></i>Festivo</span>
        <span><i class="l-bloq"></i>No disponible</span>
        <span class="dp-dias-pago">Días de pago: <strong><?= htmlspecialchars($dias_pago_texto ?: 'sin configurar') ?></strong></span>
    </div>
</div>

<!-- TOAST -->
<div id="toast" class="tcx-toast hidden" role="status" aria-live="polite"><span id="toast-message"></span></div>

<?php
$moduleContent = ob_get_clean();
echo $moduleContent;
?>