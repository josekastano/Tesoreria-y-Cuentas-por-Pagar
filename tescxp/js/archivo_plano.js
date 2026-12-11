'use strict';

// ============================================================
// 0. AISLAMIENTO DEL MÓDULO
// ============================================================
// La IIFE le da al archivo su propio ámbito y el guard de initArchivoModule()
// evita que los listeners se registren dos veces si se carga de nuevo.
(function () {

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

function showFieldError(spanId, mensaje, autoHideMs = 6000) {
    const el = document.getElementById(spanId);
    if (!el) return;
    mostrarFieldError(el, mensaje, autoHideMs);
}

function clearAllFieldErrors(prefix) {
    document.querySelectorAll(`[id^="err-${prefix}-"]`).forEach(el => {
        ocultarFieldError(el, true);
    });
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
    toast._timer = setTimeout(() => toast.classList.add('hidden'), 4000);
}

function formatCurrency(n) { return '$' + Number(n || 0).toLocaleString('es-CO'); }

function formatDate(isoStr) {
    if (!isoStr) return '—';
    const [y, m, d] = String(isoStr).slice(0, 10).split('-');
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

// Dos iniciales del nombre (sin S.A.S., LTDA…) para el círculo del proveedor
function iniciales(nombre) {
    const palabras = String(nombre || '')
        .replace(/\b(S\.?A\.?S?\.?|LTDA\.?|S\.?\s?EN\s?C\.?|E\.?U\.?)$/i, '')
        .split(/\s+/).filter(w => /[A-Za-zÁÉÍÓÚÑáéíóúñ0-9]/.test(w) && !/^(DE|DEL|LA|LAS|LOS|Y|E)$/i.test(w));
    return ((palabras[0]?.[0] || '') + (palabras[1]?.[0] || '')).toUpperCase() || '·';
}

function tipoCuentaTxt(valor) {
    return (valor === true || valor === 't' || valor === 'true' || valor === '1') ? 'Corriente' : 'Ahorros';
}

// POST al mismo PHP; devuelve el JSON o un error legible (y deja la causa en consola)
async function enviarPost(formData, etiqueta) {
    const response = await fetch(window.location.href, { method: 'POST', body: formData });
    const text = await response.text();
    let result;
    try {
        result = JSON.parse(text);
    } catch (e) {
        console.error(`[archivo_plano] Respuesta no JSON en ${etiqueta}:`, text);
        return { success: false, message: 'El servidor no devolvió JSON (revise la consola).' };
    }
    if (!result.success) {
        if (result.debug_origen)        console.error(`[archivo_plano] ${etiqueta} origen:`, result.debug_origen);
        if (result.debug_salida_previa) console.error(`[archivo_plano] ${etiqueta} salida previa:`, result.debug_salida_previa);
    }
    return result;
}


// ============================================================
// 1.1 CALENDARIO DE FECHA DE APLICACIÓN (mismo estilo que Festivos)
// ------------------------------------------------------------
// Solo se pueden elegir los días de pago de Parámetros de Tesorería
// (fec_diapago1..3: 1 = lunes ... 6 = sábado) que no sean festivo ni
// anteriores a hoy. Los festivos se ven en rosa con su nombre; los
// demás días quedan deshabilitados. La fecha se guarda en un
// <input type="hidden">, así el envío del formulario no cambia.
// El servidor y la base de datos vuelven a validar la misma regla.
// ============================================================
const MESES_DP = ['Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio', 'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre'];
const DIAS_DP  = ['Domingo', 'Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes', 'Sábado'];

let calendarioPagos = { dias_pago: [], festivos: {} };

function cargarCalendarioPagos() {
    try {
        const el = document.getElementById('calendario-pagos-json');
        if (el) calendarioPagos = Object.assign(calendarioPagos, JSON.parse(el.textContent));
    } catch (e) {
        console.error('[archivo_plano] No se pudieron leer los días de pago:', e);
    }
}

// Fecha local en 'YYYY-MM-DD' (toISOString usa UTC y en la noche de
// Colombia ya devolvería el día siguiente)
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

// 1 = lunes ... 7 = domingo (igual que EXTRACT(ISODOW) y fec_diapagoN)
function diaISO(iso) {
    const [y, m, d] = iso.split('-').map(Number);
    const js = new Date(y, m - 1, d).getDay();
    return js === 0 ? 7 : js;
}

const NOMBRES_DIA_ISO = { 1: 'lunes', 2: 'martes', 3: 'miércoles', 4: 'jueves', 5: 'viernes', 6: 'sábado', 7: 'domingo' };

// Devuelve null si la fecha se puede elegir, o el motivo si no
function motivoFechaBloqueada(iso) {
    if (iso < hoyLocal()) return 'Fecha pasada';
    const festivo = calendarioPagos.festivos[iso];
    if (festivo) return `Festivo: ${festivo}`;
    if (!calendarioPagos.dias_pago.map(Number).includes(diaISO(iso))) {
        return `No es día de pago (${NOMBRES_DIA_ISO[diaISO(iso)]})`;
    }
    return null;
}

function proximaFechaValida() {
    const d = new Date();
    for (let i = 0; i < 120; i++) {
        const iso = isoLocal(d);
        if (motivoFechaBloqueada(iso) === null) return iso;
        d.setDate(d.getDate() + 1);
    }
    return '';
}

const selectorFecha = { hiddenId: null, anio: 0, mes: 0, min: '', max: '' };

function triggerFecha(hiddenId) { return document.getElementById(`${hiddenId}-btn`); }

function pintarCampoFecha(hiddenId) {
    const btn   = triggerFecha(hiddenId);
    const texto = btn?.querySelector('.dp-trigger-texto');
    if (!texto) return;
    const fecha = val(hiddenId);
    if (fecha) {
        const [y, m, d] = fecha.split('-').map(Number);
        texto.textContent = `${DIAS_DP[new Date(y, m - 1, d).getDay()]}, ${formatDate(fecha)}`;
        texto.classList.remove('vacio');
    } else {
        texto.textContent = 'Seleccione una fecha';
        texto.classList.add('vacio');
    }
}

function setFecha(hiddenId, iso, disparar = false) {
    setVal(hiddenId, iso);
    pintarCampoFecha(hiddenId);
    if (disparar) document.getElementById(hiddenId)?.dispatchEvent(new Event('change', { bubbles: true }));
}

function abrirSelectorFecha(hiddenId) {
    const pop = document.getElementById('dp-pop');
    const btn = triggerFecha(hiddenId);
    if (!pop || !btn) return;

    document.querySelectorAll('.dp-trigger.abierto').forEach(b => b.classList.remove('abierto'));
    selectorFecha.hiddenId = hiddenId;
    selectorFecha.min = btn.dataset.min || '';
    selectorFecha.max = btn.dataset.max || '';

    const base = val(hiddenId) || proximaFechaValida() || hoyLocal();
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

// position:fixed para que el scroll del modal no lo recorte
function posicionarSelectorFecha() {
    const pop = document.getElementById('dp-pop');
    const btn = triggerFecha(selectorFecha.hiddenId);
    if (!pop || !btn) return;
    const r = btn.getBoundingClientRect();
    let left = Math.max(8, Math.min(r.left, window.innerWidth - pop.offsetWidth - 8));
    let top  = r.bottom + 6;
    if (top + pop.offsetHeight > window.innerHeight - 8) top = Math.max(8, r.top - pop.offsetHeight - 6);
    pop.style.left = `${left}px`;
    pop.style.top  = `${top}px`;
}

function renderSelectorFecha() {
    const { anio, mes, hiddenId, min, max } = selectorFecha;
    const grid = document.getElementById('dp-grid');
    if (!grid) return;

    setText('dp-titulo', `${MESES_DP[mes]} ${anio}`);
    setText('dp-info', calendarioPagos.dias_pago.length ? '' : 'No hay días de pago configurados en Parámetros de Tesorería.');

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
        const iso     = fechaISO(anio, mes, d);
        const motivo  = motivoFechaBloqueada(iso);
        const festivo = calendarioPagos.festivos[iso];
        const clases  = ['dp-dia'];

        if (festivo && iso >= hoy) clases.push('festivo');
        else if (motivo)           clases.push('bloqueado');
        else                       clases.push('pago');
        if (iso === hoy)       clases.push('hoy');
        if (iso === seleccion) clases.push('sel');

        html += `<button type="button" class="${clases.join(' ')}" data-fecha="${iso}"
                    ${motivo ? `title="${escapeHtml(motivo)}" data-info="${escapeHtml(motivo)}" disabled` : 'data-info="Día de pago"'}>${d}</button>`;
    }
    grid.innerHTML = html;

    grid.querySelectorAll('.dp-dia:not(.vacio)').forEach(btn => {
        // Los botones deshabilitados no disparan mouseenter en todos los
        // navegadores: el motivo se lee desde el contenedor (ver initSelectorFecha)
        if (!btn.disabled) btn.addEventListener('click', () => elegirFechaSelector(btn.dataset.fecha));
    });

    const btnHoy = document.getElementById('dp-hoy');
    if (btnHoy) btnHoy.disabled = !proximaFechaValida();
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

    // Motivo del día bajo el mouse (funciona también con días deshabilitados)
    const grid = document.getElementById('dp-grid');
    grid?.addEventListener('mousemove', e => {
        const dia = e.target.closest('.dp-dia:not(.vacio)');
        setText('dp-info', dia ? (dia.dataset.info || '') : '');
    });
    grid?.addEventListener('mouseleave', () => setText('dp-info', ''));

    document.getElementById('dp-prev')?.addEventListener('click', () => moverMesSelector(-1));
    document.getElementById('dp-next')?.addEventListener('click', () => moverMesSelector(1));
    document.getElementById('dp-prev-anio')?.addEventListener('click', () => moverMesSelector(-12));
    document.getElementById('dp-next-anio')?.addEventListener('click', () => moverMesSelector(12));

    document.getElementById('dp-hoy')?.addEventListener('click', () => {
        const iso = proximaFechaValida();
        if (iso) elegirFechaSelector(iso);
    });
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

    window.addEventListener('resize', () => { if (selectorFechaAbierto()) posicionarSelectorFecha(); });
    document.addEventListener('scroll', e => {
        if (selectorFechaAbierto() && !e.target.closest?.('#dp-pop')) posicionarSelectorFecha();
    }, true);
}

// ============================================================
// 2. PROVEEDORES Y CUENTAS DEL CRONOGRAMA ELEGIDO
// ============================================================
// El servidor devuelve un arreglo de proveedores, cada uno con su tipo de
// documento (de tab_terceros), sus cuotas disponibles (las rechazadas vuelven
// con es_reintento = true) y sus cuentas activas. Por proveedor solo se elige
// la cuenta.
let proveedoresCronograma = [];

// (cxp-nomina 30-nov) Nóminas del cronograma que aún no tienen archivo plano,
// y qué se paga en el archivo que se está armando: 'PROVEEDORES' o
// 'NOMINA:<id_cxp_nomina>'. Un archivo lleva cuotas de proveedores O una nómina.
let nominasCronograma = [];
let origenPago = '';
let nombreSugerido = '';   // nombre que se puso solo (se cambia si se elige otra nómina)
const CONCEPTO_HINT_PROV = 'Si lo deja vacío, cada pago lleva "Pago factura N cuota N".';

// Cuentas a dejar elegidas la próxima vez que se pinte la lista
// ({"id_proveedor": "cta"}): se usa al recargar el cronograma después de
// crear una cuenta, para no perder lo que el usuario ya había escogido.
let seleccionPendiente = null;

// Mensaje de la sección de pagos. tipo:
//   'vacio' | 'cargando' | 'error' → ocupa el lugar de la tabla
//   'aviso'                       → encima de la tabla (texto o lista de textos)
const ICONOS_HINT = {
    vacio:    'fa-list-check',
    cargando: 'fa-spinner fa-spin',
    error:    'fa-circle-exclamation',
    aviso:    'fa-triangle-exclamation',
};

// (01-dic) Los avisos ('aviso') ya no van en un recuadro encima de la tabla
// (hacía crecer la ventana): son etiquetas cortas en la barra, con el texto
// completo al pasar el mouse. Cada aviso es { corto, largo } (o un texto).
function setAvisos(avisos) {
    const cont = document.getElementById('ap-avisos');
    if (!cont) return;
    cont.innerHTML = (avisos || []).filter(Boolean).map(a => {
        const corto = typeof a === 'string' ? a : a.corto;
        const largo = typeof a === 'string' ? a : (a.largo || a.corto);
        const icono = (typeof a === 'object' && a.icono) || 'fa-triangle-exclamation';
        return `<span class="ap-aviso-chip${typeof a === 'object' && a.tono ? ' ' + a.tono : ''}" title="${escapeHtml(largo)}"><i class="fas ${icono}" aria-hidden="true"></i>${escapeHtml(corto)}</span>`;
    }).join('');
}

function setHint(texto, tipo = 'vacio') {
    const hint = document.getElementById('prov-cuentas-hint');
    if (!hint) return;
    if (tipo === 'aviso') {
        hint.style.display = 'none';
        hint.innerHTML = '';
        setAvisos(Array.isArray(texto) ? texto : [texto]);
        return;
    }
    setAvisos([]);
    const lineas = (Array.isArray(texto) ? texto : [texto]).filter(Boolean);
    hint.style.display = lineas.length ? '' : 'none';
    hint.className = `ap-pagos-msg ${tipo}`;
    if (!lineas.length) { hint.innerHTML = ''; return; }

    const cuerpo = lineas.length > 1
        ? `<ul>${lineas.map(l => `<li>${escapeHtml(l)}</li>`).join('')}</ul>`
        : `<p>${escapeHtml(lineas[0])}</p>`;
    hint.innerHTML = `<i class="fas ${ICONOS_HINT[tipo] || ICONOS_HINT.vacio}" aria-hidden="true"></i><div>${cuerpo}</div>`;
}

// Ayuda de una línea bajo un campo: si no cabe se corta con «…» y se lee completa al pasar el mouse
function setHintCampo(id, texto) {
    const el = document.getElementById(id);
    if (!el) return;
    el.textContent = texto ?? '';
    el.title = texto ?? '';
}

function limpiarProveedores() {
    cerrarCuotasProveedor();
    proveedoresCronograma = [];
    nominasCronograma = [];
    origenPago = '';
    setVal('hid-ctas-proveedor', '');
    setVal('hid-id-cxp-nomina', '');
    const origen = document.getElementById('ap-origen-sel');
    if (origen) { origen.disabled = true; origen.innerHTML = '<option value="">Elija primero el cronograma</option>'; }
    setHintCampo('new-concepto-hint', CONCEPTO_HINT_PROV);
    apPagina = 1;   // otro cronograma: vuelve a la primera página
    const slot = document.getElementById('ap-pag-slot');
    if (slot) slot.innerHTML = '';
    setAvisos([]);
    quitarNombreSugerido();
    const list  = document.getElementById('prov-cuentas-list');
    const total = document.getElementById('prov-cuentas-total');
    if (list)  { list.style.display = 'none';  list.innerHTML = ''; }
    if (total) { total.style.display = 'none'; total.innerHTML = ''; }
}

async function onCronogramaChange() {
    const idCronograma = val('new-id-cronograma');
    limpiarProveedores();

    if (!idCronograma) {
        setHint('Seleccione un cronograma para ver los pagos que incluye.');
        return;
    }
    setHint('Cargando los pagos del cronograma...', 'cargando');

    const formData = new FormData();
    formData.append('btn_cargar_crono', '1');
    formData.append('hid_id_cronograma', idCronograma);

    try {
        const result = await enviarPost(formData, 'btn_cargar_crono');
        // Si el usuario cambió de cronograma mientras cargaba, se ignora esta respuesta
        if (val('new-id-cronograma') !== idCronograma) return;

        if (!result.success) {
            setHint('Error al cargar el cronograma: ' + (result.message || 'sin detalle del servidor.'), 'error');
            return;
        }
        const proveedores = Array.isArray(result.proveedores) ? result.proveedores : [];
        const nominas     = Array.isArray(result.nominas) ? result.nominas : [];
        if (proveedores.length === 0 && nominas.length === 0) {
            setHint('Este cronograma no tiene pagos disponibles: sus cuotas y nóminas ya están pagadas o en otro archivo plano que el banco no ha rechazado.', 'vacio');
            return;
        }

        proveedoresCronograma = proveedores;
        nominasCronograma     = nominas;
        // Sin nóminas: como siempre, el archivo es de las cuotas de proveedores.
        // Con nóminas: se elige qué se paga; desde la pestaña Nómina (o si no hay
        // cuotas) se propone la primera nómina.
        const preferirNomina = nominas.length > 0 && (seccion === 'nomina' || proveedores.length === 0);
        renderOrigenPago(preferirNomina ? `NOMINA:${nominas[0].id_cxp_nomina}` : 'PROVEEDORES');
    } catch (err) {
        console.error('[archivo_plano] Error de red en btn_cargar_crono:', err);
        setHint('Error de conexión al cargar el cronograma.', 'error');
    }
}

function renderProveedorCuentas(proveedores) {
    const list  = document.getElementById('prov-cuentas-list');
    const total = document.getElementById('prov-cuentas-total');
    if (!list) return;

    const sinCuenta  = proveedores.filter(p => !p.cuentas || p.cuentas.length === 0);
    const reintentos = proveedores.reduce((n, p) => n + (p.cuotas || []).filter(c => c.es_reintento).length, 0);

    const avisos = [];
    if (sinCuenta.length > 0) {
        avisos.push({
            corto: `${plural(sinCuenta.length, 'proveedor', 'proveedores')} sin cuenta`, tono: 'mal', icono: 'fa-triangle-exclamation',
            largo: `${plural(sinCuenta.length, 'proveedor', 'proveedores')} sin cuenta bancaria activa (${sinCuenta.map(p => p.nom_tercero).join(', ')}): no se puede crear el archivo hasta que el líder de Tesorería la registre en "Bancos por proveedor".`,
        });
    }
    if (reintentos > 0) {
        avisos.push({
            corto: `${plural(reintentos, 'reintento', 'reintentos')}`, icono: 'fa-rotate-right',
            largo: `${plural(reintentos, 'cuota es', 'cuotas son')} reintento de un pago rechazado: revise que la cuenta del proveedor sea la correcta.`,
        });
    }
    setHint(avisos, 'aviso');

    list.style.display = '';
    const cabecera = `
        <div class="ap-prov-cab" aria-hidden="true">
            <span>Proveedor</span><span>Facturas y cuotas</span><span>Cuenta destino</span><span class="der">Valor</span>
        </div>`;

    list.innerHTML = cabecera + proveedores.map(p => {
        const cuentas = p.cuentas || [];
        const cuotas  = p.cuotas || [];
        // (01-dic) Una sola línea: la primera cuota (un reintento va primero) y «+N».
        // Al hacer clic se abre el panel con todas las cuotas (abrirCuotasProveedor)
        const ordenadas = [...cuotas].sort((a, b) => (b.es_reintento ? 1 : 0) - (a.es_reintento ? 1 : 0));
        const primera = ordenadas[0];
        const chips = primera ? (primera.es_reintento
            ? `<span class="ap-chip reintento"><i class="fas fa-rotate-right" aria-hidden="true"></i>Fact. ${escapeHtml(primera.id_factura)} · Cuota ${escapeHtml(primera.id_cuota)}</span>`
            : `<span class="ap-chip">Fact. ${escapeHtml(primera.id_factura)} · Cuota ${escapeHtml(primera.id_cuota)}</span>`)
            + (cuotas.length > 1 ? `<span class="ap-chip ap-chip-mas">+${cuotas.length - 1}</span>` : '')
            + '<span class="ap-ver-cuotas" aria-hidden="true"><i class="fas fa-list-ul"></i></span>'
            : '';

        let cuentaHtml;
        if (cuentas.length === 0) {
            cuentaHtml = '<span class="ap-sin-cuenta"><i class="fas fa-triangle-exclamation" aria-hidden="true"></i> Sin cuenta bancaria activa</span>';
        } else if (cuentas.length === 1) {
            const c = cuentas[0];
            cuentaHtml = `
                <span class="ap-banco-ico" aria-hidden="true"><i class="fas fa-building-columns"></i></span>
                <span class="ap-cuenta-txt">
                    <b>${escapeHtml(c.nom_banco)}</b>
                    <small>${tipoCuentaTxt(c.ind_tipocuenta)} · ${escapeHtml(c.cta_proveedor)}</small>
                </span>`;
        } else {
            cuentaHtml = `
                <span class="ap-cuenta-sel">
                    <select class="form-input ap-cuenta-select prov-cta-select" data-id-prov="${escapeHtml(p.id_proveedor)}" aria-label="Cuenta de ${escapeHtml(p.nom_tercero)}">
                        ${cuentas.map(c => `<option value="${escapeHtml(c.cta_proveedor)}">${escapeHtml(c.nom_banco)} · ${escapeHtml(c.cta_proveedor)} (${tipoCuentaTxt(c.ind_tipocuenta)})</option>`).join('')}
                    </select>
                    <small>${cuentas.length} cuentas activas: elija una</small>
                </span>`;
        }

        return `
            <div class="ap-prov-fila${cuentas.length === 0 ? ' sin-cuenta' : ''}">
                <div class="ap-prov-quien">
                    <span class="ap-prov-ini" aria-hidden="true">${escapeHtml(iniciales(p.nom_tercero))}</span>
                    <span class="ap-prov-nom">
                        <b title="${escapeHtml(p.nom_tercero)}">${escapeHtml(p.nom_tercero)}</b>
                        <small>${escapeHtml(p.id_tipo)} ${escapeHtml(p.id_proveedor)}</small>
                    </span>
                </div>
                <button type="button" class="ap-prov-cuotas" data-label="Facturas y cuotas" data-ver-cuotas="${escapeHtml(p.id_proveedor)}"
                        title="Ver ${cuotas.length === 1 ? 'la cuota' : `las ${cuotas.length} cuotas`} de ${escapeHtml(p.nom_tercero)}"
                        aria-label="Ver ${cuotas.length === 1 ? 'la cuota' : `las ${cuotas.length} cuotas`} de ${escapeHtml(p.nom_tercero)}">${chips}</button>
                <div class="ap-prov-cuenta" data-label="Cuenta destino">${cuentaHtml}</div>
                <div class="ap-prov-valor" data-label="Valor">
                    <b>${formatCurrency(p.total)}</b>
                    <small>${plural(cuotas.length, 'cuota', 'cuotas')}</small>
                </div>
            </div>
        `;
    }).join('');

    const cantCuotas = proveedores.reduce((n, p) => n + (p.cuotas || []).length, 0);
    const suma       = proveedores.reduce((n, p) => n + Number(p.total || 0), 0);
    if (total) {
        total.style.display = '';
        total.innerHTML = `
            <span class="ap-resumen-dato"><b>${cantCuotas}</b> ${cantCuotas === 1 ? 'pago' : 'pagos'}</span>
            <span class="ap-resumen-dato"><b>${proveedores.length}</b> ${proveedores.length === 1 ? 'proveedor' : 'proveedores'}</span>
            <span class="ap-resumen-total"><small>Total</small><b>${formatCurrency(suma)}</b></span>`;
    }

    list.querySelectorAll('.prov-cta-select').forEach(sel => {
        // Recupera la cuenta que estaba elegida (o la recién creada)
        const preferida = seleccionPendiente?.[sel.dataset.idProv];
        if (preferida && Array.from(sel.options).some(o => o.value === preferida)) sel.value = preferida;
        sel.addEventListener('change', buildCtasProveedorPayload);
    });
    seleccionPendiente = null;

    buildCtasProveedorPayload();
    paginarProveedores();
}

// ============================================================
// 2.0 (01-dic) PANEL «TODAS LAS CUOTAS» DE UN PROVEEDOR
// ------------------------------------------------------------
// Al hacer clic en las cuotas de un proveedor se abre un panel flotante
// encima de la tabla (no cambia el tamaño de la ventana) con cada cuota:
// factura, número, vencimiento, valor y si es reintento. Se cierra con la X,
// con Esc, al hacer clic por fuera o al cambiar de página.
// ============================================================
function panelCuotas() {
    let pop = document.getElementById('ap-cuotas-pop');
    if (!pop) {
        const box = document.querySelector('#modal-new-archivo .modal-box');
        if (!box) return null;
        box.insertAdjacentHTML('beforeend', '<div id="ap-cuotas-pop" class="ap-cuotas-pop" role="dialog" aria-modal="false" hidden></div>');
        pop = document.getElementById('ap-cuotas-pop');
    }
    return pop;
}

function cerrarCuotasProveedor() {
    const pop = document.getElementById('ap-cuotas-pop');
    if (pop && !pop.hidden) {
        pop.hidden = true;
        document.querySelectorAll('#prov-cuentas-list .ap-prov-cuotas.abierto').forEach(b => b.classList.remove('abierto'));
    }
}

function abrirCuotasProveedor(idProveedor, celda) {
    const p = proveedoresCronograma.find(x => String(x.id_proveedor) === String(idProveedor));
    const pop = panelCuotas();
    if (!p || !pop || !celda) return;
    // Un segundo clic en la misma celda lo cierra
    if (!pop.hidden && pop.dataset.prov === String(idProveedor)) { cerrarCuotasProveedor(); return; }
    cerrarCuotasProveedor();

    const cuotas = [...(p.cuotas || [])].sort((a, b) =>
        String(a.fec_vencimiento || '').localeCompare(String(b.fec_vencimiento || '')) || (a.id_factura - b.id_factura) || (a.id_cuota - b.id_cuota));
    const reintentos = cuotas.filter(c => c.es_reintento).length;
    pop.dataset.prov = String(idProveedor);
    pop.innerHTML = `
        <div class="ap-pop-cab">
            <div>
                <b title="${escapeHtml(p.nom_tercero)}">${escapeHtml(p.nom_tercero)}</b>
                <small>${escapeHtml(p.id_tipo)} ${escapeHtml(p.id_proveedor)} · ${plural(cuotas.length, 'cuota', 'cuotas')}${reintentos ? ` · ${plural(reintentos, 'reintento', 'reintentos')}` : ''}</small>
            </div>
            <button type="button" class="ap-pop-cerrar" aria-label="Cerrar"><i class="fas fa-times"></i></button>
        </div>
        <div class="ap-pop-lista">
            <div class="ap-pop-fila ap-pop-th" aria-hidden="true"><span>Factura</span><span>Cuota</span><span>Vence</span><span class="der">Valor</span></div>
            ${cuotas.map(c => `
                <div class="ap-pop-fila${c.es_reintento ? ' reintento' : ''}">
                    <span><b>#${escapeHtml(c.id_factura)}</b></span>
                    <span>Cuota ${escapeHtml(c.id_cuota)}${c.es_reintento ? ' <em title="Reintento de un pago rechazado por el banco"><i class="fas fa-rotate-right" aria-hidden="true"></i> Reintento</em>' : ''}</span>
                    <span>${c.fec_vencimiento ? escapeHtml(formatDate(String(c.fec_vencimiento).slice(0, 10))) : '—'}</span>
                    <span class="der"><b>${formatCurrency(c.val_a_pagar)}</b></span>
                </div>`).join('')}
        </div>
        <div class="ap-pop-pie"><span>Total del proveedor</span><b>${formatCurrency(p.total)}</b></div>`;
    pop.querySelector('.ap-pop-cerrar')?.addEventListener('click', cerrarCuotasProveedor);

    // Debajo de la celda (o encima si no cabe), sin salirse de la ventana
    pop.hidden = false;
    celda.classList.add('abierto');
    const box  = pop.parentElement.getBoundingClientRect();
    const r    = celda.getBoundingClientRect();
    const ancho = pop.offsetWidth, alto = pop.offsetHeight;
    let left = r.left - box.left;
    left = Math.max(12, Math.min(left, box.width - ancho - 12));
    let top = r.bottom - box.top + 6;
    if (top + alto > box.height - 12) top = Math.max(12, r.top - box.top - alto - 6);
    pop.style.left = `${left}px`;
    pop.style.top  = `${top}px`;
}

// ============================================================
// 2.1 (01-dic) PAGINACIÓN DE LOS PROVEEDORES (4 por página)
// ------------------------------------------------------------
// Todas las filas (con su selector de cuenta) siguen en la página: aquí solo
// se ocultan las que no van en la página actual y se completa con filas
// vacías hasta 4, para que la tabla mida siempre lo mismo. Así la cuenta
// elegida de cada proveedor no se pierde al cambiar de página y
// buildCtasProveedorPayload la sigue leyendo.
// El paginador es el mismo de las otras ventanas (estilos en tcx_modales.css).
// ============================================================
const AP_POR_PAGINA = 4;
let apPagina = 1;

function paginasVisiblesModal(actual, total) {
    if (total <= 7) return Array.from({ length: total }, (_, i) => i + 1);
    if (actual <= 4)         return [1, 2, 3, 4, 5, '…', total];
    if (actual >= total - 3) return [1, '…', total - 4, total - 3, total - 2, total - 1, total];
    return [1, '…', actual - 1, actual, actual + 1, '…', total];
}

function htmlPaginadorModal({ actual, paginas, ini, cantidad, total, nombre, attr, aria }) {
    if (paginas <= 1) return '';
    const texto  = `${ini + 1}–${ini + cantidad} de ${total} ${nombre}`;
    const medida = `${total}–${total} de ${total} ${nombre}`;
    return `
        <nav class="cxpn-emp-pag" aria-label="${aria}">
            <span class="cxpn-emp-pag-info"><span class="pag-medida" aria-hidden="true">${medida}</span><span>${texto}</span></span>
            <div class="cxpn-emp-pag-btns">
                <button type="button" class="cxpn-emp-pag-btn" ${attr}="${actual - 1}" ${actual === 1 ? 'disabled' : ''} aria-label="Página anterior"><i class="fas fa-chevron-left"></i></button>
                ${paginasVisiblesModal(actual, paginas).map(p => p === '…'
                    ? '<span class="cxpn-emp-pag-sep" aria-hidden="true">…</span>'
                    : `<button type="button" class="cxpn-emp-pag-btn${p === actual ? ' activa' : ''}" ${attr}="${p}" ${p === actual ? 'aria-current="page"' : ''}>${p}</button>`
                ).join('')}
                <button type="button" class="cxpn-emp-pag-btn" ${attr}="${actual + 1}" ${actual === paginas ? 'disabled' : ''} aria-label="Página siguiente"><i class="fas fa-chevron-right"></i></button>
            </div>
        </nav>`;
}

function paginarProveedores() {
    cerrarCuotasProveedor();
    const list = document.getElementById('prov-cuentas-list');
    const slot = document.getElementById('ap-pag-slot');
    if (!list) return;
    const filas   = [...list.querySelectorAll('.ap-prov-fila:not(.ap-prov-vacia)')];
    const paginas = Math.max(1, Math.ceil(filas.length / AP_POR_PAGINA));
    apPagina      = Math.min(Math.max(1, apPagina), paginas);
    const ini     = (apPagina - 1) * AP_POR_PAGINA;
    filas.forEach((f, i) => { f.hidden = i < ini || i >= ini + AP_POR_PAGINA; });
    const enPagina = Math.min(AP_POR_PAGINA, filas.length - ini);

    list.querySelectorAll('.ap-prov-vacia').forEach(el => el.remove());
    list.insertAdjacentHTML('beforeend', '<div class="ap-prov-fila ap-prov-vacia" aria-hidden="true"></div>'.repeat(Math.max(0, AP_POR_PAGINA - enPagina)));

    if (slot) slot.innerHTML = htmlPaginadorModal({
        actual: apPagina, paginas, ini, cantidad: enPagina, total: filas.length,
        nombre: 'proveedores', attr: 'data-ap-pag', aria: 'Páginas de proveedores',
    });
}

// ---------- (cxp-nomina 30-nov) ¿QUÉ SE PAGA EN ESTE ARCHIVO? ----------
const MESES_CORTO_AP = ['Ene', 'Feb', 'Mar', 'Abr', 'May', 'Jun', 'Jul', 'Ago', 'Sep', 'Oct', 'Nov', 'Dic'];
const periodoNominaTxt = n => `${MESES_CORTO_AP[Number(n.mes_nomina) - 1] || n.mes_nomina} ${n.ano_nomina} · ${Number(n.val_periodo) === 1 ? '1.ª' : '2.ª'} quincena`;

function quitarNombreSugerido() {
    const nom = document.getElementById('new-nom-archivo');
    if (nom && nombreSugerido && nom.value === nombreSugerido) nom.value = '';
    nombreSugerido = '';
}

// Opciones: las cuotas de proveedores (si hay) y cada nómina del cronograma.
// Solo se muestran si el cronograma tiene nóminas.
// (01-dic) Selector (antes, una tarjeta por opción que hacía crecer la ventana).
// Opciones: las cuotas de proveedores (si hay) y cada nómina del cronograma.
// Sin nóminas, queda deshabilitado mostrando «Cuotas de proveedores».
function renderOrigenPago(elegido) {
    const sel = document.getElementById('ap-origen-sel');
    if (!sel) return;
    const opciones = [];
    if (proveedoresCronograma.length > 0) {
        const cuotas = proveedoresCronograma.reduce((n, p) => n + (p.cuotas || []).length, 0);
        const total  = proveedoresCronograma.reduce((n, p) => n + Number(p.total || 0), 0);
        opciones.push({ valor: 'PROVEEDORES',
            texto: `Cuotas de proveedores — ${plural(cuotas, 'cuota', 'cuotas')} · ${plural(proveedoresCronograma.length, 'proveedor', 'proveedores')} — ${formatCurrency(total)}` });
    }
    nominasCronograma.forEach(n => opciones.push({
        valor: `NOMINA:${n.id_cxp_nomina}`,
        texto: `${n.nom_cxp_nomina} — Nómina ${periodoNominaTxt(n)} · ${plural(Number(n.cant_empleados) || 0, 'empleado', 'empleados')} — ${formatCurrency(n.total)}`,
    }));
    if (!opciones.some(o => o.valor === elegido)) elegido = opciones[0]?.valor || '';

    sel.innerHTML = opciones.map(o => `<option value="${escapeHtml(o.valor)}"${o.valor === elegido ? ' selected' : ''}>${escapeHtml(o.texto)}</option>`).join('');
    sel.disabled = opciones.length <= 1;
    sel.title = sel.disabled
        ? 'Este cronograma no tiene nóminas: el archivo es de las cuotas de proveedores'
        : 'Un archivo lleva las cuotas de proveedores o una de las nóminas del cronograma';
    elegirOrigenPago(elegido);
}

function elegirOrigenPago(valor) {
    origenPago = valor;
    const nom = document.getElementById('new-nom-archivo');

    if (valor.startsWith('NOMINA:')) {
        const n = nominasCronograma.find(x => `NOMINA:${x.id_cxp_nomina}` === valor);
        if (!n) return;
        setVal('hid-id-cxp-nomina', n.id_cxp_nomina);
        // Nombre propuesto: el de la nómina (sin "_", que la lista blanca no admite)
        if (nom && (!nom.value.trim() || nom.value === nombreSugerido)) nom.value = n.nom_sugerido || '';
        nombreSugerido = n.nom_sugerido || '';
        setHintCampo('new-concepto-hint', `Si lo deja vacío, cada pago lleva "Nomina ${n.ano_nomina}-${String(n.mes_nomina).padStart(2, '0')} periodo ${n.val_periodo}".`);
        renderNominaElegida(n);
        return;
    }

    setVal('hid-id-cxp-nomina', '');
    quitarNombreSugerido();
    setHintCampo('new-concepto-hint', CONCEPTO_HINT_PROV);
    renderProveedorCuentas(proveedoresCronograma);
}

// La nómina va completa: todos sus empleados con la cuenta que envió Gestión Humana
function renderNominaElegida(n) {
    cerrarCuotasProveedor();
    const list  = document.getElementById('prov-cuentas-list');
    const total = document.getElementById('prov-cuentas-total');
    setVal('hid-ctas-proveedor', '');
    const slot = document.getElementById('ap-pag-slot');
    if (slot) slot.innerHTML = '';
    const avisos = [{
        corto: 'Se paga completa', icono: 'fa-circle-info', tono: 'info',
        largo: 'La nómina se paga completa, con las cuentas que envió Gestión Humana. Si alguna está mal, quite la nómina del cronograma y devuélvala desde Cuentas por pagar → Nómina.',
    }];
    if (Number(n.num_envio) > 1) avisos.push({
        corto: `Reenvío ${n.num_envio}`, icono: 'fa-rotate-right',
        largo: `Es el reenvío ${n.num_envio} del periodo: revise que las cuentas corregidas sean las correctas.`,
    });
    setHint(avisos, 'aviso');
    if (list) {
        list.style.display = '';
        list.innerHTML = `
            <div class="ap-nom-resumen">
                <span class="ap-prov-ini" aria-hidden="true"><i class="fas fa-users"></i></span>
                <span class="ap-prov-nom">
                    <b>${escapeHtml(n.nom_cxp_nomina)}</b>
                    <small>Nómina ${escapeHtml(periodoNominaTxt(n))} · nómina por pagar #${escapeHtml(n.id_cxp_nomina)}</small>
                </span>
                <span class="ap-prov-valor">
                    <b>${formatCurrency(n.total)}</b>
                    <small>${plural(Number(n.cant_empleados) || 0, 'empleado', 'empleados')}</small>
                </span>
            </div>
            <div class="ap-nom-nota">
                <i class="fas fa-users" aria-hidden="true"></i>
                <p>La nómina se paga completa: ${plural(Number(n.cant_empleados) || 0, 'empleado', 'empleados')}, cada uno con la cuenta que envió Gestión Humana.</p>
                <small>Si alguna cuenta está mal, quite la nómina del cronograma y devuélvala desde Cuentas por pagar → Nómina.</small>
            </div>`;
    }
    if (total) {
        total.style.display = '';
        total.innerHTML = `
            <span class="ap-resumen-dato"><b>${Number(n.cant_empleados) || 0}</b> ${Number(n.cant_empleados) === 1 ? 'empleado' : 'empleados'}</span>
            <span class="ap-resumen-total"><small>Total</small><b>${formatCurrency(n.total)}</b></span>`;
    }
}

// {"id_proveedor": {"cta": "..."}, ...}. Las cuotas y el tipo de documento
// no se envían: el servidor los vuelve a leer (cronograma y tab_terceros).
function buildCtasProveedorPayload() {
    const payload = {};
    proveedoresCronograma
        .filter(p => p.cuentas && p.cuentas.length > 0)
        .forEach(p => {
            const id  = String(p.id_proveedor);
            const cta = document.querySelector(`#prov-cuentas-list .prov-cta-select[data-id-prov="${CSS.escape(id)}"]`);
            payload[id] = { cta: cta ? cta.value : p.cuentas[0].cta_proveedor };
        });
    setVal('hid-ctas-proveedor', JSON.stringify(payload));
}

// ============================================================
// 3. MODAL: NUEVO ARCHIVO PLANO
// ============================================================
function openNewModal() {
    clearAllFieldErrors('new');
    setVal('new-cta-empresa', '');
    // Fecha de aplicación: la próxima fecha válida (día de pago y no festivo)
    setFecha('new-fecha-aplicacion', proximaFechaValida() || '');
    setVal('new-nom-archivo', '');
    setVal('new-concepto', '');
    setVal('new-id-cronograma', '');
    mostrarEmpresaCuenta();

    nombreSugerido = '';
    limpiarProveedores();
    setHint(seccion === 'nomina'
        ? 'Seleccione el cronograma donde está programada la nómina.'
        : 'Seleccione un cronograma para ver los pagos que incluye.');
    show('modal-new-archivo');
}

// Nombre de la empresa (tab_pmtros_grales) de la cuenta de origen elegida.
// No se digita: el servidor lo vuelve a tomar de la base al crear el archivo.
function mostrarEmpresaCuenta() {
    const sel  = document.getElementById('new-cta-empresa');
    const info = document.getElementById('new-empresa-info');
    if (!sel || !info) return;
    const empresa = sel.selectedOptions[0]?.dataset.empresa || '';
    // (01-dic) La línea siempre ocupa su lugar (la ventana no cambia de alto)
    setHintCampo('new-empresa-info', empresa || 'De esta cuenta sale el dinero.');
}

function closeNewModal() {
    cerrarCuotasProveedor();
    cerrarSelectorFecha();
    closeBancoRapidoModal();
    closeCtaEmpRapida();
    hide('modal-new-archivo');
}

// ============================================================
// 3.1 MODALES RÁPIDOS: NUEVA CUENTA (EMPRESA / PROVEEDOR) Y NUEVO BANCO
// ------------------------------------------------------------
// Se abren encima de "Nuevo Archivo Plano" para no perder lo que ya se
// llevaba diligenciado. El de banco lo comparten los dos modales de cuenta:
// el banco creado queda en todos los selects de banco y seleccionado en el
// modal que lo pidió (bancoDestino).
// ============================================================
let bancoDestino = null;

function limpiarErrorCampo(spanId) {
    const el = document.getElementById(spanId);
    if (el) ocultarFieldError(el, true);
}

// Respuesta del servidor con errores por campo o mensaje general
function mostrarResultadoError(result, porDefecto) {
    if (result.errors && Object.keys(result.errors).length > 0) {
        Object.entries(result.errors).forEach(([spanId, mensaje]) => showFieldError(spanId, mensaje));
    } else {
        showToast(result.message || porDefecto, 'error');
    }
}

// ¿El select de banco tiene al menos un banco para escoger?
function selectTieneBancos(sel) {
    return !!sel && Array.from(sel.options).some(o => o.value !== '');
}

function actualizarPlaceholdersBanco() {
    document.querySelectorAll('.select-banco').forEach(sel => {
        const ph = sel.querySelector('option[value=""]');
        if (ph) ph.textContent = selectTieneBancos(sel) ? 'Seleccione...' : 'No hay bancos registrados';
    });
}

// ---------- NUEVO BANCO ----------
function openBancoRapidoModal(destino) {
    bancoDestino = destino || null;
    clearAllFieldErrors('banco');
    setVal('banco-rapido-id', '');
    setVal('banco-rapido-nombre', '');
    show('modal-banco-rapido');
    setTimeout(() => document.getElementById('banco-rapido-id')?.focus(), 50);
}

function closeBancoRapidoModal() {
    hide('modal-banco-rapido');
}

// Agrega el banco a todos los selects de banco, en orden alfabético
function agregarBancoASelects(banco) {
    document.querySelectorAll('.select-banco').forEach(sel => {
        if (Array.from(sel.options).some(o => o.value === banco.id_banco)) return;
        const opt = document.createElement('option');
        opt.value = banco.id_banco;
        opt.textContent = banco.nom_banco;
        const siguiente = Array.from(sel.options).find(o =>
            o.value !== '' && o.textContent.localeCompare(banco.nom_banco, 'es', { sensitivity: 'base' }) > 0
        );
        sel.insertBefore(opt, siguiente || null);
    });
    actualizarPlaceholdersBanco();
}

async function guardarBancoRapido() {
    const btn = document.getElementById('banco-rapido-save');
    if (btn?.disabled) return;
    clearAllFieldErrors('banco');
    if (btn) btn.disabled = true;

    try {
        const result = await enviarPost(new FormData(document.getElementById('banco-rapido-form')), 'btn_nuevo_banco');
        if (result.success && result.banco) {
            agregarBancoASelects(result.banco);
            if (bancoDestino) {
                setVal(bancoDestino, result.banco.id_banco);
                limpiarErrorCampo(`err-${bancoDestino}`);
            }
            closeBancoRapidoModal();
            showToast(result.message, 'success');
        } else {
            mostrarResultadoError(result, 'Error al guardar el banco');
        }
    } catch (err) {
        showToast('Error de conexión', 'error');
    } finally {
        if (btn) btn.disabled = false;
    }
}

// ---------- NUEVA CUENTA DE ORIGEN (EMPRESA) ----------
function openCtaEmpRapida() {
    cerrarSelectorFecha();
    clearAllFieldErrors('ctaemp');
    setVal('ctaemp-banco', '');
    setVal('ctaemp-cta', '');
    setVal('ctaemp-tipocuenta', 'false');
    show('modal-ctaemp-rapida');
}

function closeCtaEmpRapida() {
    hide('modal-ctaemp-rapida');
}

// Agrega la cuenta al select de cuenta de origen y la deja elegida
function agregarCuentaOrigen(c) {
    const sel = document.getElementById('new-cta-empresa');
    if (!sel) return;
    const valor = `${c.id_empresa}:${c.cta_empresa}`;
    let opt = Array.from(sel.options).find(o => o.value === valor);
    if (!opt) {
        opt = document.createElement('option');
        opt.value = valor;
        opt.dataset.empresa = c.nom_empresa ? `${c.nom_empresa} · ${c.id_empresa}` : c.id_empresa;
        opt.textContent = `${c.nom_banco} — ${c.cta_empresa} (${c.tipo_cuenta})`;
        sel.appendChild(opt);
    }
    const ph = sel.querySelector('option[value=""]');
    if (ph) ph.textContent = 'Seleccione...';
    sel.value = valor;
    mostrarEmpresaCuenta();
    limpiarErrorCampo('err-new-cuenta-empresa');
}

async function guardarCtaEmpRapida() {
    const btn = document.getElementById('ctaemp-rapida-save');
    if (btn?.disabled) return;
    clearAllFieldErrors('ctaemp');
    if (btn) btn.disabled = true;

    try {
        const result = await enviarPost(new FormData(document.getElementById('ctaemp-rapida-form')), 'btn_nueva_cta_empresa');
        if (result.success && result.cuenta) {
            agregarCuentaOrigen(result.cuenta);
            closeCtaEmpRapida();
            showToast(result.message, 'success');
        } else {
            mostrarResultadoError(result, 'Error al guardar la cuenta');
        }
    } catch (err) {
        showToast('Error de conexión', 'error');
    } finally {
        if (btn) btn.disabled = false;
    }
}

function initModalesRapidos() {
    // Abrir
    document.getElementById('btn-open-ctaemp-rapida')?.addEventListener('click', openCtaEmpRapida);
    document.querySelectorAll('.btn-open-banco-rapido').forEach(btn =>
        btn.addEventListener('click', () => openBancoRapidoModal(btn.dataset.destino)));

    // Si un select de banco está vacío, al intentar abrirlo se abre "Nuevo banco"
    document.querySelectorAll('.select-banco').forEach(sel => {
        sel.addEventListener('mousedown', e => {
            if (!selectTieneBancos(sel)) { e.preventDefault(); openBancoRapidoModal(sel.id); }
        });
        sel.addEventListener('keydown', e => {
            if (!selectTieneBancos(sel) && ['Enter', ' ', 'ArrowDown', 'ArrowUp'].includes(e.key)) {
                e.preventDefault();
                openBancoRapidoModal(sel.id);
            }
        });
    });

    // Si no hay cuentas de origen, el select abre "Nueva cuenta"
    const selOrigen = document.getElementById('new-cta-empresa');
    const sinCuentas = () => !Array.from(selOrigen?.options || []).some(o => o.value !== '');
    selOrigen?.addEventListener('mousedown', e => {
        if (sinCuentas()) { e.preventDefault(); openCtaEmpRapida(); }
    });

    // Cerrar
    document.querySelectorAll('.btn-close-banco-modal, .btn-cancel-banco-modal')
        .forEach(btn => btn.addEventListener('click', closeBancoRapidoModal));
    document.querySelectorAll('.btn-close-ctaemp-modal, .btn-cancel-ctaemp-modal')
        .forEach(btn => btn.addEventListener('click', closeCtaEmpRapida));

    // Guardar (botón o Enter dentro del formulario)
    [
        ['banco-rapido-save', 'banco-rapido-form', guardarBancoRapido],
        ['ctaemp-rapida-save', 'ctaemp-rapida-form', guardarCtaEmpRapida],
    ].forEach(([btnId, formId, accion]) => {
        document.getElementById(btnId)?.addEventListener('click', accion);
        document.getElementById(formId)?.addEventListener('submit', e => { e.preventDefault(); accion(); });
    });

    actualizarPlaceholdersBanco();
}

// ============================================================
// 4. MODAL: EDITAR ARCHIVO PLANO
// ------------------------------------------------------------
// Proveedores: solo el nombre. Nómina e inversiones: nombre, cuenta de origen
// y fecha de aplicación (el módulo que lo envió no elige de qué cuenta sale el
// dinero). Esos campos se deshabilitan cuando no aplican, así no viajan en el POST.
// ============================================================
function openEditModal(archivo) {
    if (archivo.generado) {
        showToast('El archivo plano ya fue generado y no se puede editar.', 'error');
        return;
    }
    clearAllFieldErrors('edit');
    setVal('edit-archivo-id', archivo.id_archivo_plano);
    setVal('edit-origen-display', `${archivo.nom_banco} — ${archivo.cta_empresa} (${archivo.tipo_cuenta})`);
    setVal('edit-nom-archivo', archivo.nom_archivo);

    const esNomina   = !!archivo.es_externo;   // nómina o inversiones
    const camposNom  = document.getElementById('edit-nomina-campos');
    const origenFijo = document.getElementById('edit-origen-fijo');
    const selCta     = document.getElementById('edit-cta-empresa');
    const hidFecha   = document.getElementById('edit-fecha-aplicacion');

    if (camposNom)  camposNom.style.display  = esNomina ? '' : 'none';
    if (origenFijo) origenFijo.style.display = esNomina ? 'none' : '';
    if (selCta)     selCta.disabled   = !esNomina;
    if (hidFecha)   hidFecha.disabled = !esNomina;

    setText('edit-subtitulo', esNomina
        ? 'Elija de qué cuenta sale el pago y cuándo se aplica'
        : 'Solo se puede cambiar el nombre mientras no se haya generado');

    if (esNomina) {
        setText('edit-nomina-periodo', archivo.es_inversion
            ? `${archivo.periodo_nomina} — enviado por el módulo Financiero.`
            : `${archivo.periodo_nomina}.`);
        if (selCta) selCta.value = archivo.cta_combo || '';
        // Si la fecha que puso Nómina ya pasó o no es válida, se propone la próxima válida
        const fecha = archivo.fecha_aplicacion && !motivoFechaBloqueada(archivo.fecha_aplicacion)
            ? archivo.fecha_aplicacion
            : proximaFechaValida();
        setFecha('edit-fecha-aplicacion', fecha || '');
    }

    show('modal-edit-archivo');
}

function closeEditModal() {
    cerrarSelectorFecha();
    hide('modal-edit-archivo');
}

// ============================================================
// 4.1 DEVOLVER UN ARCHIVO A NÓMINA O A FINANCIERO (solo si no se ha descargado)
// ============================================================
let idArchivoDevolver = null;

function openDevolverModal(archivo) {
    if (archivo.generado) {
        showToast(archivo.es_nomina
            ? 'El archivo ya se descargó para el banco: no se puede anular.'
            : 'El archivo ya se descargó para el banco: no se puede devolver.', 'error');
        return;
    }
    idArchivoDevolver = archivo.id_archivo_plano;
    setText('devolver-subtitulo', `${archivo.nom_archivo} — ${archivo.periodo_nomina || ''}`);
    const btnOk = document.getElementById('devolver-btn-ok');
    if (archivo.es_nomina) {
        // (cxp-nomina 30-nov) Un archivo de nómina se ANULA: la nómina sigue en Tesorería
        setText('devolver-titulo', 'Anular archivo de nómina');
        setText('devolver-texto', archivo.id_cxp_nomina
            ? `El archivo se elimina y la nómina sigue programada en el cronograma ${archivo.nom_cronograma || ''}: puede generar otro con otra cuenta o fecha. Si hay que devolverla a Gestión Humana, quítela del cronograma y use «Devolver» en Cuentas por pagar → Nómina.`
            : 'Es un archivo que Nómina enviaba directo (antes de las cuentas por pagar de nómina): se elimina y los empleados vuelven a Liquidar Nómina para que corrijan y la envíen otra vez.');
        if (btnOk) btnOk.innerHTML = '<i class="fas fa-ban"></i> Anular archivo';
    } else {
        setText('devolver-titulo', `Devolver a ${archivo.modulo_origen || 'Financiero'}`);
        setText('devolver-texto', 'El archivo se elimina de Tesorería y las cuotas vuelven a quedar pendientes en el módulo Financiero, para que corrijan y las envíen otra vez.');
        if (btnOk) btnOk.innerHTML = '<i class="fas fa-rotate-left"></i> Devolver';
    }
    show('modal-devolver-nomina');
}

function closeDevolverModal() {
    idArchivoDevolver = null;
    hide('modal-devolver-nomina');
}

async function confirmarDevolver() {
    const btn = document.getElementById('devolver-btn-ok');
    if (!idArchivoDevolver || btn?.disabled) return;
    if (btn) btn.disabled = true;

    const formData = new FormData();
    formData.append('btn_devolver_archivo', '1');
    formData.append('hid_id_archivo_plano', idArchivoDevolver);

    try {
        const result = await enviarPost(formData, 'btn_devolver_archivo');
        if (result.success) {
            showToast(result.message, 'success');
            closeDevolverModal();
            setTimeout(() => location.reload(), 800);
        } else {
            showToast(result.message || 'No se pudo completar la operación.', 'error');
        }
    } catch (err) {
        showToast('Error de conexión', 'error');
    } finally {
        if (btn) btn.disabled = false;
    }
}

// ============================================================
// 5. MODAL: DETALLE DE ARCHIVO PLANO
// (01-dic) Tamaño fijo: cada pestaña mide lo mismo y se pagina de a 4
// (pagos, inconsistencias, descargas) con el paginador del pie.
// ============================================================
let idArchivoDetalleActual = null;

const DET_POR_PAGINA = 4;
const det = {
    tab: 'pagos',
    pagina: { pagos: 1, seguridad: 1, descargas: 1 },
    pagos: [], incs: [], descs: [],
    esNomina: false, esInversion: false,
};

// Paginador del pie según la pestaña abierta
function renderPaginadorDetalle() {
    const slot = document.getElementById('det-pag-slot');
    if (!slot) return;
    const lista  = { pagos: det.pagos, seguridad: det.incs, descargas: det.descs }[det.tab] || [];
    const nombre = { pagos: det.esNomina ? 'empleados' : (det.esInversion ? 'cuotas' : 'pagos'), seguridad: 'inconsistencias', descargas: 'descargas' }[det.tab];
    const paginas = Math.max(1, Math.ceil(lista.length / DET_POR_PAGINA));
    const actual  = Math.min(Math.max(1, det.pagina[det.tab]), paginas);
    det.pagina[det.tab] = actual;
    const ini = (actual - 1) * DET_POR_PAGINA;
    slot.innerHTML = htmlPaginadorModal({
        actual, paginas, ini, cantidad: Math.min(DET_POR_PAGINA, lista.length - ini), total: lista.length,
        nombre, attr: 'data-det-pag', aria: `Páginas de ${nombre}`,
    });
}

function paginaDe(lista, tab) {
    const paginas = Math.max(1, Math.ceil(lista.length / DET_POR_PAGINA));
    det.pagina[tab] = Math.min(Math.max(1, det.pagina[tab]), paginas);
    const ini = (det.pagina[tab] - 1) * DET_POR_PAGINA;
    return lista.slice(ini, ini + DET_POR_PAGINA);
}

// ---- Pestaña Pagos: 4 por página (filas de alto fijo, filas vacías al final) ----
function renderPagosDetalle() {
    const detalleList = document.getElementById('detalle-pagos-list');
    if (!detalleList || !det.pagos.length) return;
    const { esNomina, esInversion } = det;
    const referencia = d => esNomina
        ? `<b title="${escapeHtml(d.concepto || 'Pago de nómina')}">${escapeHtml(d.concepto || 'Pago de nómina')}</b>`
        : esInversion
            ? `<b>Proyecto ${escapeHtml(d.id_proyecto)} · Cuota ${escapeHtml(d.id_cuota)}</b>`
            : `<b>Fact. ${escapeHtml(d.id_factura)} · Cuota ${escapeHtml(d.id_cuota)}</b>${d.concepto ? `<small title="${escapeHtml(d.concepto)}">${escapeHtml(d.concepto)}</small>` : ''}`;
    const pagina = paginaDe(det.pagos, 'pagos');
    detalleList.innerHTML = `
        <div class="det-tabla">
            <div class="det-cab" aria-hidden="true">
                <span>Beneficiario</span><span>Referencia</span><span>Cuenta destino</span><span>Respuesta del banco</span><span class="der">Valor</span>
            </div>
            ${pagina.map(d => {
                const motivo = Number(d.estado_pago) === 3 && (d.id_codigo || d.des_motivo)
                    ? [d.id_codigo, d.des_motivo].filter(Boolean).join(' · ') : '';
                return `
                <div class="det-fila${Number(d.estado_pago) === 3 ? ' rechazada' : ''}">
                    <div class="det-celda det-quien">
                        <b title="${escapeHtml(d.nom_tercero)}">${escapeHtml(d.nom_tercero)}</b>
                        <small>${escapeHtml(d.id_tipo)} ${escapeHtml(d.id_proveedor)}</small>
                    </div>
                    <div class="det-celda det-ref">${referencia(d)}</div>
                    <div class="det-celda det-cuenta">
                        <b>${escapeHtml(d.nom_banco)}</b>
                        <small>${escapeHtml(d.tipo_cuenta)} · ${escapeHtml(d.cta_proveedor)}</small>
                    </div>
                    <div class="det-celda det-resp">
                        ${chipEstadoPago(d)}
                        ${motivo ? `<small title="${escapeHtml(motivo)}">${escapeHtml(motivo)}</small>` : ''}
                    </div>
                    <div class="det-celda det-valor">${formatCurrency(d.val_a_pagar)}</div>
                </div>`;
            }).join('')}
            ${'<div class="det-fila det-fila-vacia" aria-hidden="true"></div>'.repeat(DET_POR_PAGINA - pagina.length)}
        </div>`;
}

// Respuesta del banco para una línea. Sin pago registrado = todavía sin respuesta.
const ESTADOS_PAGO_DET = {
    2: ['ok',   'Aprobado',  'fa-check'],
    3: ['bad',  'Rechazado', 'fa-xmark'],
    1: ['warn', 'Pendiente', 'fa-clock'],
};
function chipEstadoPago(d) {
    const [tono, texto, icono] = ESTADOS_PAGO_DET[Number(d.estado_pago)] || ['mute', 'Sin respuesta', 'fa-hourglass-half'];
    return `<span class="det-estado ${tono}"><i class="fas ${icono}" aria-hidden="true"></i>${texto}</span>`;
}

// Estado del archivo (proveedores: generado / por generar; nómina e inversiones, además, según la respuesta del banco)
const ESTADOS_ARCHIVO_DET = {
    generado:    ['ok',   'Generado'],
    por_generar: ['warn', 'Por generar'],
    esperando:   ['info', 'Esperando banco'],
    pagado:      ['ok',   'Pagado'],
    rechazos:    ['bad',  'Con rechazos'],
};

// "PROVEEDORES" → "Proveedores", "NÓMINA" → "Nómina"
const capitalizar = t => { const x = String(t || '').toLowerCase(); return x.charAt(0).toUpperCase() + x.slice(1); };

// "2026-11-27 11:32:05" → "27/11/2026 11:32"
function fechaHoraDet(ts) {
    if (!ts) return '';
    const [f, h = ''] = String(ts).split(/[ T]/);
    return `${formatDate(f)} ${h.slice(0, 5)}`.trim();
}

async function openDetailModal(archivo) {
    idArchivoDetalleActual = archivo.id_archivo_plano;

    const esNomina    = !!archivo.es_nomina;
    const esInversion = !!archivo.es_inversion;
    const esExterno   = esNomina || esInversion;
    const unidad      = esNomina ? ['empleado', 'empleados'] : (esInversion ? ['cuota', 'cuotas'] : ['pago', 'pagos']);
    const tituloPagos = esNomina ? 'Empleados' : (esInversion ? 'Cuotas' : 'Pagos');
    const tipoTxt     = capitalizar(archivo.nom_tipo_pago);
    const iconoTipo   = esNomina ? 'fa-users' : (esInversion ? 'fa-hand-holding-dollar' : 'fa-truck');
    const [tono, txtEstado] = ESTADOS_ARCHIVO_DET[archivo.estado] || ESTADOS_ARCHIVO_DET[archivo.generado ? 'generado' : 'por_generar'];

    setText('detail-title', `Archivo plano #${archivo.id_archivo_plano}`);
    setText('detail-subtitle', 'Pagos incluidos, respuesta del banco y descargas');

    // Ficha: estado, tipo y total; debajo, empresa, cuenta y fechas
    document.getElementById('detail-content').innerHTML = `
        <div class="det-ficha">
            <span class="det-ficha-ico" aria-hidden="true"><i class="fas fa-file-csv"></i></span>
            <div class="det-ficha-info">
                <b>${escapeHtml(archivo.nom_archivo)}</b>
                <div class="det-chips">
                    <span class="det-estado ${tono}">${txtEstado}</span>
                    <span class="det-chip"><i class="fas ${iconoTipo}" aria-hidden="true"></i>${escapeHtml(tipoTxt)}</span>
                    ${esExterno && archivo.periodo_nomina ? `<span class="det-chip"><i class="fas fa-calendar" aria-hidden="true"></i>${escapeHtml(archivo.periodo_nomina)}</span>` : ''}
                </div>
            </div>
            <div class="det-ficha-total">
                <small>Total</small>
                <b id="detail-total">${formatCurrency(archivo.total)}</b>
                <em id="detail-total-cant">${plural(Number(archivo.cant_lineas) || 0, ...unidad)}</em>
            </div>
        </div>
        <div class="det-datos">
            <div class="det-dato">
                <span class="det-dato-ico" aria-hidden="true"><i class="fas fa-building"></i></span>
                <div><small>Empresa</small><b>${escapeHtml(archivo.nom_empresa)}</b><span>${escapeHtml(archivo.id_empresa)}</span></div>
            </div>
            <div class="det-dato">
                <span class="det-dato-ico" aria-hidden="true"><i class="fas fa-building-columns"></i></span>
                <div><small>Cuenta de origen</small><b>${escapeHtml(archivo.nom_banco)}</b><span>${escapeHtml(archivo.tipo_cuenta)} · ${escapeHtml(archivo.cta_empresa)}</span></div>
            </div>
            <div class="det-dato">
                <span class="det-dato-ico" aria-hidden="true"><i class="fas fa-calendar-check"></i></span>
                <div><small>Fecha de aplicación</small><b>${formatDate(archivo.fecha_aplicacion)}</b></div>
            </div>
            <div class="det-dato">
                <span class="det-dato-ico" aria-hidden="true"><i class="fas fa-file-export"></i></span>
                <div><small>Fecha de generación</small><b>${archivo.fec_generacion ? formatDate(archivo.fec_generacion) : 'Sin generar'}</b></div>
            </div>
        </div>`;

    // Lo que llega del servidor se limpia de la vez anterior; se abre en "Pagos"
    ['detail-alertas', 'detail-seguridad', 'detail-pagos-estados', 'detail-aviso-seguridad']
        .forEach(id => { const el = document.getElementById(id); if (el) el.innerHTML = ''; });
    setText('detail-pagos-titulo', tituloPagos);
    setText('det-tab-pagos-count', '');
    setText('det-tab-desc-count', '');
    ['det-tab-seg-alerta', 'det-tab-desc-alerta'].forEach(id => {
        const el = document.getElementById(id);
        if (el) { el.hidden = true; el.innerHTML = ''; }
    });
    det.esNomina = esNomina;
    det.esInversion = esInversion;
    det.pagos = []; det.incs = []; det.descs = [];
    det.pagina = { pagos: 1, seguridad: 1, descargas: 1 };
    activarPestanaDetalle('pagos');

    show('modal-detail');

    const detalleList = document.getElementById('detalle-pagos-list');
    detalleList.innerHTML = '<div class="empty-state"><i class="fas fa-spinner fa-spin"></i><p>Cargando...</p></div>';

    const formData = new FormData();
    formData.append('btn_ver_detalle', '1');
    formData.append('hid_id_archivo_plano', archivo.id_archivo_plano);

    try {
        const result = await enviarPost(formData, 'btn_ver_detalle');
        if (!result.success) {
            detalleList.innerHTML = `<p class="tcx-lista-msg error">${escapeHtml(result.message || 'Error al cargar el detalle.')}</p>`;
            return;
        }
        const detalle = result.detalle || [];
        renderSeguridadDetalle(result.seguridad, detalle);
        if (detalle.length === 0) {
            detalleList.innerHTML = '<p class="tcx-lista-msg">Este archivo no tiene pagos.</p>';
            return;
        }

        // Total real del detalle
        setText('detail-total', formatCurrency(detalle.reduce((n, d) => n + Number(d.val_a_pagar || 0), 0)));
        setText('detail-total-cant', plural(detalle.length, ...unidad));
        setText('det-tab-pagos-count', detalle.length);

        // Cuántos aprobados, rechazados y sin respuesta (junto al título)
        const cuenta = {};
        detalle.forEach(d => { const k = ESTADOS_PAGO_DET[Number(d.estado_pago)] ? Number(d.estado_pago) : 0; cuenta[k] = (cuenta[k] || 0) + 1; });
        document.getElementById('detail-pagos-estados').innerHTML = '<span class="det-panel-cab-txt">Respuesta del banco</span>' + [2, 3, 1, 0]
            .filter(k => cuenta[k])
            .map(k => {
                const [t, txt] = ESTADOS_PAGO_DET[k] || ['mute', 'Sin respuesta'];
                // "1 aprobado" / "8 aprobados" ("sin respuesta" no cambia)
                const etiqueta = txt.toLowerCase();
                return `<span class="det-conteo ${t}"><b>${cuenta[k]}</b> ${cuenta[k] > 1 && k !== 0 ? etiqueta + 's' : etiqueta}</span>`;
            }).join('');

        det.pagos = detalle;
        renderPagosDetalle();
        renderPaginadorDetalle();
    } catch (err) {
        detalleList.innerHTML = '<p class="tcx-lista-msg error">Error de conexión al cargar el detalle.</p>';
    }
}

// Pestaña "Seguridad": inconsistencias de la respuesta del banco (#detail-alertas).
// Pestaña "Foto y descargas": foto de la primera descarga y bitácora (#detail-seguridad).
// Además pone las alertas en las pestañas y el aviso de la pestaña "Pagos".
const CAMPOS_INC_DET = { CUENTA: ['Cuenta destino', 'fa-building-columns'], VALOR: ['Valor', 'fa-dollar-sign'], DOCUMENTO: ['Documento', 'fa-id-card'], TOTAL: ['Total del archivo', 'fa-sack-dollar'] };

function renderSeguridadDetalle(seg, detalle = []) {
    if (!seg) return;
    const alertas   = document.getElementById('detail-alertas');
    const seguridad = document.getElementById('detail-seguridad');

    // ---- Inconsistencias: la misma diferencia registrada en varios intentos de importar va en una sola tarjeta ----
    const inc = seg.inconsistencias || [];
    const grupos = [];
    const porClave = new Map();
    inc.forEach(i => {   // vienen de la más reciente a la más antigua
        const clave = [i.num_linea, i.nom_campo, i.val_banco, i.val_erp].join('|');
        if (!porClave.has(clave)) { porClave.set(clave, { ...i, veces: 0 }); grupos.push(porClave.get(clave)); }
        porClave.get(clave).veces++;
    });
    det.incs = grupos;
    if (alertas) renderInconsistenciasDetalle(detalle);

    // ---- Seguridad: foto de la primera descarga y descargas ----
    if (!seguridad) return;
    const desc = seg.descargas || [];
    det.descs = desc;
    const distintas = desc.filter(d => !d.ind_coincide).length;

    let foto;
    if (seg.foto) {
        foto = `
            <div class="det-foto${distintas ? ' bad' : ''}">
                <span class="det-dato-ico" aria-hidden="true"><i class="fas fa-camera"></i></span>
                <div class="det-foto-info">
                    <small>Foto de la primera descarga</small>
                    <b>${plural(Number(seg.foto.cant_lineas) || 0, 'pago', 'pagos')} · ${formatCurrency(seg.foto.val_total)}</b>
                </div>
                <span class="det-estado ${distintas ? 'bad' : 'ok'}">
                    <i class="fas fa-${distintas ? 'triangle-exclamation' : 'check'}" aria-hidden="true"></i>
                    ${distintas ? `${plural(distintas, 'descarga distinta', 'descargas distintas')}` : (desc.length > 1 ? 'Todas las descargas coinciden' : 'Coincide')}
                </span>
            </div>`;
    } else {
        foto = `
            <div class="det-foto vacia">
                <span class="det-dato-ico" aria-hidden="true"><i class="fas fa-camera"></i></span>
                <div class="det-foto-info">
                    <small>Foto de la primera descarga</small>
                    <span>Este archivo todavía no se ha descargado: la foto se toma en la primera descarga.</span>
                </div>
            </div>`;
    }

    // Alertas: etiqueta roja en cada pestaña y botones cortos en la barra de "Pagos"
    const cantInc = grupos.length;
    const ponerAlerta = (id, cant, uno, varios) => {
        const el = document.getElementById(id);
        if (!el) return;
        el.hidden = cant === 0;
        el.innerHTML = cant ? `<i class="fas fa-triangle-exclamation" aria-hidden="true"></i>${cant}` : '';
        el.title = cant ? plural(cant, uno, varios) : '';
    };
    ponerAlerta('det-tab-seg-alerta',  cantInc,   'inconsistencia', 'inconsistencias');
    ponerAlerta('det-tab-desc-alerta', distintas, 'descarga distinta a la foto', 'descargas distintas a la foto');
    setText('det-tab-desc-count', desc.length || '');

    const aviso = document.getElementById('detail-aviso-seguridad');
    if (aviso) {
        const botones = [];
        if (cantInc) botones.push(`<button type="button" class="det-ir" data-det-ir="seguridad" title="El banco respondió datos distintos a los del ERP: esas líneas no se dieron por pagadas"><i class="fas fa-triangle-exclamation" aria-hidden="true"></i>${plural(cantInc, 'inconsistencia', 'inconsistencias')} <i class="fas fa-arrow-right" aria-hidden="true"></i></button>`);
        if (distintas) botones.push(`<button type="button" class="det-ir" data-det-ir="descargas" title="Hay descargas del archivo que no coinciden con la foto de la primera descarga"><i class="fas fa-triangle-exclamation" aria-hidden="true"></i>${plural(distintas, 'descarga distinta', 'descargas distintas')} <i class="fas fa-arrow-right" aria-hidden="true"></i></button>`);
        aviso.innerHTML = botones.length ? `<div class="det-ir-grupo">${botones.join('')}</div>` : '';
    }

    // La pestaña ya dice "Foto y descargas": la foto arriba y, debajo, las descargas (4 por página)
    seguridad.innerHTML = `
        <section class="det-seccion">
            ${foto}
            ${desc.length ? `<span class="det-panel-cab-txt">Descargas registradas (${desc.length})</span>` : ''}
            <div id="det-descargas-pag"></div>
        </section>`;
    renderDescargasDetalle();
    renderPaginadorDetalle();
}

// ---- Pestaña Seguridad: inconsistencias, 4 por página (2 × 2) ----
function renderInconsistenciasDetalle(detalle = det.pagos) {
    const alertas = document.getElementById('detail-alertas');
    if (!alertas) return;
    const grupos = det.incs;
    {
        const dato = (campo, v) => {
            const t = String(v ?? '').trim();
            if (!t) return '';
            return (campo === 'VALOR' || campo === 'TOTAL') && /^-?\d+(\.\d+)?$/.test(t) ? formatCurrency(t) : t;
        };

        // Sin inconsistencias: se dice si el banco ya respondió o no
        const hayRespuesta = detalle.some(d => ESTADOS_PAGO_DET[Number(d.estado_pago)]);
        alertas.innerHTML = grupos.length === 0 ? `
            <div class="det-vacio ${hayRespuesta ? 'ok' : ''}">
                <i class="fas ${hayRespuesta ? 'fa-shield-halved' : 'fa-hourglass-half'}" aria-hidden="true"></i>
                <b>${hayRespuesta ? 'Sin inconsistencias' : 'Todavía no hay respuesta del banco'}</b>
                <span>${hayRespuesta
                    ? 'La respuesta del banco coincidió con el ERP en cuenta, documento y valor.'
                    : 'Cuando se importe, aquí aparecerá cualquier dato que no coincida con el ERP.'}</span>
            </div>` : `
            <section class="det-seccion">
                <!-- (01-dic) Título y aviso en una sola línea (la pestaña mide lo mismo que las demás) -->
                <div class="det-aviso det-aviso-linea" title="Estas líneas no se dieron por pagadas: el banco respondió datos distintos a los del ERP. Revise con el banco antes de volver a importar.">
                    <i class="fas fa-triangle-exclamation" aria-hidden="true"></i>
                    <p><strong>${plural(grupos.length, 'inconsistencia', 'inconsistencias')}</strong> · estas líneas no se dieron por pagadas: el banco respondió datos distintos a los del ERP. Revise con el banco antes de volver a importar.</p>
                </div>
                <div class="det-inc-lista">
                    ${paginaDe(grupos, 'seguridad').map(g => {
                        const deTodo = Number(g.num_linea) <= 0;
                        const [campoTxt, campoIco] = CAMPOS_INC_DET[g.nom_campo] || [capitalizar(g.nom_campo), 'fa-circle-info'];
                        const banco = dato(g.nom_campo, g.val_banco);
                        const erp   = dato(g.nom_campo, g.val_erp);
                        return `
                            <div class="det-inc">
                                <div class="det-inc-cab">
                                    <div class="det-inc-quien">
                                        <b title="${escapeHtml(deTodo ? 'Todo el archivo' : (g.nom_beneficiario || 'Beneficiario sin nombre'))}">${escapeHtml(deTodo ? 'Todo el archivo' : (g.nom_beneficiario || 'Beneficiario sin nombre'))}</b>
                                        ${deTodo ? '' : `<small>Línea ${escapeHtml(g.num_linea)}</small>`}
                                    </div>
                                    <span class="det-chip"><i class="fas ${campoIco}" aria-hidden="true"></i>${escapeHtml(campoTxt)}</span>
                                </div>
                                <div class="det-inc-comparar">
                                    <div class="det-inc-valor banco"><small>El banco dice</small><b class="${banco ? '' : 'vacio'}">${escapeHtml(banco || '(vacío)')}</b></div>
                                    <span class="det-inc-distinto" aria-label="es distinto de">≠</span>
                                    <div class="det-inc-valor"><small>El ERP tiene</small><b class="${erp ? '' : 'vacio'}">${escapeHtml(erp || '—')}</b></div>
                                </div>
                                <p class="det-inc-pie"><i class="fas fa-clock-rotate-left" aria-hidden="true"></i>
                                    ${g.veces > 1 ? `Registrada ${g.veces} veces · la última` : 'Registrada'}
                                    por <b>${escapeHtml(g.id_usuario || '—')}</b> el ${escapeHtml(fechaHoraDet(g.fec_registro))}</p>
                            </div>`;
                    }).join('')}
                </div>
            </section>`;
    }
}

// ---- Pestaña Foto y descargas: 4 descargas por página (filas vacías al final) ----
function renderDescargasDetalle() {
    const cont = document.getElementById('det-descargas-pag');
    if (!cont) return;
    if (!det.descs.length) { cont.innerHTML = ''; return; }
    const pagina = paginaDe(det.descs, 'descargas');
    cont.innerHTML = `
        <ul class="det-descargas">
            ${pagina.map(d => `
                <li class="${d.ind_coincide ? '' : 'bad'}">
                    <span class="det-desc-num">${escapeHtml(d.num_descarga)}</span>
                    <div class="det-desc-info">
                        <b>${escapeHtml(d.id_usuario || '—')}</b>
                        <small>${escapeHtml(fechaHoraDet(d.fec_descarga))}${d.ip_conexion ? ` · IP ${escapeHtml(d.ip_conexion)}` : ''}</small>
                    </div>
                    <span class="det-estado ${d.ind_coincide ? 'ok' : 'bad'}">${d.ind_coincide ? 'Igual a la foto' : 'Distinta a la foto'}</span>
                </li>`).join('')}
            ${'<li class="det-desc-vacia" aria-hidden="true"></li>'.repeat(DET_POR_PAGINA - pagina.length)}
        </ul>`;
}

// Pestañas del detalle: "pagos" | "seguridad"
function activarPestanaDetalle(nombre) {
    det.tab = nombre;
    renderPaginadorDetalle();
    document.querySelectorAll('#modal-detail .det-tab').forEach(tab => {
        const activa = tab.dataset.detTab === nombre;
        tab.classList.toggle('active', activa);
        tab.setAttribute('aria-selected', activa ? 'true' : 'false');
        tab.tabIndex = activa ? 0 : -1;
        const panel = document.getElementById(tab.getAttribute('aria-controls'));
        if (panel) panel.hidden = !activa;
    });
    const cuerpo = document.querySelector('#modal-detail .det-body');
    const tabs   = document.querySelector('#modal-detail .det-tabs');
    // Si se bajó con el scroll, se vuelve a las pestañas para ver el inicio de la sección
    if (cuerpo && tabs && cuerpo.scrollTop > tabs.offsetTop) cuerpo.scrollTop = tabs.offsetTop - 12;
}

function closeDetailModal() {
    hide('modal-detail');
}

// ============================================================
// 5.1 DESCARGA DEL ARCHIVO PLANO (CSV)
// ============================================================
// Si el servidor pudo armar el CSV responde text/csv y se descarga como blob;
// si algo falló responde JSON y se muestra el mensaje.
async function descargarArchivoPlano(id) {
    if (!id) return;

    const formData = new FormData();
    formData.append('btn_descargar_archivo_plano', '1');
    formData.append('hid_id_archivo_plano', id);

    try {
        const response = await fetch(window.location.href, { method: 'POST', body: formData });
        const contentType = response.headers.get('Content-Type') || '';

        if (contentType.includes('application/json')) {
            let result;
            try { result = await response.json(); } catch (e) { result = {}; }
            console.error('[archivo_plano] btn_descargar_archivo_plano falló:', result);
            showToast(result.message || 'No se pudo descargar el archivo.', 'error');
            return;
        }
        if (!response.ok) {
            showToast('No se pudo descargar el archivo (error del servidor).', 'error');
            return;
        }

        const blob = await response.blob();
        let nombreArchivo = `archivo_plano_${id}.csv`;
        const match = (response.headers.get('Content-Disposition') || '').match(/filename="?([^"]+)"?/);
        if (match && match[1]) nombreArchivo = match[1].trim();

        const url = URL.createObjectURL(blob);
        const a = document.createElement('a');
        a.href = url;
        a.download = nombreArchivo;
        document.body.appendChild(a);
        a.click();
        a.remove();
        setTimeout(() => URL.revokeObjectURL(url), 1000);

        // Foto del archivo: lo que hay que comparar con el portal del banco.
        // La página se recarga al cerrar el aviso (la primera descarga marca
        // el archivo como generado y la tabla debe mostrarlo).
        mostrarFotoDescarga({
            cant:     Number(response.headers.get('X-Foto-Cant') || 0),
            total:    Number(response.headers.get('X-Foto-Total') || 0),
            descarga: Number(response.headers.get('X-Foto-Descarga') || 1),
            coincide: response.headers.get('X-Foto-Coincide') !== '0',
            nombre:   nombreArchivo,
        });
    } catch (err) {
        console.error('[archivo_plano] Error de red al descargar:', err);
        showToast('Error de conexión al descargar el archivo.', 'error');
    }
}

// ============================================================
// 5.2 FOTO DE LA DESCARGA
// ------------------------------------------------------------
// Después de descargar se muestra cuántos pagos lleva el archivo y por
// cuánto suma. Quien aprueba en el portal del banco compara esos dos números
// con el resumen del lote: si no coinciden, alguien modificó el archivo.
// ============================================================
let recargarAlCerrarFoto = false;

function mostrarFotoDescarga(f) {
    recargarAlCerrarFoto = true;
    setText('foto-cant', String(f.cant));
    setText('foto-total', formatCurrency(f.total));
    setText('foto-nombre', f.nombre);

    // Estado de esta descarga: ok (primera), warn (repetida), bad (no coincide).
    // El modal lleva data-estado para que el CSS cambie el énfasis (en "bad"
    // el aviso sube arriba y las cifras se marcan en rojo).
    const estado = !f.coincide ? 'bad' : (f.descarga > 1 ? 'warn' : 'ok');
    const avisos = {
        ok: {
            icono:  'fa-circle-check',
            titulo: 'Primera descarga',
            texto:  'El archivo quedó marcado como generado y registrado con su usuario, fecha y hora.',
        },
        warn: {
            icono:  'fa-clock-rotate-left',
            titulo: `Descarga número ${Number(f.descarga) || 2}`,
            texto:  'Este archivo ya se había descargado. Esta descarga quedó registrada con su usuario, fecha y hora.',
        },
        bad: {
            icono:  'fa-triangle-exclamation',
            titulo: 'El archivo NO coincide con la primera descarga',
            texto:  'No lo suba al banco. Avise al jefe de Tesorería antes de continuar.',
        },
    };
    const a = avisos[estado];

    document.getElementById('foto-box')?.setAttribute('data-estado', estado);
    const aviso = document.getElementById('foto-aviso-descarga');
    if (aviso) {
        aviso.className = `ap-foto-estado ${estado}`;
        aviso.innerHTML = `
            <span class="ap-foto-estado-ico" aria-hidden="true"><i class="fas ${a.icono}"></i></span>
            <div><b>${escapeHtml(a.titulo)}</b><span>${escapeHtml(a.texto)}</span></div>`;
    }
    show('modal-foto');
    // El foco va al botón: Enter cierra el aviso y el lector de pantalla lee el diálogo
    setTimeout(() => document.getElementById('foto-btn-ok')?.focus(), 50);
}

function cerrarFotoDescarga() {
    hide('modal-foto');
    if (recargarAlCerrarFoto) {
        recargarAlCerrarFoto = false;
        location.reload();
    }
}

// ============================================================
// 6. LISTA: SECCIONES, INDICADORES, FILTROS, ORDEN Y PAGINADOR
// ------------------------------------------------------------
// Las tablas las pinta este archivo desde archivosData (PHP). Tres secciones
// (Proveedores / Nómina / Inversiones), cada una con su tabla y su orden; el
// paginador es uno solo (componentes compartidos de erp_ui.js).
// Indicadores y conteos: sobre TODOS los archivos de la sección activa.
// Clic (o Enter/espacio) en la fila abre el detalle. La sección se recuerda
// en sessionStorage para que al recargar (después de editar, devolver o
// descargar) se quede en la misma.
// ============================================================
const SECCIONES = ['proveedores', 'nomina', 'inversiones'];
let seccion = 'proveedores';
let pag = null;
const ordenes = {};
const normArc = t => (window.erpNormalizar ? erpNormalizar(t) : String(t ?? '').toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '').trim());
const archivosSeccion = () => ((typeof archivosData !== 'undefined' && archivosData && archivosData[seccion]) || []);
const todosArchivos = () => (typeof archivosData !== 'undefined' && archivosData ? SECCIONES.flatMap(s => archivosData[s] || []) : []);
const fechaCortaArc = v => String(v || '').slice(0, 10);
const periodoArc = a => `${a.ano_nomina}-${String(Number(a.mes_nomina)).padStart(2, '0')}`;
const plural = (n, uno, varios) => `${n} ${n === 1 ? uno : varios}`;

function columnasOrden(sec) {
    const comunes = {
        'Archivo':          { valor: a => a.nom_archivo },
        'Cuenta de origen': { valor: a => `${a.nom_banco} ${a.cta_empresa}` },
        'Aplicación':       { valor: a => fechaCortaArc(a.fecha_aplicacion), tipo: 'fecha' },
        'Generación':       { valor: a => fechaCortaArc(a.fec_generacion), tipo: 'fecha' },
        'Estado':           { valor: a => a.estado },
    };
    const total = { valor: a => Number(a.total) || 0, tipo: 'numero' };
    if (sec === 'nomina') return { ...comunes, 'Periodo': { valor: a => `${periodoArc(a)}-${a.val_periodo}` }, 'Empleados': total };
    if (sec === 'inversiones') return { ...comunes, 'Inversores': { valor: a => fechaCortaArc(a.max_vencimiento), tipo: 'fecha' }, 'Cuotas': total };
    return { ...comunes, 'Pagos': total };
}

function prepararLista() {
    if (!pag && window.ErpPaginador) {
        pag = ErpPaginador.crear({ lista: document.getElementById('tbody-proveedores'), onCambio: renderArchivos, tam: 25 });
    }
    if (window.ErpOrden) {
        SECCIONES.forEach(sec => {
            if (ordenes[sec]) return;
            ordenes[sec] = ErpOrden.crear({
                tabla: document.getElementById(`tabla-${sec}`),
                columnas: columnasOrden(sec),
                onCambio: () => { if (pag) pag.inicio(); renderArchivos(); },
            });
        });
    }
}

function cambiarSeccion(nueva, guardar = true) {
    if (!SECCIONES.includes(nueva)) nueva = 'proveedores';
    seccion = nueva;

    document.querySelectorAll('#mod-archivo-plano .ap-tab').forEach(tab => {
        const activa = tab.dataset.tab === nueva;
        tab.classList.toggle('active', activa);
        tab.setAttribute('aria-selected', activa ? 'true' : 'false');
    });
    SECCIONES.forEach(sec => {
        const t = document.getElementById(`tabla-${sec}`);
        if (t) t.hidden = sec !== nueva;
    });
    // Los de proveedores y los de nómina se arman aquí; los de inversiones los envía Financiero
    const btnNuevo = document.getElementById('btn-add-archivo');
    if (btnNuevo) btnNuevo.hidden = nueva === 'inversiones';

    const buscador = document.getElementById('archivo-search');
    if (buscador) {
        buscador.placeholder = {
            nomina:      'Buscar por nombre, periodo, banco o cuenta...',
            inversiones: 'Buscar por nombre, banco o cuenta...',
        }[nueva] || 'Buscar por nombre, banco o cuenta...';
    }

    if (guardar) {
        try { sessionStorage.setItem('archivo_plano_seccion', nueva); } catch (e) { /* sin almacenamiento */ }
    }
    updateStats();
    clearFilters();
    if (window.ErpListaFija) ErpListaFija.ajustar();
}

function seccionGuardada() {
    const delHash = location.hash.slice(1);
    if (SECCIONES.includes(delHash)) return delHash;
    try { return sessionStorage.getItem('archivo_plano_seccion') || 'proveedores'; } catch (e) { return 'proveedores'; }
}

function poneIndicador(n, label, icono, valor, hint) {
    setText(`stat-${n}-label`, label);
    const ico = document.getElementById(`stat-${n}-icono`);
    if (ico && icono) ico.className = `fas ${icono}`;
    setText(`stat-${n}`, valor);
    setText(`stat-${n}-hint`, hint);
}

function updateStats() {
    const data = archivosSeccion();
    const generados = data.filter(a => a.generado).length;
    const porGenerar = data.length - generados;
    setText('stat-2', porGenerar);
    if (seccion === 'proveedores') {
        const valorPend = data.filter(a => !a.generado).reduce((t, a) => t + (Number(a.total) || 0), 0);
        poneIndicador(1, 'Total archivos', 'fa-file-invoice', data.length, 'Armados desde un cronograma');
        poneIndicador(3, 'Generados', 'fa-check-circle', generados, 'CSV descargado para el banco');
        poneIndicador(4, 'Valor por generar', 'fa-coins', formatCurrency(valorPend), plural(porGenerar, 'archivo pendiente', 'archivos pendientes'));
    } else {
        const esperando = data.filter(a => a.estado === 'esperando').length;
        const rechazos  = data.filter(a => a.estado === 'rechazos').length;
        poneIndicador(1, seccion === 'nomina' ? 'Archivos de nómina' : 'Recibidos de Financiero', seccion === 'nomina' ? 'fa-users' : 'fa-inbox', data.length,
            seccion === 'nomina' ? 'Armados desde un cronograma' : 'Enviados por el área Financiera');
        poneIndicador(3, 'Esperando al banco', 'fa-building-columns', esperando, 'Generados, sin respuesta completa');
        poneIndicador(4, 'Con rechazos', 'fa-circle-exclamation', rechazos, 'Hay que corregir y reenviar');
    }
    setText('arc-cnt-all', data.length);
    setText('arc-cnt-generado', generados);
    setText('arc-cnt-pendiente', porGenerar);

    // "Con alertas": solo se muestra si hay (o si es el filtro que está puesto)
    const conAlertas = data.filter(a => alertasArchivo(a).activa).length;
    setText('arc-cnt-alertas', conAlertas);
    const btnAlertas = document.getElementById('arc-btn-alertas');
    if (btnAlertas) btnAlertas.hidden = conAlertas === 0 && val('archivo-filtro-estado') !== 'alertas';

    pintarAlertasSeguridad();
}

// ---------- ALERTAS DE SEGURIDAD ----------
// Un archivo tiene alerta si tiene inconsistencias en la respuesta del banco o
// descargas distintas a la foto. Está ACTIVA mientras queden líneas sin
// respuesta del banco (la importación es todo o nada: una inconsistencia deja
// las líneas sin responder). Cuando el banco ya respondió todas, queda como
// historial: sale del banner y del filtro, y en la fila es una nota gris.
function alertasArchivo(a) {
    const inc   = Number(a.cant_inconsistencias) || 0;
    const desc  = Number(a.cant_desc_distintas)  || 0;
    const hay   = inc + desc > 0;
    const pendientes = (Number(a.cant_lineas) || 0) - (Number(a.cant_con_respuesta) || 0);
    return { inc, desc, hay, activa: hay && pendientes > 0 };
}

const NOMBRE_SECCION = { proveedores: 'Proveedores', nomina: 'Nómina', inversiones: 'Inversiones' };

// Banner de arriba y etiqueta de cada pestaña de sección (cuentan todas las secciones)
function pintarAlertasSeguridad() {
    const porSeccion = {};
    let archivosInc = 0, archivosDesc = 0, total = 0;
    SECCIONES.forEach(sec => {
        const conAlerta = ((typeof archivosData !== 'undefined' && archivosData && archivosData[sec]) || [])
            .map(alertasArchivo).filter(x => x.activa);
        porSeccion[sec] = conAlerta.length;
        total        += conAlerta.length;
        archivosInc  += conAlerta.filter(x => x.inc).length;
        archivosDesc += conAlerta.filter(x => x.desc).length;

        const etiqueta = document.getElementById(`ap-tab-seg-${sec}`);
        if (etiqueta) {
            etiqueta.hidden = conAlerta.length === 0;
            etiqueta.innerHTML = conAlerta.length ? `<i class="fas fa-shield-halved" aria-hidden="true"></i>${conAlerta.length}` : '';
            etiqueta.title = conAlerta.length ? `${plural(conAlerta.length, 'archivo', 'archivos')} con alertas de seguridad` : '';
        }
    });

    const banner = document.getElementById('ap-banner-seguridad');
    if (!banner) return;
    const antes = banner.hidden;
    banner.hidden = total === 0;
    if (total > 0) {
        const detalle = [];
        if (archivosInc)  detalle.push(`${archivosInc} con inconsistencias en la respuesta del banco`);
        if (archivosDesc) detalle.push(`${archivosDesc} con descargas distintas a la foto`);
        const botones = SECCIONES.filter(sec => porSeccion[sec]).map(sec => `
            <button type="button" class="ap-banner-seg-ir" data-ir-alertas="${sec}" title="Ver los archivos con alertas de ${NOMBRE_SECCION[sec]}">
                ${NOMBRE_SECCION[sec]} <b>${porSeccion[sec]}</b> <i class="fas fa-arrow-right" aria-hidden="true"></i>
            </button>`).join('');
        banner.innerHTML = `
            <span class="ap-banner-seg-ico" aria-hidden="true"><i class="fas fa-shield-halved"></i></span>
            <div class="ap-banner-seg-txt">
                <b>${total === 1 ? '1 archivo tiene alertas de seguridad' : `${total} archivos tienen alertas de seguridad`}</b>
                <span>${detalle.join(' · ')}. Revíselos antes de volver a subir o importar.</span>
            </div>
            <div class="ap-banner-seg-acciones">${botones}</div>`;
    }
    // El banner cambia el alto disponible para la lista fija
    if (antes !== banner.hidden && window.ErpListaFija) ErpListaFija.ajustar();
}

// Ir a una sección mostrando solo sus archivos con alertas
function verAlertasSeccion(sec) {
    if (sec !== seccion) cambiarSeccion(sec);
    setVal('archivo-filtro-estado', 'alertas');
    updateStats();                                   // muestra el botón "Con alertas" si estaba oculto
    if (window.ErpFiltros) ErpFiltros.sincronizar();
    applyFilters();
}

function hayFiltros() {
    return val('archivo-search').trim() !== '' || (val('archivo-filtro-estado') || 'all') !== 'all';
}

function getFilteredArchivos() {
    const q = normArc(val('archivo-search'));
    const estado = val('archivo-filtro-estado') || 'all';
    return archivosSeccion().filter(a => {
        if (estado === 'generado' && !a.generado) return false;
        if (estado === 'pendiente' && a.generado) return false;
        if (estado === 'alertas' && !alertasArchivo(a).activa) return false;
        const texto = `${a.id_archivo_plano} ${a.nom_archivo} ${a.nom_banco} ${a.cta_empresa} ${a.es_nomina ? periodoArc(a) : ''} ${a.periodo_nomina || ''} ${a.nom_cxp_nomina || ''}`;
        if (q && !normArc(texto).includes(q)) return false;
        return true;
    });
}

function applyFilters() {
    if (pag) pag.inicio();
    renderArchivos();
}

function clearFilters() {
    setVal('archivo-search', '');
    setVal('archivo-filtro-estado', 'all');
    if (window.ErpFiltros) ErpFiltros.sincronizar();
    applyFilters();
}

// Si un archivo se descargó más de una vez, se avisa en la lista
function notaDescargas(a) {
    const n = Number(a.cant_descargas) || 0;
    return n > 1 ? `<span class="tcx-sub ap-descargas-multi" title="Ver el detalle para saber quién y cuándo"><i class="fas fa-download"></i> Descargado ${n} veces</span>` : '';
}

function celdaEstado(a) {
    return celdaEstadoBase(a) + notaDescargas(a) + notaSeguridad(a);
}

// Alertas en la fila: botón rojo que abre el detalle en la pestaña indicada.
// Si ya están resueltas (el banco respondió todo), queda una nota gris.
function notaSeguridad(a) {
    const al = alertasArchivo(a);
    if (!al.hay) return '';
    if (!al.activa) {
        const partes = [];
        if (al.inc)  partes.push(plural(al.inc, 'inconsistencia', 'inconsistencias'));
        if (al.desc) partes.push(plural(al.desc, 'descarga distinta', 'descargas distintas'));
        return `<button type="button" class="ap-seg-nota" data-action="seguridad" data-pestana="${al.inc ? 'seguridad' : 'descargas'}"
                    title="Ya resuelto: el banco respondió todas las líneas. Ver el historial">
                    <i class="fas fa-clock-rotate-left" aria-hidden="true"></i> ${partes.join(' · ')} (resuelto)</button>`;
    }
    let html = '';
    if (al.inc) {
        html += `<button type="button" class="ap-seg-alerta" data-action="seguridad" data-pestana="seguridad"
                    title="El banco respondió datos distintos a los del ERP. Ver en el detalle">
                    <i class="fas fa-triangle-exclamation" aria-hidden="true"></i> ${plural(al.inc, 'inconsistencia', 'inconsistencias')}</button>`;
    }
    if (al.desc) {
        html += `<button type="button" class="ap-seg-alerta" data-action="seguridad" data-pestana="descargas"
                    title="Una descarga no coincide con la foto de la primera. Ver en el detalle">
                    <i class="fas fa-camera" aria-hidden="true"></i> ${plural(al.desc, 'descarga distinta', 'descargas distintas')}</button>`;
    }
    return html;
}

function celdaEstadoBase(a) {
    if (!a.es_externo) return a.generado ? '<span class="badge ok">Generado</span>' : '<span class="badge warn">Por generar</span>';
    const cant = Number(a.cant_lineas) || 0, apr = Number(a.nom_aprobados) || 0, rec = Number(a.nom_rechazados) || 0;
    const fem = a.es_inversion;   // cuotas (femenino) / empleados (masculino)
    switch (a.estado) {
        case 'por_generar': return '<span class="badge warn">Por generar</span>';
        case 'esperando':   return `<span class="badge info">Esperando banco</span><span class="tcx-sub">${apr + rec} de ${cant} con respuesta</span>`;
        case 'pagado':      return '<span class="badge ok">Pagado</span>';
        default:            return `<span class="badge bad">Con rechazos</span><span class="tcx-sub">${rec} rechazad${fem ? 'a' : 'o'}${rec !== 1 ? 's' : ''} · ${apr} pagad${fem ? 'a' : 'o'}${apr !== 1 ? 's' : ''}</span>`;
    }
}

function celdaAcciones(a) {
    const nombre = escapeHtml(a.nom_archivo);
    let html = `<button type="button" class="btn-icon-sm view" data-action="descargar" title="Descargar CSV" aria-label="Descargar el CSV de ${nombre}"><i class="fas fa-download"></i></button>`;
    if (a.generado) {
        html += `<span class="accion-bloqueada" title="Archivo generado: no se puede editar${a.es_nomina ? ' ni anular' : (a.es_externo ? ' ni devolver' : '')}"><i class="fas fa-lock" aria-hidden="true"></i></span>`;
    } else {
        html += `<button type="button" class="btn-icon-sm edit" data-action="editar" title="${a.es_externo ? 'Editar nombre, cuenta de origen y fecha' : 'Editar nombre'}" aria-label="Editar ${nombre}"><i class="fas fa-pen"></i></button>`;
        if (a.es_nomina) {
            const tituloAnular = a.id_cxp_nomina ? 'Anular el archivo (la nómina sigue programada)' : 'Anular el archivo (los empleados vuelven a Nómina)';
            html += `<button type="button" class="btn-icon-sm reject" data-action="devolver" title="${tituloAnular}" aria-label="Anular ${nombre}"><i class="fas fa-ban"></i></button>`;
        } else if (a.es_externo) {
            html += `<button type="button" class="btn-icon-sm reject" data-action="devolver" title="Devolver a ${escapeHtml(a.modulo_origen || 'Financiero')}" aria-label="Devolver ${nombre}"><i class="fas fa-rotate-left"></i></button>`;
        }
    }
    return `<td class="col-acciones"><div class="actions-cell">${html}</div></td>`;
}

function filaArchivo(a) {
    const id = escapeHtml(a.id_archivo_plano);
    const cant = Number(a.cant_lineas) || 0;
    const archivo = `<td><span class="tcx-fuerte">${escapeHtml(a.nom_archivo)}</span><span class="tcx-sub">#${id}</span></td>`;
    const origen = `<td>${escapeHtml(a.nom_banco)}<span class="tcx-sub">${escapeHtml(a.cta_empresa)} · ${escapeHtml(a.tipo_cuenta)}</span></td>`;
    const unidad = a.es_nomina ? ['empleado', 'empleados'] : a.es_inversion ? ['cuota', 'cuotas'] : ['pago', 'pagos'];
    const total = `<td class="tcx-num"><span class="tcx-fuerte">${formatCurrency(a.total)}</span><span class="tcx-sub">${plural(cant, unidad[0], unidad[1])}</span></td>`;
    const fechas = `<td class="tcx-num">${escapeHtml(formatDate(fechaCortaArc(a.fecha_aplicacion)))}</td><td class="tcx-num">${escapeHtml(formatDate(fechaCortaArc(a.fec_generacion)))}</td>`;
    let segunda = '';
    if (seccion === 'nomina') {
        segunda = `<td><span class="tcx-fuerte">${escapeHtml(periodoArc(a))}</span><span class="tcx-sub">Periodo ${escapeHtml(Number(a.val_periodo))}${a.nom_cronograma ? ` · ${escapeHtml(a.nom_cronograma)}` : ''}</span></td>`;
    } else if (seccion === 'inversiones') {
        segunda = `<td><span class="tcx-fuerte">${plural(Number(a.cant_inversores) || 0, 'inversor', 'inversores')}</span><span class="tcx-sub">${plural(Number(a.cant_proyectos) || 0, 'proyecto', 'proyectos')} · vencen hasta ${escapeHtml(formatDate(fechaCortaArc(a.max_vencimiento)))}</span></td>`;
    }
    const cuerpo = seccion === 'proveedores' ? archivo + origen + total : archivo + segunda + origen + total;
    const conAlerta = alertasArchivo(a).activa;
    return `<tr data-fila-abre data-id="${id}" tabindex="0"${conAlerta ? ' class="ap-fila-alerta"' : ''} aria-label="Ver el archivo ${escapeHtml(a.nom_archivo)}${conAlerta ? ' (con alertas de seguridad)' : ''}">
        ${cuerpo}${fechas}<td><div class="tcx-estado">${celdaEstado(a)}</div></td>${celdaAcciones(a)}
    </tr>`;
}

// Lista: filtrar → contar → ordenar → paginar → pintar (sección activa)
function renderArchivos() {
    prepararLista();
    let filas = getFilteredArchivos();
    setText('archivos-count', `${filas.length} resultado${filas.length !== 1 ? 's' : ''}`);
    const btnClear = document.getElementById('btn-clear-filters');
    if (btnClear) btnClear.hidden = !hayFiltros();

    const tbody = document.getElementById(`tbody-${seccion}`);
    if (!tbody) return;
    const columnas = seccion === 'proveedores' ? 7 : 8;
    if (filas.length === 0) {
        const hayDatos = archivosSeccion().length > 0;
        const vacio = {
            proveedores: ['fa-file-invoice', 'No hay archivos planos de proveedores para mostrar', 'Use «Nuevo archivo plano» para crear el primero a partir de un cronograma'],
            nomina:      ['fa-users', 'No hay archivos de nómina para mostrar', 'Use «Nuevo archivo plano» con un cronograma que tenga una nómina programada'],
            inversiones: ['fa-hand-holding-dollar', 'No hay archivos de inversiones para mostrar', 'Aparecen aquí cuando el área Financiera envía las cuotas aprobadas a Tesorería'],
        }[seccion];
        tbody.innerHTML = `<tr><td colspan="${columnas}"><div class="empty-state">
            <i class="fas ${hayDatos ? 'fa-search' : vacio[0]}"></i>
            <p>${hayDatos ? 'Ningún archivo coincide con los filtros' : vacio[1]}</p>
            <span>${hayDatos ? 'Cambie la búsqueda o use «Limpiar»' : vacio[2]}</span>
        </div></td></tr>`;
        if (pag) pag.paginar([]);
        return;
    }
    const orden = ordenes[seccion];
    if (orden) filas = orden.ordenar(filas);
    const pagina = pag ? pag.paginar(filas) : filas;
    tbody.innerHTML = pagina.map(filaArchivo).join('');
}

// ============================================================
// 7. INICIALIZACIÓN GENERAL
// ============================================================
if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', initArchivoModule);
} else {
    initArchivoModule();
}

