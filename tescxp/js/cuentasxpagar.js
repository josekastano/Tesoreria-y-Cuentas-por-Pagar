'use strict';

// ============================================================
// 1. HELPERS GENERALES
// ============================================================
function val(id)           { return document.getElementById(id)?.value ?? ''; }
function setVal(id, value) { const el = document.getElementById(id); if (el) el.value = value ?? ''; }
function setText(id, text) { const el = document.getElementById(id); if (el) el.textContent = text ?? ''; }
function show(id)          { document.getElementById(id)?.classList.remove('hidden'); }
function hide(id)          { document.getElementById(id)?.classList.add('hidden'); }

// ------------------------------------------------------------
// (11-dic) Errores de campo SIN mover el modal (ver tcx_modales.css).
// El mensaje flota debajo del campo (o en lugar de su ayuda) y NO se borra
// solo: se quita cuando el usuario corrige ese campo (input/change) o al
// limpiar el formulario. Mientras tanto el campo queda marcado en rojo.
// Si el error no tiene un campo propio (p. ej. una lista), se quita a los
// autoHideMs como antes.
// ------------------------------------------------------------
function campoDelError(el) {
    const caja = el.parentElement;
    if (!caja) return null;
    return caja.querySelector('input:not([type="hidden"]):not([type="checkbox"]):not([type="radio"]), select, textarea') || null;
}
// Selectores propios (botón .form-input con un input oculto, p. ej. la fecha):
// se marcan en rojo pero el mensaje se quita con el tiempo o al limpiar.
function marcaDelError(el) {
    return el.parentElement?.querySelector('button.form-input, .form-input[role="combobox"], .form-input') || null;
}
function mostrarFieldError(el, mensaje, autoHideMs) {
    clearTimeout(el._hideTimer);
    clearTimeout(el._vaciarTimer);
    el.textContent = mensaje;
    el.title = mensaje || '';
    el.classList.add('visible');
    el._evento = window.event;   // el mismo evento que lo mostró no lo quita
    const campo = campoDelError(el);
    if (!campo) {
        el._campo = marcaDelError(el);
        el._campo?.setAttribute('aria-invalid', 'true');
        el._hideTimer = setTimeout(() => ocultarFieldError(el), autoHideMs || 4000);
        return;
    }
    campo.setAttribute('aria-invalid', 'true');
    el._campo = campo;
    if (!campo._quitaError) {
        campo._quitaError = e => {
            const err = campo._errorSpan;
            if (err && err.classList.contains('visible') && err._evento !== e) ocultarFieldError(err);
        };
        campo.addEventListener('input',  campo._quitaError);
        campo.addEventListener('change', campo._quitaError);
    }
    campo._errorSpan = el;
}
function ocultarFieldError(el, yaMismo = false) {
    if (!el) return;
    clearTimeout(el._hideTimer);
    clearTimeout(el._vaciarTimer);
    el.classList.remove('visible');
    el._campo?.removeAttribute('aria-invalid');
    if (yaMismo) { el.textContent = ''; el.title = ''; }
    else el._vaciarTimer = setTimeout(() => { el.textContent = ''; el.title = ''; }, 200);   // tras el fundido
}

function showFieldError(spanId, mensaje, autoHideMs = 4000) {
    // (10-dic) El error de cuotas no abre una línea nueva: ocupa la línea de ayuda
    if (spanId === 'err-new-cuotas') { mostrarErrorCuotas(mensaje); return; }
    const el = document.getElementById(spanId);
    if (!el) return;
    mostrarFieldError(el, mensaje, autoHideMs);
}

function clearAllFieldErrors(prefix) {
    document.querySelectorAll(`[id^="err-${prefix}-"]`).forEach(el => {
        ocultarFieldError(el, true);
    });
    if (prefix === 'new') mostrarErrorCuotas('');
}

// (10-dic) Línea de ayuda del número de cuotas. Muestra la ayuda normal o, si
// hay un error, el error en rojo EN LA MISMA LÍNEA (alto fijo): el modal no
// cambia de tamaño ni el mensaje aparece y desaparece solo. El error se quita
// cuando el número vuelve a ser válido.
let cuotasHintBase = '';
function setHintCuotas(texto) {
    cuotasHintBase = texto || '';
    mostrarErrorCuotas('');
}
function mostrarErrorCuotas(mensaje) {
    const hint  = document.getElementById('cuotas-hint');
    const input = document.getElementById('new-num-cuotas');
    if (!hint) return;
    const texto = mensaje || cuotasHintBase;
    hint.innerHTML = mensaje ? `<i class="fas fa-circle-exclamation"></i> ${escapeHtml(mensaje)}` : escapeHtml(texto);
    hint.title = texto;
    hint.classList.toggle('con-error', !!mensaje);
    input?.classList.toggle('input-error', !!mensaje);
    input?.setAttribute('aria-invalid', mensaje ? 'true' : 'false');
}

function showToast(message, type = 'success') {
    const toast = document.getElementById('toast');
    const span  = document.getElementById('toast-message');
    if (!toast || !span) return;
    const text = message && message.trim() ? message : (type === 'success' ? 'Operación exitosa' : 'Ocurrió un error');
    span.textContent = text;
    toast.classList.toggle('toast-error', type === 'error');
    toast.classList.remove('hidden');
    clearTimeout(toast._timer);
    toast._timer = setTimeout(() => toast.classList.add('hidden'), 3500);
}

function formatCurrency(n) { return '$' + Number(n || 0).toLocaleString('es-CO'); }

function formatDate(isoStr) {
    if (!isoStr) return '—';
    const [y, m, d] = isoStr.split('-');
    return `${d}/${m}/${y}`;
}