function initArchivoModule() {
    if (window.__archivoPlanoInit) return;
    window.__archivoPlanoInit = true;

    // Los modales los mueve a <body> el componente "modales" (erp_ui.js); en el HTML
    // los modales rápidos van después del que los abre, para quedar encima.
    // El calendario y el aviso se mueven aquí: así no los tapa el difuminado.
    ['dp-pop', 'toast'].forEach(id => {
        const el = document.getElementById(id);
        if (el && el.parentElement !== document.body) document.body.appendChild(el);
    });

    cargarCalendarioPagos();
    initSelectorFecha();

    document.getElementById('btn-add-archivo')?.addEventListener('click', openNewModal);
    // (01-dic) Qué se paga (selector) y paginador de proveedores
    document.getElementById('ap-origen-sel')?.addEventListener('change', e => elegirOrigenPago(e.target.value));
    // (01-dic) Panel «todas las cuotas»: abrir al hacer clic en las cuotas de un proveedor;
    // cerrar al hacer clic por fuera o con Esc
    document.getElementById('prov-cuentas-list')?.addEventListener('click', e => {
        const celda = e.target.closest('[data-ver-cuotas]');
        if (celda) abrirCuotasProveedor(celda.dataset.verCuotas, celda);
    });
    document.addEventListener('mousedown', e => {
        const pop = document.getElementById('ap-cuotas-pop');
        if (pop && !pop.hidden && !pop.contains(e.target) && !e.target.closest('[data-ver-cuotas]')) cerrarCuotasProveedor();
    });
    document.addEventListener('keydown', e => {
        const pop = document.getElementById('ap-cuotas-pop');
        if (e.key === 'Escape' && pop && !pop.hidden) { e.stopPropagation(); cerrarCuotasProveedor(); }
    }, true);
    // (01-dic) Paginador del detalle: pagos, inconsistencias o descargas según la pestaña
    document.getElementById('det-pag-slot')?.addEventListener('click', e => {
        const btn = e.target.closest('[data-det-pag]');
        if (!btn || btn.disabled) return;
        det.pagina[det.tab] = parseInt(btn.dataset.detPag, 10) || 1;
        if (det.tab === 'pagos') renderPagosDetalle();
        else if (det.tab === 'seguridad') renderInconsistenciasDetalle();
        else renderDescargasDetalle();
        renderPaginadorDetalle();
    });
    document.getElementById('ap-pag-slot')?.addEventListener('click', e => {
        const btn = e.target.closest('[data-ap-pag]');
        if (!btn || btn.disabled) return;
        apPagina = parseInt(btn.dataset.apPag, 10) || 1;
        paginarProveedores();
    });
    document.getElementById('archivo-search')?.addEventListener('input', applyFilters);
    document.getElementById('archivo-filtro-estado')?.addEventListener('change', applyFilters);
    document.getElementById('btn-clear-filters')?.addEventListener('click', clearFilters);

    // ---------- CLIC EN LA TABLA ----------
    // Clic (o Enter/espacio) en la fila = detalle; los botones de acciones hacen lo suyo.
    const archivoDe = tr => todosArchivos().find(x => String(x.id_archivo_plano) === tr.dataset.id);
    SECCIONES.forEach(sec => {
        const tb = document.getElementById(`tbody-${sec}`);
        tb?.addEventListener('click', e => {
            const fila = e.target.closest('tr[data-fila-abre]');
            if (!fila) return;
            const archivo = archivoDe(fila);
            if (!archivo) return;
            const btn = e.target.closest('button[data-action]');
            if (btn) {
                if (btn.dataset.action === 'descargar') descargarArchivoPlano(archivo.id_archivo_plano);
                if (btn.dataset.action === 'editar')    openEditModal(archivo);
                if (btn.dataset.action === 'devolver')  openDevolverModal(archivo);
                if (btn.dataset.action === 'seguridad') {
                    openDetailModal(archivo);                     // abre en "Pagos"...
                    activarPestanaDetalle(btn.dataset.pestana);   // ...y pasa a la pestaña de la alerta
                }
                return;
            }
            if (e.target.closest('.accion-bloqueada, button, a, input, select, textarea')) return;
            openDetailModal(archivo);
        });
        tb?.addEventListener('keydown', e => {
            if (e.key !== 'Enter' && e.key !== ' ') return;
            const fila = e.target.closest('tr[data-fila-abre]');
            if (!fila || e.target !== fila) return;
            e.preventDefault();
            const archivo = archivoDe(fila);
            if (archivo) openDetailModal(archivo);
        });
    });

    // ---------- BANNER DE ALERTAS: ir a la sección filtrada por "Con alertas" ----------
    document.getElementById('ap-banner-seguridad')?.addEventListener('click', e => {
        const btn = e.target.closest('[data-ir-alertas]');
        if (btn) verAlertasSeccion(btn.dataset.irAlertas);
    });

    // ---------- SECCIONES (pestañas Proveedores / Nómina / Inversiones) ----------
    document.querySelectorAll('#mod-archivo-plano .ap-tab').forEach(tab => {
        tab.addEventListener('click', () => cambiarSeccion(tab.dataset.tab));
    });
    cambiarSeccion(seccionGuardada(), false);   // también calcula los indicadores y pinta la lista
    const mod = document.getElementById('mod-archivo-plano');
    requestAnimationFrame(() => requestAnimationFrame(() => mod?.classList.add('is-listo')));

    // Esc cierra solo el detalle y la confirmación de devolver (de lectura).
    // Los formularios se cierran solo con la X o Cancelar.
    document.addEventListener('keydown', e => {
        if (e.key !== 'Escape' || selectorFechaAbierto()) return;
        const abierto = id => { const m = document.getElementById(id); return m && !m.classList.contains('hidden'); };
        if (abierto('modal-devolver-nomina')) closeDevolverModal();
        else if (abierto('modal-detail')) closeDetailModal();
    });

    document.getElementById('new-id-cronograma')?.addEventListener('change', onCronogramaChange);
    document.getElementById('new-cta-empresa')?.addEventListener('change', mostrarEmpresaCuenta);

    // ---------- MODALES RÁPIDOS: CUENTAS Y BANCO ----------
    initModalesRapidos();

    // Al corregir un campo se borra su mensaje de error
    ['new-archivo-form', 'edit-archivo-form', 'ctaemp-rapida-form', 'banco-rapido-form'].forEach(formId => {
        const form = document.getElementById(formId);
        const limpiar = e => {
            const err = e.target.closest('.form-field')?.querySelector('.field-error');
            if (err && err._evento !== e) ocultarFieldError(err, true);   // (11-dic) no el que acaba de mostrarse
        };
        form?.addEventListener('input', limpiar);
        form?.addEventListener('change', limpiar);
    });

    document.querySelectorAll('.btn-close-new-modal, .btn-cancel-new-modal')
        .forEach(btn => btn.addEventListener('click', closeNewModal));
    document.querySelectorAll('.btn-close-edit-modal, .btn-cancel-edit-modal')
        .forEach(btn => btn.addEventListener('click', closeEditModal));

    document.getElementById('close-devolver-modal')?.addEventListener('click', closeDevolverModal);
    document.getElementById('cancel-devolver-modal')?.addEventListener('click', closeDevolverModal);
    document.getElementById('devolver-btn-ok')?.addEventListener('click', confirmarDevolver);

    document.getElementById('close-detail-modal')?.addEventListener('click', closeDetailModal);
    document.getElementById('close-detail-btn')?.addEventListener('click', closeDetailModal);
    document.getElementById('detail-btn-download')?.addEventListener('click', () => descargarArchivoPlano(idArchivoDetalleActual));

    // Pestañas del detalle (clic, flechas del teclado y el botón "Ver en Seguridad")
    const modalDetalle = document.getElementById('modal-detail');
    modalDetalle?.addEventListener('click', e => {
        const destino = e.target.closest('[data-det-tab], [data-det-ir]');
        if (destino) activarPestanaDetalle(destino.dataset.detTab || destino.dataset.detIr);
    });
    modalDetalle?.querySelector('.det-tabs')?.addEventListener('keydown', e => {
        if (e.key !== 'ArrowLeft' && e.key !== 'ArrowRight') return;
        const tabs = Array.from(modalDetalle.querySelectorAll('.det-tab'));
        const i = tabs.indexOf(document.activeElement);
        if (i === -1) return;
        const sig = tabs[(i + (e.key === 'ArrowRight' ? 1 : tabs.length - 1)) % tabs.length];
        activarPestanaDetalle(sig.dataset.detTab);
        sig.focus();
        e.preventDefault();
    });
    document.getElementById('foto-btn-ok')?.addEventListener('click', cerrarFotoDescarga);

    // Los modales NO se cierran al hacer clic por fuera: así no se pierde lo
    // escrito por un clic accidental. Se cierran con la X, "Cancelar" o "Cerrar".

    // ---------- SUBMIT: NUEVO ARCHIVO PLANO ----------
    document.getElementById('new-btn-save')?.addEventListener('click', async function() {
        const btn = this;
        if (btn.disabled) return; // evita doble envío por doble clic
        btn.disabled = true;
        clearAllFieldErrors('new');

        try {
            buildCtasProveedorPayload();
        } catch (e) {
            // No aborta: el servidor usa la primera cuenta activa y NIT
            console.error('[archivo_plano] No se pudo armar la selección de cuentas:', e);
        }

        try {
            const result = await enviarPost(new FormData(document.getElementById('new-archivo-form')), 'btn_nuevo');
            if (result.success) {
                // Al recargar, abrir la sección del archivo creado (proveedores o nómina)
                try { sessionStorage.setItem('archivo_plano_seccion', result.tipo_archivo === 'NOMINA' ? 'nomina' : 'proveedores'); } catch (e) { /* sin almacenamiento */ }
                showToast(result.message, 'success');
                closeNewModal();
                setTimeout(() => location.reload(), 800);
            } else if (result.errors && Object.keys(result.errors).length > 0) {
                Object.entries(result.errors).forEach(([spanId, mensaje]) => showFieldError(spanId, mensaje));
            } else {
                showToast(result.message || 'Error al crear el archivo', 'error');
            }
        } catch (err) {
            showToast('Error de conexión', 'error');
        } finally {
            btn.disabled = false;
        }
    });

    // ---------- SUBMIT: EDITAR ARCHIVO PLANO ----------
    document.getElementById('edit-btn-save')?.addEventListener('click', async function() {
        clearAllFieldErrors('edit');
        try {
            const result = await enviarPost(new FormData(document.getElementById('edit-archivo-form')), 'btn_editar');
            if (result.success) {
                showToast(result.message, 'success');
                closeEditModal();
                location.reload();
            } else if (result.errors && Object.keys(result.errors).length > 0) {
                Object.entries(result.errors).forEach(([spanId, mensaje]) => showFieldError(spanId, mensaje));
            } else {
                showToast(result.message || 'Error al actualizar', 'error');
            }
        } catch (err) {
            showToast('Error de conexión', 'error');
        }
    });
}

})();