function escapeHtml(str) {
    if (str === null || str === undefined) return '';
    return String(str)
        .replace(/&/g, '&amp;')
        .replace(/</g, '&lt;')
        .replace(/>/g, '&gt;')
        .replace(/"/g, '&quot;')
        .replace(/'/g, '&#039;');
}

// PDO_PGSQL puede devolver los BOOLEAN como true/false o como 't'/'f'
function esVerdadero(v) { return v === true || v === 't' || v === 'true' || v === 1 || v === '1'; }

// (detalle-factura 01-dic) Estado del archivo plano como insignia de color,
// igual en la lista y en los detalles de factura y de nómina:
//   DESCARGADO (verde) · SIN DESCARGAR (amarillo) · SIN ARCHIVO (gris)
// chica = versión pequeña para las celdas de la lista.
function badgeArchivo(tieneArchivo, generado, chica = false) {
    const [tono, texto, titulo] = !tieneArchivo
        ? ['mute', 'Sin archivo',   'Aún no se ha generado el archivo plano']
        : esVerdadero(generado)
            ? ['ok',   'Descargado',    'El archivo plano ya se descargó para el banco']
            : ['warn', 'Sin descargar', 'El archivo plano está generado pero aún no se ha descargado'];
    return `<span class="badge ${tono}${chica ? ' badge-sm' : ''}" title="${titulo}">${texto}</span>`;
}

// ============================================================
// 1.1 CALENDARIO PARA ELEGIR FECHAS (mismo estilo que Cronograma)
// ------------------------------------------------------------
// Reemplaza a los <input type="date">. A diferencia del calendario
// de Cronograma de Pagos, aquí NO se bloquean días de pago ni
// festivos: se puede elegir cualquier fecha. Solo se respeta el
// data-min / data-max del campo (el mismo min/max que ya tenía el
// input de fecha).
// La fecha se guarda en un <input type="hidden"> con el mismo id y
// name que antes, así que el envío del formulario no cambia.
// ============================================================
const MESES_DP = ['Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio', 'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre'];
const DIAS_DP  = ['Domingo', 'Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes', 'Sábado'];

// Fecha local en 'YYYY-MM-DD' (toISOString usa UTC y en la noche
// de Colombia ya devolvería el día siguiente)
function isoLocal(fecha) {
    return `${fecha.getFullYear()}-${String(fecha.getMonth() + 1).padStart(2, '0')}-${String(fecha.getDate()).padStart(2, '0')}`;
}

function hoyLocal() { return isoLocal(new Date()); }

function fechaISO(anio, mes, dia) {
    return `${anio}-${String(mes + 1).padStart(2, '0')}-${String(dia).padStart(2, '0')}`;
}

function mesIndice(iso) {
    const [y, m] = iso.split('-').map(Number);
    return y * 12 + (m - 1);
}

// En Cuentas por Pagar no hay días especiales que resaltar
function marcaFecha(/* iso */) { return null; }

const selectorFecha = {
    hiddenId: null,   // input hidden que recibe la fecha
    anio: 0,
    mes: 0,           // 0-11
    min: '',          // 'YYYY-MM-DD' o ''
    max: '',
};

function triggerFecha(hiddenId) { return document.getElementById(`${hiddenId}-btn`); }

function fueraDeRango(iso) {
    return (selectorFecha.min && iso < selectorFecha.min) || (selectorFecha.max && iso > selectorFecha.max);
}

// Muestra en el botón del campo la fecha elegida (o el texto vacío)
function pintarCampoFecha(hiddenId) {
    const btn   = triggerFecha(hiddenId);
    const texto = btn?.querySelector('.dp-trigger-texto');
    if (!texto) return;
    const fecha = val(hiddenId);
    if (fecha) {
        const [y, m, d] = fecha.split('-').map(Number);
        texto.textContent = btn.dataset.formato === 'corto'
            ? formatDate(fecha)
            : `${DIAS_DP[new Date(y, m - 1, d).getDay()]}, ${formatDate(fecha)}`;
        texto.classList.remove('vacio');
    } else {
        texto.textContent = btn.dataset.placeholder || 'Seleccione una fecha';
        texto.classList.add('vacio');
    }
}

// Asigna una fecha al campo y actualiza el botón. Con disparar = true
// emite 'change' (un input hidden no lo hace solo).
function setFecha(hiddenId, iso, disparar = false) {
    setVal(hiddenId, iso);
    pintarCampoFecha(hiddenId);
    if (disparar) {
        document.getElementById(hiddenId)?.dispatchEvent(new Event('change', { bubbles: true }));
    }
}

function abrirSelectorFecha(hiddenId) {
    const pop = document.getElementById('dp-pop');
    const btn = triggerFecha(hiddenId);
    if (!pop || !btn) return;

    document.querySelectorAll('.dp-trigger.abierto').forEach(b => b.classList.remove('abierto'));

    selectorFecha.hiddenId = hiddenId;
    selectorFecha.min = btn.dataset.min || '';
    selectorFecha.max = btn.dataset.max || '';

    // Se abre en el mes de la fecha elegida; si no hay, en el mes actual
    // (o en el límite más cercano si hoy queda fuera del rango)
    let base = val(hiddenId);
    if (!base) {
        base = hoyLocal();
        if (selectorFecha.min && base < selectorFecha.min) base = selectorFecha.min;
        if (selectorFecha.max && base > selectorFecha.max) base = selectorFecha.max;
    }
    const [y, m] = base.split('-').map(Number);
    selectorFecha.anio = y;
    selectorFecha.mes  = m - 1;

    btn.classList.add('abierto');
    pop.classList.remove('hidden');
    renderSelectorFecha();
    posicionarSelectorFecha();
}

function cerrarSelectorFecha() {
    document.getElementById('dp-pop')?.classList.add('hidden');
    document.querySelectorAll('.dp-trigger.abierto').forEach(b => b.classList.remove('abierto'));
    selectorFecha.hiddenId = null;
}

function selectorFechaAbierto() {
    const pop = document.getElementById('dp-pop');
    return !!pop && !pop.classList.contains('hidden');
}

// El calendario es position:fixed para que no lo recorte el scroll del modal
function posicionarSelectorFecha() {
    const pop = document.getElementById('dp-pop');
    const btn = triggerFecha(selectorFecha.hiddenId);
    if (!pop || !btn) return;

    const r = btn.getBoundingClientRect();
    const w = pop.offsetWidth;
    const h = pop.offsetHeight;

    let left = Math.min(r.left, window.innerWidth - w - 8);
    left = Math.max(8, left);

    let top = r.bottom + 6;
    if (top + h > window.innerHeight - 8) top = Math.max(8, r.top - h - 6); // si no cabe abajo, arriba

    pop.style.left = `${left}px`;
    pop.style.top  = `${top}px`;
}

function renderSelectorFecha() {
    const { anio, mes, hiddenId, min, max } = selectorFecha;
    const grid = document.getElementById('dp-grid');
    if (!grid) return;

    setText('dp-titulo', `${MESES_DP[mes]} ${anio}`);
    setText('dp-info', '');

    // Flechas: solo se deshabilitan si el campo tiene min/max
    const actual = anio * 12 + mes;
    const minMes = min ? mesIndice(min) : -Infinity;
    const maxMes = max ? mesIndice(max) : Infinity;
    const setDis = (id, dis) => { const b = document.getElementById(id); if (b) b.disabled = dis; };
    setDis('dp-prev-anio', actual <= minMes);
    setDis('dp-prev',      actual <= minMes);
    setDis('dp-next',      actual >= maxMes);
    setDis('dp-next-anio', actual >= maxMes);

    const seleccion = val(hiddenId);
    const hoy       = hoyLocal();
    const primerDia = new Date(anio, mes, 1).getDay(); // 0 = domingo
    const diasMes   = new Date(anio, mes + 1, 0).getDate();

    let html = '';
    for (let i = 0; i < primerDia; i++) html += '<span class="dp-dia vacio"></span>';

    for (let d = 1; d <= diasMes; d++) {
        const iso    = fechaISO(anio, mes, d);
        const fuera  = fueraDeRango(iso);
        const marca  = marcaFecha(iso);
        const clases = ['dp-dia'];
        let titulo   = '';
        let info     = '';

        if (fuera) { clases.push('fuera'); titulo = 'Fuera del rango permitido'; }
        if (marca) { clases.push(marca.clase); titulo = marca.info; info = marca.info; }
        if (iso === hoy)       clases.push('hoy');
        if (iso === seleccion) clases.push('sel');

        html += `<button type="button" class="${clases.join(' ')}" data-fecha="${iso}"
                    ${titulo ? `title="${escapeHtml(titulo)}"` : ''}
                    ${info ? `data-info="${escapeHtml(info)}"` : ''}
                    ${fuera ? 'disabled' : ''}>${d}</button>`;
    }
    grid.innerHTML = html;

    grid.querySelectorAll('.dp-dia:not(.vacio)').forEach(btn => {
        btn.addEventListener('mouseenter', () => setText('dp-info', btn.dataset.info || ''));
        if (!btn.disabled) {
            btn.addEventListener('click', () => elegirFechaSelector(btn.dataset.fecha));
        }
    });

    const btnHoy = document.getElementById('dp-hoy');
    if (btnHoy) btnHoy.disabled = !!fueraDeRango(hoy);
}

function elegirFechaSelector(iso) {
    const hiddenId = selectorFecha.hiddenId;
    if (!hiddenId) return;
    cerrarSelectorFecha();
    setFecha(hiddenId, iso, true);
}

function moverMesSelector(delta) {
    const { min, max } = selectorFecha;
    let total = selectorFecha.anio * 12 + selectorFecha.mes + delta;
    if (min) total = Math.max(total, mesIndice(min));
    if (max) total = Math.min(total, mesIndice(max));
    selectorFecha.anio = Math.floor(total / 12);
    selectorFecha.mes  = total % 12;
    renderSelectorFecha();
    posicionarSelectorFecha();
}

function initSelectorFecha() {
    document.querySelectorAll('.dp-trigger').forEach(btn => {
        pintarCampoFecha(btn.dataset.target);
        btn.addEventListener('click', e => {
            e.stopPropagation();
            const hiddenId = btn.dataset.target;
            if (selectorFechaAbierto() && selectorFecha.hiddenId === hiddenId) {
                cerrarSelectorFecha();
                return;
            }
            abrirSelectorFecha(hiddenId);
        });
    });

    document.getElementById('dp-prev')?.addEventListener('click', () => moverMesSelector(-1));
    document.getElementById('dp-next')?.addEventListener('click', () => moverMesSelector(1));
    document.getElementById('dp-prev-anio')?.addEventListener('click', () => moverMesSelector(-12));
    document.getElementById('dp-next-anio')?.addEventListener('click', () => moverMesSelector(12));

    document.getElementById('dp-hoy')?.addEventListener('click', () => elegirFechaSelector(hoyLocal()));
    document.getElementById('dp-borrar')?.addEventListener('click', () => {
        const hiddenId = selectorFecha.hiddenId;
        if (!hiddenId) return;
        cerrarSelectorFecha();
        setFecha(hiddenId, '', true);
    });

    // Cerrar al hacer clic por fuera o con Escape
    document.addEventListener('mousedown', e => {
        if (!selectorFechaAbierto()) return;
        if (e.target.closest('#dp-pop') || e.target.closest('.dp-trigger')) return;
        cerrarSelectorFecha();
    });
    document.addEventListener('keydown', e => {
        if (e.key === 'Escape' && selectorFechaAbierto()) {
            e.stopPropagation();
            cerrarSelectorFecha();
        }
    }, true);

    // Seguir al campo si se hace scroll dentro del modal o cambia el tamaño
    window.addEventListener('resize', () => { if (selectorFechaAbierto()) posicionarSelectorFecha(); });
    document.addEventListener('scroll', e => {
        if (selectorFechaAbierto() && !e.target.closest?.('#dp-pop')) posicionarSelectorFecha();
    }, true);
}

// ============================================================
// 2. CÁLCULO DE FECHA DE VENCIMIENTO EN VIVO
// ============================================================
function addDays(dateStr, days) {
    const date = new Date(dateStr + 'T00:00:00');
    date.setDate(date.getDate() + days);
    return date;
}

function formatDateLocal(date) {
    const d = String(date.getDate()).padStart(2, '0');
    const m = String(date.getMonth() + 1).padStart(2, '0');
    const y = date.getFullYear();
    return `${m}/${d}/${y}`;
}

function updateVencimientoPreview() {
    const selProv       = document.getElementById('new-id-proveedor');
    const fecEmision    = val('new-fec-emision');
    const fecVencInput  = document.getElementById('new-fec-vencimiento');

    if (!selProv || !selProv.value || !fecEmision) {
        if (fecVencInput) {
            fecVencInput.value = '';
            fecVencInput.placeholder = 'Seleccione un proveedor';
        }
        return;
    }

    const dias = parseInt(selProv.selectedOptions[0]?.dataset.dias ?? '0', 10);
    const fechaVenc = addDays(fecEmision, dias);
    if (fecVencInput) {
        fecVencInput.value = `${formatDateLocal(fechaVenc)} (+${dias} días)`;
    }
}

function updateCuotaPreview() {
    const valorFactura = parseFloat(val('new-val-factura')) || 0;
    const numCuotas    = parseInt(val('new-num-cuotas'), 10) || 0;
    const preview      = document.getElementById('new-cuota-preview');
    if (!preview) return;

    // Sin modalidad definida (falta proveedor u orden) no se adelanta nada
    const cond = obtenerCondicionesPago();
    if (!cond || cond.estado !== 'ok') {
        preview.style.display = 'none';
        return;
    }

    if (valorFactura > 0 && numCuotas > 0 && numCuotas <= cond.max) {
        const valorCuota = valorFactura / numCuotas;
        preview.style.display = '';
        preview.innerHTML = `<i class="fas fa-info-circle"></i> Se generarán <strong>${numCuotas}</strong> cuota${numCuotas !== 1 ? 's' : ''} de aproximadamente <strong>${formatCurrency(valorCuota)}</strong> cada una.`;
    } else if (valorFactura > 0) {
        // (10-dic) Número vacío o fuera de rango: el aviso se queda (con otro texto)
        // para que el modal no cambie de tamaño mientras se escribe
        preview.style.display = '';
        preview.innerHTML = `<i class="fas fa-info-circle"></i> Escriba entre <strong>1</strong> y <strong>${cond.max}</strong> cuota${cond.max !== 1 ? 's' : ''} para ver el valor de cada una.`;
    } else {
        preview.style.display = 'none';
    }
}

// ============================================================
// 2.0 MODALIDAD DE PAGO (CONTADO / CRÉDITO) Y NÚMERO DE CUOTAS
// ------------------------------------------------------------
// Reglas (las mismas que valida cuentasxpagar.php en el servidor):
// (04-dic) Toda factura viene de una orden de compra: manda su método de pago.
//       Contado → 1 cuota fija, no editable.
//       Crédito → el usuario elige de 1 al máximo de cuotas pactado con
//                 el proveedor (tab_proveedores.ind_num_cuotas).
// ============================================================

// Devuelve:
//   { estado: 'sin-oc' }                → todavía no eligió la orden
//   { estado: 'ok', credito, max, origen, orden }
function obtenerCondicionesPago() {
    const orden = buscarOrden(val('new-id-ordencompra'));
    if (!orden) return { estado: 'sin-oc' };

    // El proveedor del formulario es el de la orden (confirmOC lo pone)
    const opt     = document.getElementById('new-id-proveedor')?.selectedOptions?.[0];
    const maxProv = Math.max(1, parseInt(opt?.dataset.maxCuotas || '1', 10) || 1);
    const credito = esCredito(orden);
    return { estado: 'ok', credito, max: credito ? maxProv : 1, origen: 'oc', orden };
}

// Saldo que le queda por facturar a una orden (si ya tiene facturas
// parciales, es menos que su total). Es el valor que lleva la factura.
function saldoOrden(orden) {
    if (!orden) return 0;
    return orden.val_saldo_disponible != null
        ? Number(orden.val_saldo_disponible)
        : Number(orden.val_total);
}

// El valor de la factura siempre se toma de la orden (su saldo por facturar)
// y no se puede editar. Sin orden elegida queda vacío. El servidor lo vuelve
// a tomar de la orden: lo que llegue en el formulario no cuenta.
function actualizarBloqueoValor() {
    const input = document.getElementById('new-val-factura');
    if (!input) return;
    input.readOnly = true;
    input.classList.add('bloqueado');

    const orden = buscarOrden(val('new-id-ordencompra'));
    if (orden) {
        input.value = saldoOrden(orden);
        const facturado = Number(orden.val_facturado ?? 0);
        setText('valor-hint', facturado > 0
            ? `Saldo por facturar de la OC #${orden.id_ordencompra} (ya tiene ${formatCurrency(facturado)} facturado).`
            : `Tomado de la OC #${orden.id_ordencompra}. No se puede modificar.`);
    } else {
        input.value = '';
        setText('valor-hint', 'Se toma de la orden de compra.');
    }
}

// Pinta el aviso de modalidad y muestra/bloquea el campo de cuotas
function actualizarModalidadPago() {
    actualizarBloqueoValor();
    const cond    = obtenerCondicionesPago();
    const caja    = document.getElementById('pago-modalidad');
    const icono   = document.getElementById('pago-modalidad-icono');
    const badge   = document.getElementById('pago-modalidad-badge');
    const input   = document.getElementById('new-num-cuotas');
    const fijas   = document.getElementById('cuotas-fijas');
    if (!caja || !input || !fijas) return;

    const ponerFijo = (texto, hint) => {
        input.style.display = 'none';
        input.min = 1;
        input.max = 1;
        input.value = 1;           // el input oculto se envía igual con el formulario
        fijas.style.display = '';
        setText('cuotas-fijas-texto', texto);
        setHintCuotas(hint);
    };

    if (cond.estado === 'sin-oc') {
        caja.dataset.estado = 'pendiente';
        if (icono) icono.className = 'fas fa-hand-holding-dollar';
        setText('pago-modalidad-titulo', 'Modalidad de pago');
        setText('pago-modalidad-detalle', 'Seleccione la orden de compra: ella define si la factura es de contado o a crédito.');
        if (badge) badge.style.display = 'none';
        ponerFijo('—', '');
    } else if (!cond.credito) {
        caja.dataset.estado = 'contado';
        if (icono) icono.className = 'fas fa-money-bill-wave';
        setText('pago-modalidad-titulo', 'Pago de contado');
        setText('pago-modalidad-detalle', `La orden de compra OC #${cond.orden.id_ordencompra} se pactó de contado. La factura se registra en una sola cuota.`);
        if (badge) { badge.textContent = 'Contado'; badge.style.display = ''; }
        ponerFijo('1 cuota (contado)', 'No se puede modificar: es un pago de contado.');
    } else {
        caja.dataset.estado = 'credito';
        if (icono) icono.className = 'fas fa-credit-card';
        setText('pago-modalidad-titulo', 'Pago a crédito');
        setText('pago-modalidad-detalle', `La orden de compra OC #${cond.orden.id_ordencompra} se pactó a crédito. Puede dividir la factura hasta en ${cond.max} cuota${cond.max !== 1 ? 's' : ''}.`);
        if (badge) { badge.textContent = `Hasta ${cond.max} cuota${cond.max !== 1 ? 's' : ''}`; badge.style.display = ''; }

        if (cond.max <= 1) {
            // Crédito, pero el proveedor solo pactó 1 cuota
            ponerFijo('1 cuota', 'El máximo pactado con el proveedor es 1 cuota.');
        } else {
            fijas.style.display = 'none';
            input.style.display = '';
            input.min = 1;
            input.max = cond.max;
            input.placeholder = `1 a ${cond.max}`;
            const actual = parseInt(input.value, 10);
            if (!actual || actual < 1) input.value = 1;
            else if (actual > cond.max) input.value = cond.max;
            setHintCuotas(`Entre 1 y ${cond.max} cuotas (máximo pactado con el proveedor).`);
        }
    }

    updateCuotaPreview();
}

// Valida el número de cuotas contra la modalidad. Devuelve el mensaje de
// error o '' si está bien.
function errorCuotas() {
    const cond = obtenerCondicionesPago();
    if (cond.estado !== 'ok') return '';   // ya lo marca la orden
    const n = parseInt(val('new-num-cuotas'), 10);
    if (!Number.isInteger(n) || n < 1) return 'Ingrese un número de cuotas válido.';
    if (n > cond.max) {
        return cond.credito
            ? `El máximo de cuotas pactado con el proveedor es ${cond.max}.`
            : 'Es un pago de contado: la factura va en 1 sola cuota.';
    }
    return '';
}

// ============================================================
// 2.1 ORDEN DE COMPRA DE LA FACTURA
// ============================================================
// (04-dic) Obligatoria: toda factura viene de una orden. Solo se listan las
// órdenes aprobadas con saldo por facturar. La búsqueda vive en su propio
// modal; el formulario solo guarda el id y muestra un resumen.
let ocPendiente = '';   // marcada dentro del modal, aún sin confirmar
let ocMetodo    = 'all';
// (01-dic) Paginación de la lista: 5 órdenes por página, la ventana no cambia de tamaño
const OC_POR_PAGINA = 5;
let ocPagina = 1;

function esCredito(orden) {
    return orden.met_pago === 't' || orden.met_pago === true;
}

function buscarOrden(idOC) {
    return (ordenesData || []).find(o => String(o.id_ordencompra) === String(idOC));
}

// Nombre del proveedor de una orden para mostrar en el selector. La columna
// que devuelve la consulta se llama "proveedor_nombre" (no "nom_tercero").
// Si por cualquier motivo no viene, se muestra al menos el NIT del
// proveedor en vez de dejarlo en blanco (o mostrar "undefined").
function nombreProveedorOC(orden) {
    const nombre = (orden?.proveedor_nombre ?? '').trim();
    if (nombre) return nombre;
    return orden?.id_proveedor ? `Proveedor NIT ${orden.id_proveedor}` : 'Proveedor desconocido';
}

// Valor a mostrar junto a la orden: si ya tiene algo facturado (orden
// parcialmente usada), se muestra el saldo disponible en vez del total,
// para que quede claro cuánto queda realmente por facturar.
function valorMostrarOC(orden) {
    const facturado = Number(orden?.val_facturado ?? 0);
    if (facturado > 0 && orden?.val_saldo_disponible != null) {
        return `${formatCurrency(orden.val_saldo_disponible)} disponible`;
    }
    return formatCurrency(orden?.val_total);
}

// ---- Resumen en el formulario ----
function renderOCSelected() {
    const idOC = val('new-id-ordencompra');
    const orden = idOC ? buscarOrden(idOC) : null;
    const caja = document.getElementById('oc-selected');

    const hayOrdenes = (ordenesData || []).length > 0;
    const btnBuscar  = document.getElementById('btn-open-oc-modal');
    const btnGuardar = document.getElementById('new-btn-save');
    if (btnBuscar)  btnBuscar.disabled  = !hayOrdenes;
    if (btnGuardar) btnGuardar.disabled = !hayOrdenes;
    caja?.classList.toggle('sin-ordenes', !hayOrdenes);

    if (!orden) {
        caja?.classList.remove('sel');
        setText('btn-open-oc-texto', 'Buscar orden');
        if (hayOrdenes) {
            setText('oc-selected-num', 'Ninguna orden seleccionada');
            setText('oc-selected-meta', 'Busque la orden de compra de la que viene esta factura.');
        } else {
            // Sin orden no se puede registrar ninguna factura
            setText('oc-selected-num', 'No hay órdenes de compra para facturar');
            setText('oc-selected-meta', 'Toda factura debe venir de una orden de compra aprobada con saldo por facturar. Pida a Compras que apruebe la orden.');
        }
        return;
    }

    caja?.classList.add('sel');
    setText('btn-open-oc-texto', 'Cambiar');
    setText('oc-selected-num', `OC #${orden.id_ordencompra} — ${nombreProveedorOC(orden)}`);
    setText('oc-selected-meta', `${formatDate(orden.fec_emision)} · ${orden.ciudad_nombre ?? ''} · ${esCredito(orden) ? 'Crédito' : 'Contado'} · ${valorMostrarOC(orden)}`);
}

function limpiarSeleccionOC() {
    setVal('new-id-ordencompra', '');
    ocPendiente = '';
    renderOCSelected();
    actualizarModalidadPago();
}

// ---- Lista dentro del modal ----
// Cambiar un filtro vuelve a la página 1. Al abrir el modal, renderOrdenes(true)
// va a la página donde está la orden ya elegida.
function filtrarOrdenes() {
    ocPagina = 1;
    renderOrdenes();
}

function renderOrdenes(irASeleccion = false) {
    const lista = document.getElementById('oc-list');
    if (!lista) return;

    const query  = val('oc-search').toLowerCase().trim();
    const prov   = val('oc-filtro-proveedor');
    const desde  = val('oc-fec-desde');
    const hasta  = val('oc-fec-hasta');

    const visibles = (ordenesData || []).filter(o => {
        const texto = `${o.id_ordencompra} ${nombreProveedorOC(o)}`.toLowerCase();
        if (query && !texto.includes(query)) return false;
        if (prov && o.id_proveedor !== prov) return false;
        if (desde && o.fec_emision < desde) return false;
        if (hasta && o.fec_emision > hasta) return false;
        if (ocMetodo === 'credito' && !esCredito(o)) return false;
        if (ocMetodo === 'contado' && esCredito(o)) return false;
        return true;
    });

    setText('oc-count', `${visibles.length} ${visibles.length === 1 ? 'orden' : 'órdenes'}`);

    // El proveedor bloqueado (por el proveedor ya elegido en el formulario)
    // no cuenta como "filtro activo" para mostrar el botón Limpiar, porque
    // Limpiar no puede (ni debe) quitarlo.
    const filtroProvEl  = document.getElementById('oc-filtro-proveedor');
    const provOpcional  = (filtroProvEl && !filtroProvEl.disabled) ? prov : '';

    const clearBtn = document.getElementById('btn-oc-clear');
    if (clearBtn) {
        // visibility (no display): el botón conserva su lugar y los filtros no saltan de línea
        clearBtn.style.visibility = (query || provOpcional || desde || hasta || ocMetodo !== 'all') ? 'visible' : 'hidden';
    }

    // Página a mostrar
    const paginas = Math.max(1, Math.ceil(visibles.length / OC_POR_PAGINA));
    if (irASeleccion && ocPendiente) {
        const pos = visibles.findIndex(o => String(o.id_ordencompra) === ocPendiente);
        if (pos >= 0) ocPagina = Math.floor(pos / OC_POR_PAGINA) + 1;
    }
    ocPagina = Math.min(Math.max(1, ocPagina), paginas);
    const ini    = (ocPagina - 1) * OC_POR_PAGINA;
    const pagina = visibles.slice(ini, ini + OC_POR_PAGINA);

    const slot = document.getElementById('oc-pag-slot');
    if (slot) slot.innerHTML = htmlPaginadorModal({ actual: ocPagina, paginas, ini, cantidad: pagina.length, total: visibles.length,
                                                    nombre: 'órdenes', attr: 'data-oc-pag', aria: 'Páginas de órdenes de compra' });

    if (visibles.length === 0) {
        lista.innerHTML = '<p class="oc-vacio">Ninguna orden coincide con estos filtros.</p>';
    } else {
        // (01-dic) Igual que las listas de cuotas y empleados: encabezado, filas
        // separadas por líneas y la página completada con filas vacías hasta 5
        const relleno = '<div class="oc-row oc-row-vacia" aria-hidden="true"></div>'.repeat(OC_POR_PAGINA - pagina.length);
        lista.innerHTML = `
            <div class="oc-row oc-row-cab" aria-hidden="true"><span></span><span>Orden de compra</span><span class="der">Valor</span></div>
        ` + pagina.map(o => `
            <label class="oc-row ${String(o.id_ordencompra) === ocPendiente ? 'sel' : ''}" data-id-oc="${escapeHtml(o.id_ordencompra)}">
                <input type="radio" name="rad_oc_sel" value="${escapeHtml(o.id_ordencompra)}"
                       ${String(o.id_ordencompra) === ocPendiente ? 'checked' : ''}>
                <span class="oc-row-info">
                    <span class="oc-row-num" title="OC #${escapeHtml(o.id_ordencompra)} — ${escapeHtml(nombreProveedorOC(o))}">OC #${escapeHtml(o.id_ordencompra)} — ${escapeHtml(nombreProveedorOC(o))}</span>
                    <span class="oc-row-meta">${formatDate(o.fec_emision)} · ${escapeHtml(o.ciudad_nombre ?? '')} · ${esCredito(o) ? 'Crédito' : 'Contado'}</span>
                </span>
                <span class="oc-row-valor">${valorMostrarOC(o)}</span>
            </label>
        `).join('') + relleno;

        // Solo las filas con orden (no el encabezado ni las vacías)
        lista.querySelectorAll('.oc-row[data-id-oc]').forEach(row => {
            row.addEventListener('click', () => {
                ocPendiente = row.dataset.idOc;
                lista.querySelectorAll('.oc-row[data-id-oc]').forEach(r => r.classList.remove('sel'));
                row.classList.add('sel');
                const btn = document.getElementById('btn-confirm-oc');
                if (btn) btn.disabled = false;
            });
        });
    }

    const btn = document.getElementById('btn-confirm-oc');
    if (btn) btn.disabled = !ocPendiente;
}

function clearOCFilters() {
    setVal('oc-search', '');
    // El filtro de proveedor solo se limpia si no está bloqueado por el
    // proveedor ya elegido en el formulario principal.
    const filtroProv = document.getElementById('oc-filtro-proveedor');
    if (filtroProv && !filtroProv.disabled) {
        setVal('oc-filtro-proveedor', '');
    }
    setFecha('oc-fec-desde', '');
    setFecha('oc-fec-hasta', '');
    ocMetodo = 'all';
    document.querySelectorAll('.oc-toggle').forEach(b => b.classList.remove('active'));
    document.querySelector('.oc-toggle[data-met="all"]')?.classList.add('active');
    filtrarOrdenes();
}

// ---- Abrir / cerrar el modal del selector ----
function openOCModal() {
    ocPendiente = val('new-id-ordencompra');

    // El filtro arranca en el proveedor ya elegido para la factura. Si ya hay
    // un proveedor elegido, el filtro se BLOQUEA para que solo se puedan ver
    // y seleccionar órdenes de ese proveedor (antes se podía cambiar/borrar
    // el filtro y elegir una orden de otro proveedor, que luego pisaba
    // silenciosamente el proveedor del formulario). Si aún no hay proveedor
    // elegido, el filtro queda libre y la orden que se elija define el
    // proveedor de la factura, como ya funcionaba.
    const prov = val('new-id-proveedor');
    setVal('oc-search', '');
    setVal('oc-filtro-proveedor', prov || '');
    setFecha('oc-fec-desde', '');
    setFecha('oc-fec-hasta', '');
    ocMetodo = 'all';
    document.querySelectorAll('.oc-toggle').forEach(b => b.classList.remove('active'));
    document.querySelector('.oc-toggle[data-met="all"]')?.classList.add('active');

    const filtroProv = document.getElementById('oc-filtro-proveedor');
    if (filtroProv) filtroProv.disabled = !!prov;
    setOCProvLockHint(prov);

    ocPagina = 1;
    renderOrdenes(true);   // abre en la página de la orden ya elegida (si hay)
    show('modal-oc');
}

// Muestra un aviso cuando el filtro de proveedor está bloqueado por el
// proveedor ya elegido en el formulario principal.
function setOCProvLockHint(prov) {
    const hint = document.getElementById('oc-prov-lock-hint');
    if (!hint) return;
    if (prov) {
        const selProv = document.getElementById('new-id-proveedor');
        const nombre  = selProv?.selectedOptions?.[0]?.textContent?.trim() ?? '';
        hint.textContent = `Mostrando solo órdenes de ${nombre}. Para ver otras, cambie el proveedor de la factura.`;
    } else {
        // (01-dic) La línea siempre se muestra (la ventana no cambia de alto)
        hint.textContent = 'El proveedor de la orden que elija pasará a la factura.';
    }
    hint.title = hint.textContent;
}

function closeOCModal() {
    cerrarSelectorFecha();
    hide('modal-oc');
}

function confirmOC() {
    if (!ocPendiente) return;

    const orden = buscarOrden(ocPendiente);
    setVal('new-id-ordencompra', ocPendiente);
    const errOC = document.getElementById('err-new-oc');
    if (errOC) ocultarFieldError(errOC, true);

    // La orden manda: su proveedor, su saldo por facturar (valor bloqueado)
    // y su modalidad de pago (contado / crédito) pasan a la factura.
    // El valor lo pone actualizarModalidadPago() → actualizarBloqueoValor().
    if (orden) {
        setVal('new-id-proveedor', orden.id_proveedor);
        updateVencimientoPreview();
    }

    renderOCSelected();
    actualizarModalidadPago();
    closeOCModal();
}

// ============================================================
// 3. MODAL: NUEVA FACTURA
// ============================================================
function openNewModal() {
    clearAllFieldErrors('new');
    limpiarSeleccionOC();
    setVal('new-id-factura', '');
    setVal('new-id-proveedor', '');
    setFecha('new-fec-emision', hoyLocal());
    setVal('new-val-factura', '');
    setVal('new-num-cuotas', '1');
    updateVencimientoPreview();
    actualizarModalidadPago();
    show('modal-new-factura');
}

function closeNewModal() {
    cerrarSelectorFecha();
    hide('modal-new-factura');
}

// ============================================================
// 4. MODAL: DETALLE DE FACTURA (con cuotas)
// ------------------------------------------------------------
// (detalle-factura 01-dic) Igual que el detalle de la nómina: datos de la
// factura, qué sigue según su estado y, por cada cuota, en qué cronograma
// va, en qué archivo plano (y si ya se descargó) y qué respondió el banco.
// El cronograma, el archivo y la respuesta los trae btn_ver_cuotas.
// ============================================================
let facturaActual = null;

// Estado de una cuota en el flujo de pago (lo deduce de lo que trae el servidor):
//   PAGADA · RECHAZADA · EN_BANCO · EN_ARCHIVO · PROGRAMADA · POR_PROGRAMAR
function estadoCuota(c) {
    if (esVerdadero(c.ind_pagada))           return 'PAGADA';
    if (!c.id_cronograma)                    return 'POR_PROGRAMAR';
    if (Number(c.estado_pago) === 3)         return 'RECHAZADA';
    if (!c.id_archivo_plano)                 return 'PROGRAMADA';
    if (!esVerdadero(c.archivo_generado))    return 'EN_ARCHIVO';
    return 'EN_BANCO';
}

const ESTADOS_CUOTA = {
    POR_PROGRAMAR: ['warn', 'Por programar'],
    PROGRAMADA:    ['info', 'Programada'],
    EN_ARCHIVO:    ['info', 'En archivo plano'],
    EN_BANCO:      ['info', 'Esperando banco'],
    RECHAZADA:     ['bad',  'Rechazada'],
    PAGADA:        ['ok',   'Pagada'],
};

// Qué sigue con la factura según el estado de sus cuotas (la primera que aplique)
function avisoFactura(cuotas) {
    const est = cuotas.map(estadoCuota);
    const hay = e => est.includes(e);
    let icono = 'fa-info-circle';
    let texto;
    // Textos cortos: el aviso ocupa una sola línea (la ventana es de alto fijo)
    if (est.length > 0 && est.every(e => e === 'PAGADA')) {
        texto = 'El banco aprobó el pago de todas las cuotas: la factura está pagada.';
    } else if (hay('RECHAZADA')) {
        icono = 'fa-circle-exclamation';
        texto = 'El banco rechazó cuotas: revise la cuenta del proveedor y prográmelas en un cronograma nuevo.';
    } else if (hay('POR_PROGRAMAR')) {
        texto = 'Hay cuotas sin programar: inclúyalas en un cronograma en «Cronograma de pagos».';
    } else if (hay('PROGRAMADA')) {
        texto = 'Las cuotas ya están en un cronograma. Falta generar su archivo plano en «Archivo plano».';
    } else if (hay('EN_ARCHIVO')) {
        texto = 'El archivo plano está sin descargar. Descárguelo en «Archivo plano» para el banco.';
    } else if (hay('EN_BANCO')) {
        texto = 'El archivo ya se descargó. Falta registrar la respuesta en «Historial de pagos».';
    } else {
        return '';
    }
    return `<p class="config-hint" title="${texto}"><i class="fas ${icono}"></i><span>${texto}</span></p>`;
}

// Cronogramas / archivos distintos en que van las cuotas (para el resumen de arriba)
function resumenCronogramas(cuotas) {
    const vistos = new Map();
    cuotas.forEach(c => {
        if (c.id_cronograma && !vistos.has(String(c.id_cronograma))) vistos.set(String(c.id_cronograma), c);
    });
    if (vistos.size === 0) return 'Sin programar';
    // Una sola línea: el cronograma más reciente y "+N" si hay más (el detalle va en cada cuota)
    const [c, ...otros] = [...vistos.values()].sort((a, b) => Number(b.id_cronograma) - Number(a.id_cronograma));
    const todos = [c, ...otros].map(x => `${x.nom_cronograma} (#${x.id_cronograma})`).join(', ');
    return `<span class="cxp-dato-linea" title="${escapeHtml(todos)}"><span class="cxp-dato-corta">${escapeHtml(c.nom_cronograma)} (#${escapeHtml(c.id_cronograma)}) · ${escapeHtml(formatDate(fechaCorta(c.fec_programacion)))}</span>${otros.length ? `<span class="cxp-dato-mas">+${otros.length}</span>` : ''}</span>`;
}

function resumenArchivos(cuotas) {
    const vistos = new Map();
    cuotas.forEach(c => {
        if (c.id_archivo_plano && !vistos.has(String(c.id_archivo_plano))) vistos.set(String(c.id_archivo_plano), c);
    });
    if (vistos.size === 0) {
        return cuotas.some(c => c.id_cronograma && !esVerdadero(c.ind_pagada)) ? badgeArchivo(false, false) : '—';
    }
    // Una sola línea: el archivo más reciente y "+N" si hay más (el detalle va en cada cuota)
    const [c, ...otros] = [...vistos.values()].sort((a, b) => Number(b.id_archivo_plano) - Number(a.id_archivo_plano));
    const todos = [c, ...otros].map(x => `${x.nom_archivo} (#${x.id_archivo_plano})`).join(', ');
    return `<span class="cxp-dato-linea cxp-archivo-linea" title="${escapeHtml(todos)}"><span class="cxp-dato-corta">${escapeHtml(c.nom_archivo)} (#${escapeHtml(c.id_archivo_plano)})</span>${badgeArchivo(true, c.archivo_generado)}${otros.length ? `<span class="cxp-dato-mas">+${otros.length}</span>` : ''}</span>`;
}

function filaCuota(c) {
    const est = estadoCuota(c);
    const [tono, txt] = ESTADOS_CUOTA[est];
    const rech = Number(c.cant_rechazos) || 0;

    const crono = c.id_cronograma
        ? `<b title="${escapeHtml(c.nom_cronograma)}">${escapeHtml(c.nom_cronograma)}</b><small>#${escapeHtml(c.id_cronograma)} · ${escapeHtml(formatDate(fechaCorta(c.fec_programacion)))}</small>`
        : '<small class="cxp-cuota-vacio">Sin programar</small>';

    const archivo = c.id_archivo_plano
        ? `<b title="${escapeHtml(c.nom_archivo)}">${escapeHtml(c.nom_archivo)}</b><small class="cxp-archivo-linea">#${escapeHtml(c.id_archivo_plano)} ${badgeArchivo(true, c.archivo_generado, true)}</small>`
        : (c.id_cronograma && est !== 'PAGADA' ? badgeArchivo(false, false, true) : '<small class="cxp-cuota-vacio">—</small>');

    // Debajo del estado, en UNA sola línea (las filas son de alto fijo): fecha
    // del pago, o motivo del rechazo y rechazos anteriores. Si no cabe se corta
    // con "…" y el texto completo sale al pasar el mouse (title).
    let nota = '';
    if (est === 'PAGADA' && c.fec_pago) {
        nota = `<small>Pagada el ${escapeHtml(formatDate(fechaCorta(c.fec_pago)))}</small>`;
    } else {
        const anteriores = est === 'RECHAZADA' ? rech - 1 : rech;
        const partes = [];
        if (est === 'RECHAZADA') partes.push(...[c.id_codigo, c.des_motivo].filter(Boolean).map(escapeHtml));
        if (anteriores > 0) partes.push(`${anteriores} rechazo${anteriores !== 1 ? 's' : ''} anterior${anteriores !== 1 ? 'es' : ''}`);
        if (partes.length) {
            const m = partes.join(' · ');
            nota = `<small class="cxp-cuota-motivo" title="${m}">${m}</small>`;
        }
    }

    return `
        <div class="cxp-cuota${est === 'RECHAZADA' ? ' rechazada' : ''}">
            <span class="cxp-cuota-num"><b>Cuota ${escapeHtml(c.id_cuota)}</b><small>Vence ${escapeHtml(formatDate(fechaCorta(c.fec_vencimiento)))}</small></span>
            <span data-label="Cronograma">${crono}</span>
            <span data-label="Archivo plano">${archivo}</span>
            <span data-label="Estado"><span class="badge ${tono}">${txt}</span>${nota}</span>
            <span class="cxp-cuota-valor" data-label="Valor">${formatCurrency(c.val_cuota)}</span>
        </div>`;
}

// ---------- Cuotas del detalle: paginadas de a 6 (igual que los empleados de la nómina) ----------
const CUOTAS_POR_PAGINA = 4;   // (01-dic) 4 por página: la ventana entra sin barra de desplazamiento
let cuotasFactura = [];   // cuotas de la factura abierta (las trae btn_ver_cuotas)
let cuotasPagina  = 1;

function renderCuotasFactura() {
    const lista = document.getElementById('cuotas-list');
    if (!lista) return;
    const total   = cuotasFactura.length;
    const paginas = Math.max(1, Math.ceil(total / CUOTAS_POR_PAGINA));
    cuotasPagina  = Math.min(Math.max(1, cuotasPagina), paginas);

    const ini    = (cuotasPagina - 1) * CUOTAS_POR_PAGINA;
    const pagina = cuotasFactura.slice(ini, ini + CUOTAS_POR_PAGINA);

    // Mismo paginador (y mismas clases) que el de los empleados de la nómina
    const paginador = htmlPaginadorModal({ actual: cuotasPagina, paginas, ini, cantidad: pagina.length, total,
                                           nombre: 'cuotas', attr: 'data-cuota-pag', aria: 'Páginas de cuotas' });

    // La página siempre se completa con filas vacías hasta 4 (aunque la factura
    // tenga 1 sola cuota): la ventana tiene el mismo alto en todas las facturas
    const relleno = '<div class="cxp-cuota cxp-cuota-vacia" aria-hidden="true"></div>'.repeat(CUOTAS_POR_PAGINA - pagina.length);

    lista.innerHTML = `
        <div class="cxp-cuotas-lista">
            <div class="cxp-cuota cxp-cuota-cab" aria-hidden="true">
                <span>Cuota</span><span>Cronograma</span><span>Archivo plano</span><span>Estado</span><span class="der">Valor</span>
            </div>
            ${pagina.map(filaCuota).join('')}
            ${relleno}
        </div>`;
    // El paginador va en el pie de la ventana (siempre visible, sin scroll)
    const slot = document.getElementById('cuotas-pag-slot');
    if (slot) slot.innerHTML = paginador;
}

function limpiarPaginadorCuotas() {
    const slot = document.getElementById('cuotas-pag-slot');
    if (slot) slot.innerHTML = '';
}

function openDetailModal(idFactura) {
    const factura = facturasData.find(f => parseInt(f.id_factura, 10) === idFactura);
    if (!factura) return;
    facturaActual = factura;

    const estado   = estadoFactura(factura);
    const estadoTx = { pagada: 'Pagada', vencida: 'Vencida', pendiente: 'En deuda' }[estado];
    const pagado   = Math.max(0, (Number(factura.val_factura) || 0) - (Number(factura.val_saldo) || 0));
    const oc       = factura.id_ordencompra
        ? `<span class="badge oc-tag">Orden de compra #${escapeHtml(factura.id_ordencompra)}</span>`
        : '—';   // (04-dic) toda factura tiene orden de compra
    const cargando = '<span class="cxp-dato-cargando">Cargando…</span>';

    setText('detail-title', `Factura #${factura.id_factura}`);
    setText('detail-subtitle', `${factura.nom_tercero} — ${estadoTx}`);

    const content = document.getElementById('detail-content');
    content.innerHTML = `
        <div id="detail-aviso" class="cxp-aviso"></div>
        <div class="detail-grid">
            <div class="detail-item cxp-dato-ancho"><span class="detail-label">Proveedor · NIT ${escapeHtml(factura.id_proveedor)}</span><span class="detail-value" title="${escapeHtml(factura.nom_tercero)}">${escapeHtml(factura.nom_tercero)}</span></div>
            <div class="detail-item"><span class="detail-label">Origen</span><span class="detail-value">${oc}</span></div>
            <div class="detail-item"><span class="detail-label">Estado</span><span class="detail-value">${BADGE_FACTURA[estado]}</span></div>
            <div class="detail-item"><span class="detail-label">Emisión · Vencimiento</span><span class="detail-value">${formatDate(fechaCorta(factura.fec_emision))} · ${formatDate(fechaCorta(factura.fec_vencimiento))}</span></div>
            <div class="detail-item"><span class="detail-label">Cuotas pagadas</span><span class="detail-value" id="detail-cuotas-pagadas">${cargando}</span></div>
            <div class="detail-item"><span class="detail-label">Valor factura</span><span class="detail-value">${formatCurrency(factura.val_factura)}</span></div>
            <div class="detail-item"><span class="detail-label">Pagado</span><span class="detail-value">${formatCurrency(pagado)}</span></div>
            <div class="detail-item"><span class="detail-label">Saldo pendiente</span><span class="detail-value">${formatCurrency(factura.val_saldo)}</span></div>
            <div class="detail-item cxp-dato-crono"><span class="detail-label">Cronograma</span><span class="detail-value" id="detail-cronograma">${cargando}</span></div>
            <div class="detail-item cxp-dato-ancho"><span class="detail-label">Archivo plano</span><span class="detail-value" id="detail-archivo">${cargando}</span></div>
        </div>
        <h4 class="detail-subheading"><i class="fas fa-list"></i> Cuotas (${escapeHtml(factura.num_cuotas)})</h4>
        <div id="cuotas-list" class="cxp-lista-fija">
            <div class="empty-state"><i class="fas fa-spinner fa-spin"></i><p>Cargando cuotas...</p></div>
        </div>
    `;

    cuotasFactura = [];
    cuotasPagina  = 1;
    limpiarPaginadorCuotas();
    show('modal-detail');

    // Si falla la carga, los datos que dependen de las cuotas quedan en "—"
    const sinDatos = () => ['detail-cuotas-pagadas', 'detail-cronograma', 'detail-archivo'].forEach(id => setText(id, '—'));

    // Cargar cuotas (con cronograma, archivo plano y respuesta del banco) vía fetch
    const formData = new FormData();
    formData.append('btn_ver_cuotas', '1');
    formData.append('hid_id_factura', factura.id_factura);

    fetch(window.location.href, { method: 'POST', body: formData })
        .then(res => res.text())
        .then(text => {
            let result;
            try { result = JSON.parse(text); } catch (e) { result = { success: false, message: 'Respuesta inválida del servidor' }; }
            if (facturaActual !== factura) return;   // el usuario abrió otra mientras cargaba
            const cuotasList = document.getElementById('cuotas-list');
            if (!cuotasList) return;

            // Error del servidor: se muestra el mensaje real en vez de "no hay cuotas"
            if (!result.success) {
                sinDatos();
                cuotasList.innerHTML = `<p class="tcx-lista-msg error">${escapeHtml(result.message || 'Error al cargar las cuotas.')}</p>`;
                return;
            }

            const cuotas = result.cuotas || [];
            if (cuotas.length === 0) {
                sinDatos();
                cuotasList.innerHTML = '<p class="tcx-lista-msg">No se encontraron cuotas para esta factura.</p>';
                return;
            }

            const pagadas = cuotas.filter(c => esVerdadero(c.ind_pagada)).length;
            setText('detail-cuotas-pagadas', `${pagadas} de ${cuotas.length}`);
            document.getElementById('detail-cronograma').innerHTML = resumenCronogramas(cuotas);
            document.getElementById('detail-archivo').innerHTML    = resumenArchivos(cuotas);
            document.getElementById('detail-aviso').innerHTML      = avisoFactura(cuotas);

            cuotasFactura = cuotas;
            cuotasPagina  = 1;
            renderCuotasFactura();
        })
        .catch(() => {
            if (facturaActual !== factura) return;
            sinDatos();
            const cuotasList = document.getElementById('cuotas-list');
            if (cuotasList) cuotasList.innerHTML = '<p class="tcx-lista-msg error">Error al cargar las cuotas.</p>';
        });
}

function closeDetailModal() {
    facturaActual = null;
    limpiarPaginadorCuotas();
    hide('modal-detail');
}


// ============================================================
// 5. LISTA: SECCIONES, INDICADORES, FILTROS, ORDEN Y PAGINADOR
// Las tablas las pinta este archivo desde facturasData y cxpNominaData (PHP).
// Dos secciones (Facturas / Nómina), cada una con su tabla, sus filtros y su
// orden; el paginador es uno solo. Paginador y orden: componentes
// compartidos del ERP (erp_ui.js) — GUIA_PANTALLAS_ERP §4-§5.
// Sin botón de "ver": clic (o Enter/espacio) en la fila abre el detalle.
// La sección se recuerda en sessionStorage (al recargar se queda en la misma).
// ============================================================
const SECCIONES_CXP = ['facturas', 'nomina'];
let seccion = 'facturas';
let pag = null, orden = null, ordenNom = null;
const normFac = t => (window.erpNormalizar ? erpNormalizar(t) : String(t ?? '').toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '').trim());
const datosFac = () => (typeof facturasData !== 'undefined' && Array.isArray(facturasData) ? facturasData : []);
const facturaPagada = f => f.ind_estado === 't' || f.ind_estado === true;
const fechaCorta = v => String(v || '').slice(0, 10);

// 'pagada' | 'vencida' | 'pendiente'
function estadoFactura(f) {
    if (facturaPagada(f)) return 'pagada';
    return fechaCorta(f.fec_vencimiento) < hoyLocal() ? 'vencida' : 'pendiente';
}

// Indicador n (1..4): etiqueta, icono, valor y texto de ayuda
function poneIndicador(n, valorId, label, icono, valor, hint, hintId = null) {
    setText(`stat-${n}-label`, label);
    const ico = document.getElementById(`stat-${n}-icono`);
    if (ico && icono) ico.className = `fas ${icono}`;
    setText(valorId, valor);
    setText(hintId || `stat-${n}-hint`, hint);
}

function updateStats() {
    if (seccion === 'nomina') { updateStatsNomina(); return; }
    poneIndicador(1, 'stat-total', 'Total facturas', 'fa-file-invoice-dollar', datosFac().length, 'Registradas');
    poneIndicador(2, 'stat-pendientes', 'En deuda', 'fa-clock', 0, 'Con saldo por pagar');
    poneIndicador(3, 'stat-vencidas', 'Vencidas', 'fa-exclamation-triangle', 0, 'Pasaron su vencimiento');
    poneIndicador(4, 'stat-saldo', 'Saldo por pagar', 'fa-coins', '$0', '', 'stat-saldo-hint');
    const data = datosFac();
    const cuenta = { pagada: 0, vencida: 0, pendiente: 0 };
    let saldo = 0;
    data.forEach(f => {
        const e = estadoFactura(f);
        cuenta[e]++;
        if (e !== 'pagada') saldo += Number(f.val_saldo) || 0;
    });
    const enDeuda = cuenta.pendiente + cuenta.vencida;
    setText('stat-total', data.length);
    setText('stat-pendientes', enDeuda);
    setText('stat-vencidas', cuenta.vencida);
    setText('stat-saldo', formatCurrency(saldo));
    setText('stat-saldo-hint', `De ${enDeuda} factura${enDeuda === 1 ? '' : 's'} en deuda`);
    setText('fac-cnt-all', data.length);
    setText('fac-cnt-pendiente', enDeuda);
    setText('fac-cnt-vencida', cuenta.vencida);
    setText('fac-cnt-pagada', cuenta.pagada);
}

function prepararLista() {
    if (!pag && window.ErpPaginador) {
        pag = ErpPaginador.crear({ lista: document.getElementById('facturas-tbody'), onCambio: renderActual, tam: 25 });
    }
    if (!ordenNom && window.ErpOrden) {
        ordenNom = ErpOrden.crear({
            tabla: document.getElementById('cxpn-table'),
            columnas: {
                'Nómina':     { valor: n => n.nom_cxp_nomina },
                'Periodo':    { valor: n => `${n.ano_nomina}-${String(n.mes_nomina).padStart(2, '0')}-${n.val_periodo}` },
                'Recibida':   { valor: n => String(n.fec_envio || '').slice(0, 19), tipo: 'fecha' },
                'Empleados':  { valor: n => Number(n.cant_empleados) || 0, tipo: 'numero' },
                'Total':      { valor: n => Number(n.val_total) || 0, tipo: 'numero' },
                'Cronograma': { valor: n => fechaCorta(n.fec_programacion) || '9999', tipo: 'fecha' },
                'Estado':     { valor: n => ORDEN_ESTADO_NOMINA[n.estado] ?? 9, tipo: 'numero' },
            },
            onCambio: () => { if (pag) pag.inicio(); renderActual(); },
        });
    }
    if (!orden && window.ErpOrden) {
        orden = ErpOrden.crear({
            tabla: document.getElementById('facturas-table'),
            columnas: {
                'Factura':         { valor: f => Number(f.id_factura), tipo: 'numero' },
                'Orden de compra': { valor: f => (f.id_ordencompra ? Number(f.id_ordencompra) : null), tipo: 'numero' },
                'Proveedor':       { valor: f => f.nom_tercero },
                'Emisión':         { valor: f => fechaCorta(f.fec_emision), tipo: 'fecha' },
                'Vencimiento':     { valor: f => fechaCorta(f.fec_vencimiento), tipo: 'fecha' },
                'Valor':           { valor: f => Number(f.val_factura) || 0, tipo: 'numero' },
                'Saldo':           { valor: f => Number(f.val_saldo) || 0, tipo: 'numero' },
                'Cuotas':          { valor: f => Number(f.num_cuotas) || 0, tipo: 'numero' },
                'Estado':          { valor: f => ({ vencida: 0, pendiente: 1, pagada: 2 })[estadoFactura(f)], tipo: 'numero' },
            },
            onCambio: () => { if (pag) pag.inicio(); renderFacturas(); },
        });
    }
}

function hayFiltros() {
    const filtro = seccion === 'nomina' ? 'cxpn-filtro-estado' : 'factura-filtro-estado';
    return val('factura-search').trim() !== '' || (val(filtro) || 'all') !== 'all';
}

function getFilteredFacturas() {
    const q = normFac(val('factura-search'));
    const filtro = val('factura-filtro-estado') || 'all';
    return datosFac().filter(f => {
        const e = estadoFactura(f);
        if (filtro === 'pendiente' && e === 'pagada') return false;   // "En deuda" incluye las vencidas
        if (filtro === 'vencida' && e !== 'vencida') return false;
        if (filtro === 'pagada' && e !== 'pagada') return false;
        if (q && !normFac(`${f.id_factura} ${f.id_ordencompra ? 'OC ' + f.id_ordencompra : ''} ${f.nom_tercero} ${f.id_proveedor}`).includes(q)) return false;
        return true;
    });
}

function applyFilters() {
    if (pag) pag.inicio();
    renderActual();
}

function clearFilters() {
    setVal('factura-search', '');
    setVal('factura-filtro-estado', 'all');
    setVal('cxpn-filtro-estado', 'all');
    if (window.ErpFiltros) ErpFiltros.sincronizar();
    applyFilters();
}

// Pinta la lista de la sección activa
function renderActual() {
    if (seccion === 'nomina') renderNominas();
    else renderFacturas();
}

function cambiarSeccion(nueva, guardar = true) {
    if (!SECCIONES_CXP.includes(nueva)) nueva = 'facturas';
    seccion = nueva;
    const esNomina = nueva === 'nomina';

    document.querySelectorAll('#mod-cuentasxpagar .ap-tab').forEach(tab => {
        const activa = tab.dataset.tab === nueva;
        tab.classList.toggle('active', activa);
        tab.setAttribute('aria-selected', activa ? 'true' : 'false');
    });
    const tFac = document.getElementById('facturas-table');
    const tNom = document.getElementById('cxpn-table');
    if (tFac) tFac.hidden = esNomina;
    if (tNom) tNom.hidden = !esNomina;
    const gFac = document.getElementById('fac-filtros');
    const gNom = document.getElementById('cxpn-filtros');
    if (gFac) gFac.hidden = esNomina;
    if (gNom) gNom.hidden = !esNomina;

    // Las facturas se registran aquí; las nóminas las envía Gestión Humana
    const btnNueva = document.getElementById('btn-add-factura');
    if (btnNueva) btnNueva.hidden = esNomina;

    const buscador = document.getElementById('factura-search');
    if (buscador) {
        buscador.placeholder = esNomina
            ? 'Buscar por nombre, periodo o cronograma...'
            : 'Buscar por proveedor, NIT, factura u orden...';
    }

    if (guardar) {
        try { sessionStorage.setItem('cuentasxpagar_seccion', nueva); } catch (e) { /* sin almacenamiento */ }
    }
    updateStats();
    clearFilters();
    if (window.ErpListaFija) ErpListaFija.ajustar();
}

function seccionGuardada() {
    const delHash = location.hash.slice(1);
    if (SECCIONES_CXP.includes(delHash)) return delHash;
    try { return sessionStorage.getItem('cuentasxpagar_seccion') || 'facturas'; } catch (e) { return 'facturas'; }
}

const BADGE_FACTURA = {
    pagada:    '<span class="badge ok">Pagada</span>',
    vencida:   '<span class="badge bad">Vencida</span>',
    pendiente: '<span class="badge warn">En deuda</span>',
};

// Lista: filtrar → contar → ordenar → paginar → pintar
function renderFacturas() {
    prepararLista();
    let filas = getFilteredFacturas();
    setText('facturas-count', `${filas.length} resultado${filas.length !== 1 ? 's' : ''}`);
    const btnClear = document.getElementById('btn-clear-filters');
    if (btnClear) btnClear.hidden = !hayFiltros();

    const tbody = document.getElementById('facturas-tbody');
    if (!tbody) return;
    if (filas.length === 0) {
        const hayDatos = datosFac().length > 0;
        tbody.innerHTML = `<tr><td colspan="9"><div class="empty-state">
            <i class="fas ${hayDatos ? 'fa-search' : 'fa-file-invoice'}"></i>
            <p>${hayDatos ? 'Ninguna factura coincide con los filtros' : 'No hay facturas para mostrar'}</p>
            <span>${hayDatos ? 'Cambie la búsqueda o use «Limpiar»' : 'Use «Nueva factura» para registrar la primera'}</span>
        </div></td></tr>`;
        if (pag) pag.paginar([]);
        return;
    }
    if (orden) filas = orden.ordenar(filas);
    const pagina = pag ? pag.paginar(filas) : filas;
    tbody.innerHTML = pagina.map(f => {
        const id = escapeHtml(f.id_factura);
        return `<tr data-fila-abre data-id="${id}" tabindex="0" aria-label="Ver la factura ${id}">
            <td class="tcx-num"><span class="tcx-fuerte">#${id}</span></td>
            <td>${f.id_ordencompra ? `<span class="badge oc-tag">Orden de compra #${escapeHtml(f.id_ordencompra)}</span>` : '—'}</td>
            <td><span class="tcx-fuerte">${escapeHtml(f.nom_tercero)}</span><span class="tcx-sub">${escapeHtml(f.id_proveedor)}</span></td>
            <td class="tcx-num">${escapeHtml(formatDate(fechaCorta(f.fec_emision)))}</td>
            <td class="tcx-num">${escapeHtml(formatDate(fechaCorta(f.fec_vencimiento)))}</td>
            <td class="text-right tcx-num">${formatCurrency(f.val_factura)}</td>
            <td class="text-right tcx-num">${formatCurrency(f.val_saldo)}</td>
            <td class="text-center tcx-num">${escapeHtml(f.num_cuotas)}</td>
            <td>${BADGE_FACTURA[estadoFactura(f)]}</td>
        </tr>`;
    }).join('');
}

// ============================================================
// 5.1 NÓMINAS POR PAGAR (cxp-nomina 30-nov)
// ------------------------------------------------------------
// Las envía Gestión Humana con «Enviar a Tesorería». El estado lo calcula
// la base de datos (fun_estado_cxp_nomina):
//   PENDIENTE → PROGRAMADA → EN_ARCHIVO → EN_BANCO → PAGADA / CON_RECHAZOS
//   DEVUELTA: Tesorería la devolvió a Gestión Humana.
// Solo una nómina PENDIENTE (sin cronograma) se puede devolver.
// ============================================================
const datosNom = () => (typeof cxpNominaData !== 'undefined' && Array.isArray(cxpNominaData) ? cxpNominaData : []);
const MESES_CORTO_NOM = ['Ene', 'Feb', 'Mar', 'Abr', 'May', 'Jun', 'Jul', 'Ago', 'Sep', 'Oct', 'Nov', 'Dic'];
const MESES_NOM = ['Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio', 'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre'];

const ESTADOS_NOMINA = {
    PENDIENTE:    { tono: 'warn', texto: 'Por programar',    filtro: 'por_programar' },
    PROGRAMADA:   { tono: 'info', texto: 'Programada',       filtro: 'en_tramite' },
    EN_ARCHIVO:   { tono: 'info', texto: 'En archivo plano', filtro: 'en_tramite' },
    EN_BANCO:     { tono: 'info', texto: 'Esperando banco',  filtro: 'en_tramite' },
    PAGADA:       { tono: 'ok',   texto: 'Pagada',           filtro: 'pagada' },
    CON_RECHAZOS: { tono: 'bad',  texto: 'Con rechazos',     filtro: 'pagada' },
    DEVUELTA:     { tono: 'mute', texto: 'Devuelta',         filtro: 'devuelta' },
};
const ORDEN_ESTADO_NOMINA = { PENDIENTE: 0, CON_RECHAZOS: 1, PROGRAMADA: 2, EN_ARCHIVO: 3, EN_BANCO: 4, PAGADA: 5, DEVUELTA: 6 };

const estadoNom = n => ESTADOS_NOMINA[n.estado] || ESTADOS_NOMINA.PENDIENTE;
const badgeNomina = n => `<span class="badge ${estadoNom(n).tono}">${estadoNom(n).texto}</span>`;

// "Nov 2026 · 2.ª quincena"
function periodoNomina(n, largo = false) {
    const mes = Number(n.mes_nomina) - 1;
    const quincena = Number(n.val_periodo) === 1 ? '1.ª quincena' : '2.ª quincena';
    return `${(largo ? MESES_NOM : MESES_CORTO_NOM)[mes] || n.mes_nomina} ${n.ano_nomina} · ${quincena}`;
}

// "2026-11-30 10:58:02.123" → "30/11/2026 10:58"
function fechaHora(ts) {
    if (!ts) return '—';
    const [f, h = ''] = String(ts).split(/[ T]/);
    return `${formatDate(f)} ${h.slice(0, 5)}`.trim();
}

function updateStatsNomina() {
    const data = datosNom();
    const cuenta = {};
    data.forEach(n => { cuenta[n.estado] = (cuenta[n.estado] || 0) + 1; });
    const enTramite = data.filter(n => estadoNom(n).filtro === 'por_programar' || estadoNom(n).filtro === 'en_tramite');
    const porPagar = enTramite.reduce((t, n) => t + (Number(n.val_total) || 0), 0);
    const porFiltro = f => data.filter(n => estadoNom(n).filtro === f).length;

    poneIndicador(1, 'stat-total', 'Nóminas recibidas', 'fa-users', data.length, 'Enviadas por Gestión Humana');
    poneIndicador(2, 'stat-pendientes', 'Por programar', 'fa-clock', cuenta.PENDIENTE || 0, 'Falta incluirlas en un cronograma');
    poneIndicador(3, 'stat-vencidas', 'Con rechazos', 'fa-circle-exclamation', cuenta.CON_RECHAZOS || 0, 'Gestión Humana corrige y reenvía');
    poneIndicador(4, 'stat-saldo', 'Por pagar', 'fa-coins', formatCurrency(porPagar),
        `De ${enTramite.length} nómina${enTramite.length === 1 ? '' : 's'} sin pagar`, 'stat-saldo-hint');

    setText('cxpn-cnt-all', data.length);
    ['por_programar', 'en_tramite', 'pagada', 'devuelta'].forEach(f => setText(`cxpn-cnt-${f}`, porFiltro(f)));
}

function getFilteredNominas() {
    const q = normFac(val('factura-search'));
    const filtro = val('cxpn-filtro-estado') || 'all';
    return datosNom().filter(n => {
        if (filtro !== 'all' && estadoNom(n).filtro !== filtro) return false;
        if (q && !normFac(`${n.id_cxp_nomina} ${n.nom_cxp_nomina} ${periodoNomina(n, true)} ${n.ano_nomina}-${String(n.mes_nomina).padStart(2, '0')} ${n.nom_cronograma || ''} ${estadoNom(n).texto}`).includes(q)) return false;
        return true;
    });
}

// Cronograma (y archivo plano) en que va la nómina
function celdaCronogramaNomina(n) {
    if (!n.id_cronograma) {
        return n.estado === 'DEVUELTA'
            ? '<span class="tcx-sub">—</span>'
            : '<span class="cxpn-sin-crono"><i class="fas fa-calendar-plus" aria-hidden="true"></i> Sin programar</span>';
    }
    // (detalle-factura 01-dic) El estado del archivo va como insignia de color
    const archivo = n.id_archivo_plano
        ? `Archivo #${escapeHtml(n.id_archivo_plano)} ${badgeArchivo(true, n.archivo_generado, true)}`
        : badgeArchivo(false, false, true);
    return `<span class="tcx-fuerte">${escapeHtml(n.nom_cronograma)}</span>
            <span class="tcx-sub cxp-archivo-linea">${escapeHtml(formatDate(fechaCorta(n.fec_programacion)))} · ${archivo}</span>`;
}

function renderNominas() {
    prepararLista();
    let filas = getFilteredNominas();
    setText('facturas-count', `${filas.length} resultado${filas.length !== 1 ? 's' : ''}`);
    const btnClear = document.getElementById('btn-clear-filters');
    if (btnClear) btnClear.hidden = !hayFiltros();

    const tbody = document.getElementById('cxpn-tbody');
    if (!tbody) return;
    if (filas.length === 0) {
        const hayDatos = datosNom().length > 0;
        tbody.innerHTML = `<tr><td colspan="7"><div class="empty-state">
            <i class="fas ${hayDatos ? 'fa-search' : 'fa-users'}"></i>
            <p>${hayDatos ? 'Ninguna nómina coincide con los filtros' : 'No hay nóminas por pagar'}</p>
            <span>${hayDatos ? 'Cambie la búsqueda o use «Limpiar»' : 'Aparecen aquí cuando Gestión Humana pulsa «Enviar a Tesorería» en Liquidar Nómina'}</span>
        </div></td></tr>`;
        if (pag) pag.paginar([]);
        return;
    }
    if (ordenNom) filas = ordenNom.ordenar(filas);
    const pagina = pag ? pag.paginar(filas) : filas;
    tbody.innerHTML = pagina.map(n => {
        const id = escapeHtml(n.id_cxp_nomina);
        const rech = Number(n.cant_rechazados) || 0;
        const notaEstado = n.estado === 'CON_RECHAZOS'
            ? `<span class="tcx-sub">${rech} rechazado${rech !== 1 ? 's' : ''} · ${Number(n.cant_aprobados) || 0} pagado${Number(n.cant_aprobados) !== 1 ? 's' : ''}</span>`
            : n.estado === 'DEVUELTA' && n.fec_devolucion
                ? `<span class="tcx-sub">${escapeHtml(fechaHora(n.fec_devolucion))}</span>` : '';
        return `<tr data-fila-abre data-id="${id}" tabindex="0" aria-label="Ver la nómina ${escapeHtml(n.nom_cxp_nomina)}"${n.estado === 'DEVUELTA' ? ' class="tcx-fila-borrada"' : ''}>
            <td><span class="tcx-fuerte">${escapeHtml(n.nom_cxp_nomina)}</span><span class="tcx-sub">#${id}${Number(n.num_envio) > 1 ? ` · reenvío ${escapeHtml(n.num_envio)}` : ''}</span></td>
            <td>${escapeHtml(periodoNomina(n))}</td>
            <td class="tcx-num">${escapeHtml(fechaHora(n.fec_envio))}${n.nom_usuario_envio || n.id_usuario_envio ? `<span class="tcx-sub">${escapeHtml(n.nom_usuario_envio || n.id_usuario_envio)}</span>` : ''}</td>
            <td class="text-center tcx-num">${escapeHtml(n.cant_empleados)}</td>
            <td class="text-right tcx-num"><span class="tcx-fuerte">${formatCurrency(n.val_total)}</span></td>
            <td>${celdaCronogramaNomina(n)}</td>
            <td><div class="tcx-estado">${badgeNomina(n)}${notaEstado}</div></td>
        </tr>`;
    }).join('');
}

// ---------- Detalle de una nómina ----------
let nominaActual = null;

const RESPUESTA_BANCO_NOM = {
    2: ['ok',   'Aprobado'],
    3: ['bad',  'Rechazado'],
    1: ['warn', 'Pendiente'],
};

// ---------- Empleados del detalle: paginados de a 6 ----------
const EMP_POR_PAGINA = 4;   // (01-dic) igual que las cuotas de la factura: misma ventana, sin scroll
let empNomina       = [];   // empleados de la nómina abierta (los trae btn_ver_cxp_nomina)
let empNominaPagina = 1;

function filaEmpleadoNomina(x, conRespuesta) {
    const [tono, txt] = RESPUESTA_BANCO_NOM[Number(x.estado_pago)] || [null, null];
    const resp = tono
        ? `<span class="badge ${tono}">${txt}</span>${Number(x.estado_pago) === 3 && (x.id_codigo || x.des_motivo)
            ? (m => `<small title="${m}">${m}</small>`)([x.id_codigo, x.des_motivo].filter(Boolean).map(escapeHtml).join(' · ')) : ''}`
        : (conRespuesta ? '<span class="badge mute">Sin respuesta</span>' : '');
    return `
        <div class="cxpn-emp${Number(x.estado_pago) === 3 ? ' rechazado' : ''}">
            <span class="cxpn-emp-quien"><b title="${escapeHtml(x.nom_empleado)}">${escapeHtml(x.nom_empleado)}</b><small>${escapeHtml(x.id_tipo)} ${escapeHtml(x.id_empleado)}</small></span>
            <span class="cxpn-emp-cuenta" data-label="Cuenta"><b title="${escapeHtml(x.nom_banco)}">${escapeHtml(x.nom_banco)}</b><small>${escapeHtml(x.tipo_cuenta)} · ${escapeHtml(x.num_cuenta)}</small></span>
            <span class="cxpn-emp-resp" data-label="Banco">${resp}</span>
            <span class="cxpn-emp-valor" data-label="Neto">${formatCurrency(x.val_a_pagar)}</span>
        </div>`;
}

// Números de página a mostrar: todos si son pocos; si no, 1 … actual±1 … última
// (01-dic) Con más de 7 páginas SIEMPRE devuelve 7 espacios, para que las
// flechas y los números no se muevan al cambiar de página:
//   cerca del inicio:  1 2 3 4 5 … N
//   en el medio:       1 … a-1 a a+1 … N
//   cerca del final:   1 … N-4 N-3 N-2 N-1 N
function paginasVisiblesEmp(actual, total) {
    if (total <= 7) return Array.from({ length: total }, (_, i) => i + 1);
    if (actual <= 4)         return [1, 2, 3, 4, 5, '…', total];
    if (actual >= total - 3) return [1, '…', total - 4, total - 3, total - 2, total - 1, total];
    return [1, '…', actual - 1, actual, actual + 1, '…', total];
}

// (01-dic) Paginador de las ventanas (cuotas, empleados y órdenes de compra).
// Uno solo para las tres, así se ven y se comportan igual. El texto
// «1–4 de 40 cuotas» reserva el ancho de su versión más larga (capa
// invisible debajo), y botones y «…» miden lo mismo: nada se corre.
//   attr: atributo data-* de los botones (data-cuota-pag, data-emp-pag, data-oc-pag)
function htmlPaginadorModal({ actual, paginas, ini, cantidad, total, nombre, attr, aria }) {
    if (paginas <= 1) return '';
    const texto  = `${ini + 1}–${ini + cantidad} de ${total} ${nombre}`;
    const medida = `${total}–${total} de ${total} ${nombre}`;   // el más ancho posible
    return `
        <nav class="cxpn-emp-pag" aria-label="${aria}">
            <span class="cxpn-emp-pag-info"><span class="pag-medida" aria-hidden="true">${medida}</span><span>${texto}</span></span>
            <div class="cxpn-emp-pag-btns">
                <button type="button" class="cxpn-emp-pag-btn" ${attr}="${actual - 1}" ${actual === 1 ? 'disabled' : ''} aria-label="Página anterior"><i class="fas fa-chevron-left"></i></button>
                ${paginasVisiblesEmp(actual, paginas).map(p => p === '…'
                    ? '<span class="cxpn-emp-pag-sep" aria-hidden="true">…</span>'
                    : `<button type="button" class="cxpn-emp-pag-btn${p === actual ? ' activa' : ''}" ${attr}="${p}" ${p === actual ? 'aria-current="page"' : ''}>${p}</button>`
                ).join('')}
                <button type="button" class="cxpn-emp-pag-btn" ${attr}="${actual + 1}" ${actual === paginas ? 'disabled' : ''} aria-label="Página siguiente"><i class="fas fa-chevron-right"></i></button>
            </div>
        </nav>`;
}

function renderEmpleadosNomina() {
    const lista = document.getElementById('cxpn-detail-empleados');
    if (!lista) return;
    const total   = empNomina.length;
    const paginas = Math.max(1, Math.ceil(total / EMP_POR_PAGINA));
    empNominaPagina = Math.min(Math.max(1, empNominaPagina), paginas);

    const ini    = (empNominaPagina - 1) * EMP_POR_PAGINA;
    const pagina = empNomina.slice(ini, ini + EMP_POR_PAGINA);
    // La columna "Respuesta del banco" se decide con TODOS los empleados,
    // para que no aparezca y desaparezca al cambiar de página
    const conRespuesta = empNomina.some(x => x.estado_pago !== null && x.estado_pago !== undefined);

    const paginador = htmlPaginadorModal({ actual: empNominaPagina, paginas, ini, cantidad: pagina.length, total,
                                           nombre: 'empleados', attr: 'data-emp-pag', aria: 'Páginas de empleados' });

    // (01-dic) La página siempre se completa con filas vacías hasta 4 (aunque
    // haya 1 empleado): misma ventana que el detalle de la factura
    const relleno = '<div class="cxpn-emp cxpn-emp-vacia" aria-hidden="true"></div>'.repeat(EMP_POR_PAGINA - pagina.length);

    lista.innerHTML = `
        <div class="cxpn-emp-lista">
            <div class="cxpn-emp cxpn-emp-cab" aria-hidden="true">
                <span>Empleado</span><span>Cuenta destino</span><span>${conRespuesta ? 'Respuesta del banco' : ''}</span><span class="der">Neto</span>
            </div>
            ${pagina.map(x => filaEmpleadoNomina(x, conRespuesta)).join('')}
            ${relleno}
        </div>`;
    // El paginador va en el pie de la ventana (siempre visible, sin scroll)
    const slot = document.getElementById('cxpn-emp-pag-slot');
    if (slot) slot.innerHTML = paginador;
}

function limpiarPaginadorEmp() {
    const slot = document.getElementById('cxpn-emp-pag-slot');
    if (slot) slot.innerHTML = '';
}

// Qué sigue con la nómina según su estado
function avisoNomina(n) {
    // (01-dic) Textos cortos: el aviso ocupa una sola línea, igual que en la factura
    const textos = {
        PENDIENTE:    'Inclúyala en un cronograma en «Cronograma de pagos». Si algo está mal, devuélvala a Gestión Humana.',
        PROGRAMADA:   'Ya está en un cronograma. Falta generar su archivo plano en «Archivo plano».',
        EN_ARCHIVO:   'Archivo plano sin descargar. Para corregirlo, anúlelo en «Archivo plano» y genere otro.',
        EN_BANCO:     'El archivo ya se descargó. Falta registrar la respuesta en «Historial de pagos».',
        CON_RECHAZOS: 'Los rechazados vuelven a Liquidar Nómina: Gestión Humana los corrige y los reenvía como nómina nueva.',
        PAGADA:       'El banco aprobó el pago de todos los empleados.',
        DEVUELTA:     'Se devolvió a Gestión Humana. Si la reenvían, llegará como una nómina nueva.',
    };
    const icono = n.estado === 'CON_RECHAZOS' ? 'fa-circle-exclamation' : 'fa-info-circle';
    const texto = textos[n.estado] || '';
    return `<p class="config-hint" title="${texto}"><i class="fas ${icono}"></i><span>${texto}</span></p>`;
}

function openNominaDetail(n) {
    nominaActual = n;
    const e = estadoNom(n);
    setText('cxpn-detail-title', n.nom_cxp_nomina);
    setText('cxpn-detail-subtitle', `Nómina por pagar #${n.id_cxp_nomina} — ${e.texto}`);

    const usuario = n.nom_usuario_envio || n.id_usuario_envio || '';
    // (detalle-factura 01-dic) Estado del archivo como insignia de color
    const archivo = n.id_archivo_plano
        ? `<span class="cxp-dato-linea cxp-archivo-linea" title="${escapeHtml(n.nom_archivo)} (#${escapeHtml(n.id_archivo_plano)})"><span class="cxp-dato-corta">${escapeHtml(n.nom_archivo)} (#${escapeHtml(n.id_archivo_plano)})</span>${badgeArchivo(true, n.archivo_generado)}</span>`
        : (n.id_cronograma ? badgeArchivo(false, false) : '—');
    // (01-dic) Datos en 4 columnas × 3 filas, igual que el detalle de la factura.
    // Última fila: archivo plano y respuesta del banco, o (si se devolvió) cuándo y por qué.
    const aprob = Number(n.cant_aprobados) || 0;
    const rech  = Number(n.cant_rechazados) || 0;
    const respuesta = (aprob + rech) > 0
        ? `${aprob} pagado${aprob !== 1 ? 's' : ''} · ${rech} rechazado${rech !== 1 ? 's' : ''}`
        : (n.estado === 'EN_BANCO' ? 'Esperando respuesta' : '—');
    const recibida = `${fechaHora(n.fec_envio)}${usuario ? ' · ' + usuario : ''}${Number(n.num_envio) > 1 ? ` · reenvío ${n.num_envio}` : ''}`;
    const cronograma = n.id_cronograma
        ? `${n.nom_cronograma} (#${n.id_cronograma}) · ${formatDate(fechaCorta(n.fec_programacion))}`
        : 'Sin programar';
    const devolvio = `${fechaHora(n.fec_devolucion)}${n.nom_usuario_devolucion || n.id_usuario_devolucion ? ' · ' + (n.nom_usuario_devolucion || n.id_usuario_devolucion) : ''}`;
    const filaFinal = n.estado === 'DEVUELTA' ? `
            <div class="detail-item cxp-dato-ancho"><span class="detail-label">Devuelta</span><span class="detail-value" title="${escapeHtml(devolvio)}">${escapeHtml(devolvio)}</span></div>
            <div class="detail-item cxp-dato-ancho"><span class="detail-label">Motivo</span><span class="detail-value" title="${escapeHtml(n.obs_devolucion)}">${escapeHtml(n.obs_devolucion)}</span></div>` : `
            <div class="detail-item cxp-dato-ancho"><span class="detail-label">Archivo plano</span><span class="detail-value">${archivo}</span></div>
            <div class="detail-item cxp-dato-ancho"><span class="detail-label">Respuesta del banco</span><span class="detail-value">${escapeHtml(respuesta)}</span></div>`;

    document.getElementById('cxpn-detail-content').innerHTML = `
        <div class="cxp-aviso">${avisoNomina(n)}</div>
        <div class="detail-grid">
            <div class="detail-item"><span class="detail-label">Periodo</span><span class="detail-value" title="${escapeHtml(periodoNomina(n, true))}">${escapeHtml(periodoNomina(n))}</span></div>
            <div class="detail-item"><span class="detail-label">Estado</span><span class="detail-value">${badgeNomina(n)}</span></div>
            <div class="detail-item cxp-dato-ancho"><span class="detail-label">Recibida</span><span class="detail-value" title="${escapeHtml(recibida)}">${escapeHtml(recibida)}</span></div>
            <div class="detail-item"><span class="detail-label">Total</span><span class="detail-value">${formatCurrency(n.val_total)}</span></div>
            <div class="detail-item"><span class="detail-label">Empleados</span><span class="detail-value">${escapeHtml(n.cant_empleados)}</span></div>
            <div class="detail-item cxp-dato-ancho"><span class="detail-label">Cronograma</span><span class="detail-value" title="${escapeHtml(cronograma)}">${escapeHtml(cronograma)}</span></div>
            ${filaFinal}
        </div>`;

    const btnDev = document.getElementById('cxpn-btn-devolver');
    if (btnDev) btnDev.hidden = n.estado !== 'PENDIENTE';

    const lista = document.getElementById('cxpn-detail-empleados');
    empNomina       = [];
    empNominaPagina = 1;
    limpiarPaginadorEmp();
    setText('cxpn-detail-emp-titulo', 'Empleados');
    show('modal-cxpn-detail');

    if (n.estado === 'DEVUELTA') {
        lista.innerHTML = '<p class="tcx-lista-msg">Al devolverla, los empleados volvieron a Liquidar Nómina. La foto del envío queda arriba (empleados y total).</p>';
        return;
    }
    lista.innerHTML = '<div class="empty-state"><i class="fas fa-spinner fa-spin"></i><p>Cargando...</p></div>';

    const formData = new FormData();
    formData.append('btn_ver_cxp_nomina', '1');
    formData.append('hid_id_cxp_nomina', n.id_cxp_nomina);

    fetch(window.location.href, { method: 'POST', body: formData })
        .then(res => res.text())
        .then(text => {
            let result;
            try { result = JSON.parse(text); } catch (err) { result = { success: false, message: 'Respuesta inválida del servidor' }; }
            if (nominaActual !== n) return;   // el usuario abrió otra mientras cargaba
            if (!result.success) {
                lista.innerHTML = `<p class="tcx-lista-msg error">${escapeHtml(result.message || 'Error al cargar los empleados.')}</p>`;
                return;
            }
            const emp = result.empleados || [];
            setText('cxpn-detail-emp-titulo', `Empleados (${emp.length})`);
            if (emp.length === 0) {
                lista.innerHTML = '<p class="tcx-lista-msg">Esta nómina no tiene empleados.</p>';
                return;
            }
            empNomina       = emp;
            empNominaPagina = 1;
            renderEmpleadosNomina();
        })
        .catch(() => {
            lista.innerHTML = '<p class="tcx-lista-msg error">Error de conexión al cargar los empleados.</p>';
        });
}

function closeNominaDetail() {
    nominaActual = null;
    hide('modal-cxpn-detail');
}

// ---------- Devolver a Gestión Humana ----------
function openDevolverNomina() {
    const n = nominaActual;
    if (!n || n.estado !== 'PENDIENTE') return;
    clearAllFieldErrors('dev');
    setVal('cxpn-devolver-id', n.id_cxp_nomina);
    setVal('cxpn-devolver-motivo', '');
    setText('cxpn-devolver-subtitulo', `${n.nom_cxp_nomina} — ${periodoNomina(n)} — ${formatCurrency(n.val_total)}`);
    show('modal-cxpn-devolver');
    setTimeout(() => document.getElementById('cxpn-devolver-motivo')?.focus(), 50);
}

function closeDevolverNomina() {
    hide('modal-cxpn-devolver');
}

async function confirmarDevolverNomina() {
    const btn = document.getElementById('cxpn-devolver-ok');
    if (btn?.disabled) return;
    clearAllFieldErrors('dev');

    const motivo = val('cxpn-devolver-motivo').trim();
    if (motivo.length < 5) {
        showFieldError('err-dev-motivo', 'Escriba el motivo de la devolución (mínimo 5 caracteres).');
        return;
    }

    if (btn) btn.disabled = true;
    try {
        const response = await fetch(window.location.href, {
            method: 'POST',
            body: new FormData(document.getElementById('cxpn-devolver-form')),
        });
        const text = await response.text();
        let result;
        try { result = JSON.parse(text); } catch (e) { result = { success: false, message: 'Respuesta inválida del servidor' }; }

        if (result.success) {
            showToast(result.message, 'success');
            closeDevolverNomina();
            closeNominaDetail();
            setTimeout(() => location.reload(), 800);
        } else if (result.errors && Object.keys(result.errors).length > 0) {
            Object.entries(result.errors).forEach(([spanId, mensaje]) => showFieldError(spanId, mensaje, 7000));
        } else {
            showToast(result.message || 'No se pudo devolver la nómina.', 'error');
        }
    } catch (err) {
        showToast('Error de conexión', 'error');
    } finally {
        if (btn) btn.disabled = false;
    }
}

// ============================================================
// 6. INICIALIZACIÓN GENERAL
// ============================================================
document.addEventListener('DOMContentLoaded', function() {
    initFacturaModule();
});

function initFacturaModule() {
    // Los modales los mueve a <body> el componente "modales" (erp_ui.js).
    // El calendario y el aviso se mueven aquí: así no los tapa el difuminado.
    ['dp-pop', 'toast'].forEach(id => {
        const el = document.getElementById(id);
        if (el && el.parentElement !== document.body) document.body.appendChild(el);
    });

    document.getElementById('btn-add-factura')?.addEventListener('click', openNewModal);

    // ---------- CALENDARIO DE FECHAS ----------
    initSelectorFecha();

    document.getElementById('btn-open-oc-modal')?.addEventListener('click', openOCModal);
    document.getElementById('close-oc-modal')?.addEventListener('click', closeOCModal);
    document.getElementById('cancel-oc-modal')?.addEventListener('click', closeOCModal);
    document.getElementById('btn-confirm-oc')?.addEventListener('click', confirmOC);

    // Los modales NO se cierran al hacer clic por fuera (en el fondo oscuro):
    // así no se pierde lo que se lleva escrito en un formulario por un clic
    // accidental. Se cierran solo con la X, "Cancelar" o "Cerrar".

    ['oc-search', 'oc-filtro-proveedor', 'oc-fec-desde', 'oc-fec-hasta'].forEach(id => {
        const el = document.getElementById(id);
        el?.addEventListener(id === 'oc-search' ? 'input' : 'change', filtrarOrdenes);
    });
    document.getElementById('btn-oc-clear')?.addEventListener('click', clearOCFilters);
    // (01-dic) Paginador de órdenes, en el pie de su ventana
    document.getElementById('oc-pag-slot')?.addEventListener('click', e => {
        const btn = e.target.closest('[data-oc-pag]');
        if (!btn || btn.disabled) return;
        ocPagina = parseInt(btn.dataset.ocPag, 10) || 1;
        renderOrdenes();
    });

    document.querySelectorAll('.oc-toggle').forEach(btn => {
        btn.addEventListener('click', function() {
            document.querySelectorAll('.oc-toggle').forEach(b => b.classList.remove('active'));
            this.classList.add('active');
            ocMetodo = this.dataset.met;
            filtrarOrdenes();
        });
    });

    document.getElementById('factura-search')?.addEventListener('input', applyFilters);
    document.getElementById('factura-filtro-estado')?.addEventListener('change', applyFilters);
    document.getElementById('btn-clear-filters')?.addEventListener('click', clearFilters);

    document.getElementById('cxpn-filtro-estado')?.addEventListener('change', applyFilters);

    // ---------- SECCIONES (pestañas Facturas / Nómina) ----------
    document.querySelectorAll('#mod-cuentasxpagar .ap-tab').forEach(tab => {
        tab.addEventListener('click', () => cambiarSeccion(tab.dataset.tab));
    });

    // ---------- NÓMINA: lista, detalle y devolución ----------
    const tbodyNom = document.getElementById('cxpn-tbody');
    const nominaDe = tr => datosNom().find(n => String(n.id_cxp_nomina) === tr.dataset.id);
    tbodyNom?.addEventListener('click', e => {
        const tr = e.target.closest('tr[data-fila-abre]');
        if (!tr || e.target.closest('button, a, input, select, textarea')) return;
        const n = nominaDe(tr);
        if (n) openNominaDetail(n);
    });
    tbodyNom?.addEventListener('keydown', e => {
        if (e.key !== 'Enter' && e.key !== ' ') return;
        const tr = e.target.closest('tr[data-fila-abre]');
        if (!tr || e.target !== tr) return;
        e.preventDefault();
        const n = nominaDe(tr);
        if (n) openNominaDetail(n);
    });
    document.getElementById('close-cxpn-detail')?.addEventListener('click', closeNominaDetail);
    document.getElementById('close-cxpn-detail-btn')?.addEventListener('click', closeNominaDetail);
    // Paginador de empleados, en el pie de la ventana (los botones se repintan: se escucha en el contenedor)
    document.getElementById('cxpn-emp-pag-slot')?.addEventListener('click', e => {
        const btn = e.target.closest('[data-emp-pag]');
        if (!btn || btn.disabled) return;
        empNominaPagina = parseInt(btn.dataset.empPag, 10) || 1;
        renderEmpleadosNomina();
        // Que la página nueva quede a la vista desde su primer empleado
        document.getElementById('cxpn-detail-emp-titulo')?.closest('h4')?.scrollIntoView({ block: 'nearest', behavior: 'smooth' });
    });
    // (detalle-factura 01-dic) Paginador de cuotas de la factura, en el pie de su ventana
    document.getElementById('cuotas-pag-slot')?.addEventListener('click', e => {
        const btn = e.target.closest('[data-cuota-pag]');
        if (!btn || btn.disabled) return;
        cuotasPagina = parseInt(btn.dataset.cuotaPag, 10) || 1;
        renderCuotasFactura();
        // Que la página nueva quede a la vista desde su primera cuota
        document.getElementById('cuotas-list')?.previousElementSibling?.scrollIntoView({ block: 'nearest', behavior: 'smooth' });
    });
    document.getElementById('cxpn-btn-devolver')?.addEventListener('click', openDevolverNomina);
    document.querySelectorAll('.btn-close-cxpn-devolver').forEach(b => b.addEventListener('click', closeDevolverNomina));
    document.getElementById('cxpn-devolver-ok')?.addEventListener('click', confirmarDevolverNomina);
    document.getElementById('cxpn-devolver-motivo')?.addEventListener('input', () => {
        const err = document.getElementById('err-dev-motivo');
        if (err) ocultarFieldError(err, true);
    });

    // Clic (o Enter/espacio) en la fila abre el detalle
    const tbody = document.getElementById('facturas-tbody');
    tbody?.addEventListener('click', e => {
        const tr = e.target.closest('tr[data-fila-abre]');
        if (!tr || e.target.closest('button, a, input, select, textarea')) return;
        openDetailModal(parseInt(tr.dataset.id, 10));
    });
    tbody?.addEventListener('keydown', e => {
        if (e.key !== 'Enter' && e.key !== ' ') return;
        const tr = e.target.closest('tr[data-fila-abre]');
        if (!tr || e.target !== tr) return;
        e.preventDefault();
        openDetailModal(parseInt(tr.dataset.id, 10));
    });

    // ---------- LISTA ----------
    cambiarSeccion(seccionGuardada(), false);   // calcula los indicadores y pinta la lista
    if (window.ErpListaFija) ErpListaFija.ajustar();
    const mod = document.getElementById('mod-cuentasxpagar');
    requestAnimationFrame(() => requestAnimationFrame(() => mod?.classList.add('is-listo')));

    // Los detalles son de solo lectura: Esc los cierra (los formularios, solo con la X o Cancelar)
    document.addEventListener('keydown', e => {
        if (e.key !== 'Escape' || selectorFechaAbierto()) return;
        const abierto = id => { const m = document.getElementById(id); return m && !m.classList.contains('hidden'); };
        if (abierto('modal-cxpn-devolver')) return;            // formulario: solo con la X o Cancelar
        if (abierto('modal-cxpn-detail')) closeNominaDetail();
        else if (abierto('modal-detail')) closeDetailModal();
    });

    document.querySelectorAll('.btn-close-new-modal, .btn-cancel-new-modal')
        .forEach(btn => btn.addEventListener('click', closeNewModal));

    document.getElementById('close-detail-modal')?.addEventListener('click', closeDetailModal);
    document.getElementById('close-detail-btn')?.addEventListener('click', closeDetailModal);

    // Recalcular vencimiento y preview de cuotas en vivo
    document.getElementById('new-id-proveedor')?.addEventListener('change', function() {
        updateVencimientoPreview();
        // Una orden de otro proveedor ya no aplica a esta factura
        const orden = buscarOrden(val('new-id-ordencompra'));
        if (orden && orden.id_proveedor !== this.value) limpiarSeleccionOC();
        // Cada proveedor tiene sus propias condiciones de crédito
        actualizarModalidadPago();
    });
    document.getElementById('new-fec-emision')?.addEventListener('change', updateVencimientoPreview);
    document.getElementById('new-val-factura')?.addEventListener('input', updateCuotaPreview);
    document.getElementById('new-num-cuotas')?.addEventListener('input', function() {
        // (10-dic) Vacío = está escribiendo: no se marca error (al salir se ajusta a 1)
        mostrarErrorCuotas(this.value.trim() === '' ? '' : errorCuotas());
        updateCuotaPreview();
    });
    // Al salir del campo, se ajusta al rango permitido
    document.getElementById('new-num-cuotas')?.addEventListener('blur', function() {
        const cond = obtenerCondicionesPago();
        if (cond.estado !== 'ok') return;
        const n = parseInt(this.value, 10);
        if (!n || n < 1) this.value = 1;
        else if (n > cond.max) this.value = cond.max;
        mostrarErrorCuotas('');
        updateCuotaPreview();
    });

    // ---------- SUBMIT: NUEVA FACTURA ----------
    document.getElementById('new-btn-save')?.addEventListener('click', async function() {
        const form = document.getElementById('new-factura-form');
        clearAllFieldErrors('new');
        if (!val('new-id-ordencompra')) {
            showFieldError('err-new-oc', 'Toda factura debe estar ligada a una orden de compra: seleccione la orden.');
            return;
        }
        const msgCuotas = errorCuotas();
        if (msgCuotas) {
            showFieldError('err-new-cuotas', msgCuotas);
            return;
        }

        const formData = new FormData(form);

        try {
            const response = await fetch(window.location.href, {
                method: 'POST',
                body: formData
            });
            const text = await response.text();
            let result;
            try { result = JSON.parse(text); } catch (e) { result = { success: false, message: 'Respuesta inválida del servidor' }; }

            if (result.success) {
                showToast(result.message, 'success');
                closeNewModal();
                location.reload();
            } else if (result.errors && Object.keys(result.errors).length > 0) {
                Object.entries(result.errors).forEach(([spanId, mensaje]) => {
                    showFieldError(spanId, mensaje);
                });
            } else {
                showToast(result.message || 'Error al guardar', 'error');
            }
        } catch (err) {
            showToast('Error de conexión', 'error');
        }
    });
}
