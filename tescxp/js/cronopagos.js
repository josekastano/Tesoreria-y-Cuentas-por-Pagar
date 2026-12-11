'use strict';

// ============================================================
// 1. HELPERS GENERALES
// ============================================================
// (09-dic) Estado de las notas crédito (sección 9): arriba para que exista desde el inicio
const ncSeleccion = {};   // cuotas con notas elegidas a mano: 'idf:idc' -> [{id_devolucion, id_conformidad, valor}]
let   ncModal       = null;   // (10-dic) ventana «Notas crédito de la cuota» abierta (borrador)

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

// ============================================================
// 1.1 FECHAS DE PAGO PERMITIDAS (Parámetros + Festivos)
// ------------------------------------------------------------
// diasPagoPermitidos y festivosMap los inyecta cronopagos.php.
// Numeración de días: 1 = lunes ... 7 = domingo (ISO), igual que
// fec_diapago1..3 en tab_pmtros_tescxp.
// Esta validación es solo de ayuda al usuario: el servidor (PHP)
// y el trigger trg_validar_fecha_cronograma validan de nuevo.
// ============================================================
const NOMBRES_DIA_ISO = { 1: 'lunes', 2: 'martes', 3: 'miércoles', 4: 'jueves', 5: 'viernes', 6: 'sábado', 7: 'domingo' };

// Fecha local en 'YYYY-MM-DD' (toISOString usa UTC y en la noche
// de Colombia ya devolvería el día siguiente)
function isoLocal(fecha) {
    return `${fecha.getFullYear()}-${String(fecha.getMonth() + 1).padStart(2, '0')}-${String(fecha.getDate()).padStart(2, '0')}`;
}

function hoyLocal() { return isoLocal(new Date()); }

function diaIso(fechaStr) {
    const [y, m, d] = fechaStr.split('-').map(Number);
    const js = new Date(y, m - 1, d).getDay(); // 0 = domingo
    return js === 0 ? 7 : js;
}

function getDiasPago() {
    return (typeof diasPagoPermitidos !== 'undefined' && Array.isArray(diasPagoPermitidos))
        ? diasPagoPermitidos.map(Number)
        : [];
}

function getFestivos() {
    return (typeof festivosMap !== 'undefined' && festivosMap) ? festivosMap : {};
}

// Devuelve null si la fecha es válida, o el mensaje de error
function validarFechaPago(fechaStr) {
    if (!fechaStr) return 'La fecha de programación es obligatoria.';

    const dias = getDiasPago();
    if (dias.length === 0) return 'No hay días de pago configurados en Parámetros de Tesorería.';

    const dia = diaIso(fechaStr);
    if (!dias.includes(dia)) {
        const permitidos = dias.slice().sort((a, b) => a - b).map(d => NOMBRES_DIA_ISO[d]).join(', ');
        return `El ${NOMBRES_DIA_ISO[dia]} no es día de pago. Días permitidos: ${permitidos}.`;
    }

    const festivo = getFestivos()[fechaStr];
    if (festivo) return `La fecha es festivo (${festivo}). Elija otro día de pago.`;

    return null;
}

// Clasifica un día para pintarlo en los calendarios:
//   'festivo' → festivo activo (bloqueado, color propio)
//   'pasado'  → anterior a hoy (bloqueado)
//   'no-pago' → no es uno de los días de pago de Parámetros (bloqueado)
//   'pago'    → día de pago disponible
function clasificarDia(iso) {
    const festivo = getFestivos()[iso];
    if (festivo)                               return { tipo: 'festivo', titulo: `Festivo: ${festivo}` };
    if (iso < hoyLocal())                      return { tipo: 'pasado',  titulo: 'Fecha pasada' };
    if (!getDiasPago().includes(diaIso(iso)))  return { tipo: 'no-pago', titulo: 'No es día de pago' };
    return { tipo: 'pago', titulo: 'Día de pago disponible' };
}

// Muestra en el botón del campo la fecha elegida (o el texto vacío)
function pintarCampoFecha(hiddenId) {
    const btn   = document.getElementById(`${hiddenId}-btn`);
    const texto = btn?.querySelector('.fecha-pago-texto');
    if (!texto) return;
    const fecha = val(hiddenId);
    if (fecha) {
        const dia = NOMBRES_DIA_ISO[diaIso(fecha)];
        texto.textContent = `${dia.charAt(0).toUpperCase()}${dia.slice(1)}, ${formatDate(fecha)}`;
        texto.classList.remove('vacio');
    } else {
        texto.textContent = 'Seleccione una fecha';
        texto.classList.add('vacio');
    }
    btn.classList.remove('fecha-invalida');
}

// Revisa la fecha elegida (respaldo antes de guardar; el calendario ya
// no deja elegir días bloqueados). Devuelve true si es válida.
function revisarFechaInput(inputId, errId, fechaOriginal = null) {
    const fecha = val(inputId);

    // En edición, si la fecha no cambió no se revalida (igual que el servidor)
    let error = null;
    if (fecha === '') {
        error = 'La fecha de programación es obligatoria.';
    } else if (fecha !== fechaOriginal) {
        error = fecha < hoyLocal()
            ? 'La fecha de programación no puede ser anterior a hoy.'
            : validarFechaPago(fecha);
    }

    document.getElementById(`${inputId}-btn`)?.classList.toggle('fecha-invalida', !!error);
    if (error) showFieldError(errId, error, 6000);
    return !error;
}

// ============================================================
// 1.2 CALENDARIO PARA ELEGIR LA FECHA DE PAGO
// ------------------------------------------------------------
// Reemplaza al <input type="date"> (que no permite bloquear días
// sueltos). Solo se pueden hacer clic en los días de pago; los
// festivos se ven en rojo y los demás días quedan deshabilitados.
// La fecha elegida se guarda en un <input type="hidden"> con el
// mismo id y name que antes, así que el resto del código no cambia.
// ============================================================
const selectorFecha = {
    hiddenId: null,   // input hidden que recibe la fecha
    original: null,   // fecha original (edición): se deja visible aunque ya no sea válida
    anio: 0,
    mes: 0,           // 0-11
};

function abrirSelectorFecha(hiddenId, original = null) {
    const pop = document.getElementById('dp-pop');
    if (!pop) return;

    selectorFecha.hiddenId = hiddenId;
    selectorFecha.original = original;

    // Se abre en el mes de la fecha elegida, o en el mes actual
    const base = val(hiddenId) || hoyLocal();
    const [y, m] = base.split('-').map(Number);
    selectorFecha.anio = y;
    selectorFecha.mes  = m - 1;

    pop.classList.remove('hidden');
    renderSelectorFecha();
    posicionarSelectorFecha();
}

function cerrarSelectorFecha() {
    document.getElementById('dp-pop')?.classList.add('hidden');
    selectorFecha.hiddenId = null;
}

function selectorFechaAbierto() {
    return !document.getElementById('dp-pop')?.classList.contains('hidden');
}

// El calendario es position:fixed para que no lo recorte el scroll del modal
function posicionarSelectorFecha() {
    const pop = document.getElementById('dp-pop');
    const btn = document.getElementById(`${selectorFecha.hiddenId}-btn`);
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

// No se navega a meses anteriores al actual (salvo el de la fecha original)
function mesMinimoSelector() {
    const hoy = hoyLocal();
    const ref = (selectorFecha.original && selectorFecha.original < hoy) ? selectorFecha.original : hoy;
    const [y, m] = ref.split('-').map(Number);
    return y * 12 + (m - 1);
}

function renderSelectorFecha() {
    const { anio, mes, hiddenId, original } = selectorFecha;
    const grid = document.getElementById('dp-grid');
    if (!grid) return;

    setText('dp-titulo', `${MESES[mes]} ${anio}`);
    setText('dp-festivo-info', '');

    const prev = document.getElementById('dp-prev');
    if (prev) prev.disabled = (anio * 12 + mes) <= mesMinimoSelector();

    const seleccion = val(hiddenId);
    const hoy       = hoyLocal();
    const primerDia = new Date(anio, mes, 1).getDay(); // 0 = domingo
    const diasMes   = new Date(anio, mes + 1, 0).getDate();

    let html = '';
    for (let i = 0; i < primerDia; i++) html += '<span class="dp-dia vacio"></span>';

    for (let d = 1; d <= diasMes; d++) {
        const iso = fechaISO(anio, mes, d);
        const { tipo, titulo } = clasificarDia(iso);
        // La fecha original de un cronograma en edición siempre se puede re-elegir
        const habilitado = tipo === 'pago' || iso === original;

        const clases = ['dp-dia', tipo];
        if (iso === hoy)       clases.push('hoy');
        if (iso === seleccion) clases.push('sel');

        html += `<button type="button" class="${clases.join(' ')}" data-fecha="${iso}"
                    title="${escapeHtml(titulo)}" ${habilitado ? '' : 'disabled'}>${d}</button>`;
    }
    grid.innerHTML = html;

    grid.querySelectorAll('.dp-dia:not(.vacio)').forEach(btn => {
        // Al pasar sobre un festivo se muestra su nombre
        btn.addEventListener('mouseenter', () => {
            setText('dp-festivo-info', btn.classList.contains('festivo') ? btn.title : '');
        });
        if (!btn.disabled) {
            btn.addEventListener('click', () => elegirFechaSelector(btn.dataset.fecha));
        }
    });
}

function elegirFechaSelector(iso) {
    const hiddenId = selectorFecha.hiddenId;
    if (!hiddenId) return;
    setVal(hiddenId, iso);
    pintarCampoFecha(hiddenId);
    cerrarSelectorFecha();
    // Un input hidden no dispara 'change' solo: se dispara a mano
    document.getElementById(hiddenId)?.dispatchEvent(new Event('change', { bubbles: true }));
}

function moverMesSelector(delta) {
    let total = selectorFecha.anio * 12 + selectorFecha.mes + delta;
    total = Math.max(total, mesMinimoSelector());
    selectorFecha.anio = Math.floor(total / 12);
    selectorFecha.mes  = total % 12;
    renderSelectorFecha();
    posicionarSelectorFecha();
}

function initSelectorFecha() {
    document.querySelectorAll('.fecha-pago-trigger').forEach(btn => {
        btn.addEventListener('click', e => {
            e.stopPropagation();
            const hiddenId = btn.dataset.target;
            if (selectorFechaAbierto() && selectorFecha.hiddenId === hiddenId) {
                cerrarSelectorFecha();
                return;
            }
            const original = hiddenId === 'edit-fec-prog' ? val('edit-fec-original') : null;
            abrirSelectorFecha(hiddenId, original);
        });
    });

    document.getElementById('dp-prev')?.addEventListener('click', () => moverMesSelector(-1));
    document.getElementById('dp-next')?.addEventListener('click', () => moverMesSelector(1));

    // Cerrar al hacer clic por fuera o con Escape
    document.addEventListener('mousedown', e => {
        if (!selectorFechaAbierto()) return;
        if (e.target.closest('#dp-pop') || e.target.closest('.fecha-pago-trigger')) return;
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
// 2. VISTA: TOGGLE TABLA / CALENDARIO
// ============================================================
function switchView(view) {
    document.querySelectorAll('.view-toggle').forEach(btn => {
        btn.classList.toggle('active', btn.dataset.view === view);
        btn.setAttribute('aria-pressed', btn.dataset.view === view ? 'true' : 'false');
    });
    document.getElementById('view-tabla')?.classList.toggle('active', view === 'tabla');
    document.getElementById('view-calendario')?.classList.toggle('active', view === 'calendario');

    // La barra de búsqueda y filtros solo aplica a la tabla
    document.getElementById('mod-cronograma')?.classList.toggle('vista-calendario', view === 'calendario');

    // Lista fija (componente "lista_fija"): solo en la vista Tabla. En el calendario
    // no hay lista ([data-lista]) y la página se desplaza normal.
    const tabla = document.getElementById('view-tabla');
    if (view === 'calendario') {
        tabla?.removeAttribute('data-lista');
        renderCalendar();
    } else {
        tabla?.setAttribute('data-lista', '');
    }
    if (window.ErpListaFija) ErpListaFija.ajustar();
}

// ============================================================
// 2.1 CALENDARIO DE CRONOGRAMAS
// ============================================================
let calCurrentYear   = new Date().getFullYear();
let calCurrentMonth  = new Date().getMonth(); // 0-11
let calSelectedDate  = hoyLocal();
let calPrimerRender  = true;

const MESES = ['Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio', 'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre'];
const MESES_CORTO = ['Ene', 'Feb', 'Mar', 'Abr', 'May', 'Jun', 'Jul', 'Ago', 'Sep', 'Oct', 'Nov', 'Dic'];
const DIAS_SEMANA = ['Domingo', 'Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes', 'Sábado'];

function getCronogramasPorFecha() {
    const mapa = {};
    (cronogramasData || []).forEach(c => {
        const fecha = c.fec_programacion; // 'YYYY-MM-DD'
        if (!fecha) return;
        if (!mapa[fecha]) mapa[fecha] = [];
        mapa[fecha].push(c);
    });
    return mapa;
}

function estaPagado(crono) {
    return crono.ind_estado === 't' || crono.ind_estado === true;
}

function fechaISO(anio, mes, dia) {
    return `${anio}-${String(mes + 1).padStart(2, '0')}-${String(dia).padStart(2, '0')}`;
}

// ---- Panel izquierdo: el día seleccionado y sus cronogramas ----
function renderSidePanel() {
    const [anio, mes, dia] = calSelectedDate.split('-').map(Number);
    const fecha = new Date(anio, mes - 1, dia);

    setText('cal-sel-day', String(dia).padStart(2, '0'));
    setText('cal-sel-weekday', DIAS_SEMANA[fecha.getDay()]);
    setText('cal-sel-month', `${MESES[mes - 1]} ${anio}`);

    const cronosDia = getCronogramasPorFecha()[calSelectedDate] || [];
    const lista = document.getElementById('cal-side-list');
    const btn = document.getElementById('cal-side-detail');
    if (!lista) return;

    // Si el día es festivo se avisa arriba de la lista
    const festivo = getFestivos()[calSelectedDate];
    const avisoFestivo = festivo
        ? `<li class="cal-side-festivo"><i class="fas fa-flag"></i> Festivo: ${escapeHtml(festivo)}</li>`
        : '';

    if (cronosDia.length === 0) {
        lista.innerHTML = avisoFestivo + '<li class="cal-side-vacio">No hay pagos programados este día.</li>';
        if (btn) {
            btn.disabled = true;
            const span = btn.querySelector('span');
            if (span) span.textContent = 'Ver detalle del día';
        }
        return;
    }

    // Máximo 3 cronogramas en el panel; el resto se resume en una línea
    // informativa "+N más". El único botón que abre el modal del día es el
    // de abajo, que indica cuántos cronogramas hay cuando no caben todos.
    const MAX_VISIBLES = 3;
    const visibles = cronosDia.slice(0, MAX_VISIBLES);
    const resto = cronosDia.length - visibles.length;

    lista.innerHTML = avisoFestivo + visibles.map(c => {
        const pagado = estaPagado(c);
        return `
            <li class="cal-side-item ${pagado ? 'pagado' : ''}">
                <i></i>
                <span>
                    <span class="cal-side-item-desc">${escapeHtml(c.nom_cronograma)}</span>
                    <span class="cal-side-item-meta">${formatCurrency(c.total_a_pagar)} · ${pagado ? 'Pagado' : 'Pendiente'}${Number(c.cant_rechazadas || 0) > 0 ? ` · ${c.cant_rechazadas} rechazada${Number(c.cant_rechazadas) !== 1 ? 's' : ''}` : ''}</span>
                </span>
            </li>`;
    }).join('') + (resto > 0
        ? `<li class="cal-side-more">+${resto} cronograma${resto !== 1 ? 's' : ''} más</li>`
        : '');

    const btnTexto = btn?.querySelector('span');
    if (btnTexto) {
        btnTexto.textContent = resto > 0
            ? `Ver los ${cronosDia.length} cronogramas`
            : 'Ver detalle del día';
    }

    if (btn) btn.disabled = false;
}

// ---- Tira de meses del año en curso ----
function renderMonthStrip() {
    const strip = document.getElementById('cal-months');
    if (!strip) return;

    strip.innerHTML = MESES_CORTO.map((m, i) => `
        <button type="button" class="cal-month ${i === calCurrentMonth ? 'active' : ''}" data-mes="${i}">${m}</button>
    `).join('');

    strip.querySelectorAll('.cal-month').forEach(btn => {
        btn.addEventListener('click', () => {
            calCurrentMonth = Number(btn.dataset.mes);
            renderCalendar();
        });
    });
}

// Al cambiar de mes se selecciona su primer día con pagos programados, para
// que el panel izquierdo no quede vacío; si no hay ninguno, cae en el día 1.
function seleccionarDiaDelMes() {
    const cronosPorFecha = getCronogramasPorFecha();
    const prefijo = `${calCurrentYear}-${String(calCurrentMonth + 1).padStart(2, '0')}`;

    const tieneP    = (cronosPorFecha[calSelectedDate] || []).length > 0;
    const mismoMes  = calSelectedDate.startsWith(prefijo);

    // Se respeta la selección del usuario; solo se reubica al cambiar de mes
    // o en la primera carga, si el día de hoy no tiene nada programado.
    if (mismoMes && (tieneP || !calPrimerRender)) {
        calPrimerRender = false;
        return;
    }
    calPrimerRender = false;

    const conPagos = Object.keys(cronosPorFecha)
        .filter(f => f.startsWith(prefijo))
        .sort();

    calSelectedDate = conPagos[0] || `${prefijo}-01`;
}

function renderCalendar() {
    const grid = document.getElementById('calendar-grid');
    if (!grid) return;

    seleccionarDiaDelMes();

    setText('cal-year-label', calCurrentYear);
    renderMonthStrip();

    const cronosPorFecha = getCronogramasPorFecha();
    const primerDiaSemana = new Date(calCurrentYear, calCurrentMonth, 1).getDay(); // 0=Dom
    const diasEnMes = new Date(calCurrentYear, calCurrentMonth + 1, 0).getDate();
    const diasMesPrevio = new Date(calCurrentYear, calCurrentMonth, 0).getDate();
    const hoyStr = hoyLocal();

    // La rejilla siempre muestra seis semanas completas: los días del mes
    // vecino se dibujan atenuados en vez de dejar huecos.
    const celdas = [];

    for (let i = primerDiaSemana; i > 0; i--) {
        celdas.push({ dia: diasMesPrevio - i + 1, otroMes: true, fecha: null });
    }
    for (let dia = 1; dia <= diasEnMes; dia++) {
        celdas.push({ dia, otroMes: false, fecha: fechaISO(calCurrentYear, calCurrentMonth, dia) });
    }
    let siguiente = 1;
    while (celdas.length % 7 !== 0 || celdas.length < 42) {
        celdas.push({ dia: siguiente++, otroMes: true, fecha: null });
        if (celdas.length >= 42) break;
    }

    grid.innerHTML = celdas.map(celda => {
        if (celda.otroMes) {
            return `<div class="cal-day otro-mes"><span class="cal-day-num">${String(celda.dia).padStart(2, '0')}</span></div>`;
        }

        const cronosDia = cronosPorFecha[celda.fecha] || [];
        const clases = ['cal-day'];
        let dotHtml = '';
        let titulo = '';

        // Festivos en rojo; los días que no son de pago, atenuados
        const festivo = getFestivos()[celda.fecha];
        if (festivo) {
            clases.push('festivo');
            titulo = `Festivo: ${festivo}`;
        } else if (!getDiasPago().includes(diaIso(celda.fecha))) {
            clases.push('no-pago');
        }

        if (cronosDia.length > 0) {
            clases.push('has-crono');
            const hayPendientes = cronosDia.some(c => !estaPagado(c));
            dotHtml = `<span class="cal-day-dot ${hayPendientes ? 'pendiente' : 'pagado'}"></span>`;
        }
        if (celda.fecha === hoyStr) clases.push('hoy');
        if (celda.fecha === calSelectedDate) clases.push('sel');

        return `
            <div class="${clases.join(' ')}" data-fecha="${celda.fecha}"${titulo ? ` title="${escapeHtml(titulo)}"` : ''}>
                <span class="cal-day-num">${String(celda.dia).padStart(2, '0')}</span>
                ${dotHtml}
            </div>`;
    }).join('');

    // Un clic selecciona el día: el detalle se muestra en el panel izquierdo
    // (también los festivos, para ver su nombre en el panel)
    grid.querySelectorAll('.cal-day.has-crono, .cal-day.festivo').forEach(dayEl => {
        dayEl.addEventListener('click', () => {
            calSelectedDate = dayEl.dataset.fecha;
            renderCalendar();
            renderSidePanel();
        });
    });

    renderSidePanel();
}

function changeYear(delta) {
    calCurrentYear += delta;
    renderCalendar();
}

// ============================================================
// 2.2 MODAL: CRONOGRAMAS DE UN DÍA
// ============================================================
function openDayModal(fechaStr) {
    const cronosPorFecha = getCronogramasPorFecha();
    const cronosDia = cronosPorFecha[fechaStr] || [];

    setText('day-modal-title', 'Cronogramas del día');
    setText('day-modal-subtitle', formatDate(fechaStr));

    const list = document.getElementById('day-modal-list');
    if (!list) return;

    if (cronosDia.length === 0) {
        list.innerHTML = '<p class="tcx-lista-msg">No hay cronogramas programados este día.</p>';
    } else {
        list.innerHTML = cronosDia.map(c => {
            const pagado = estaPagado(c);
            const rech   = Number(c.cant_rechazadas || 0);
            const badge = pagado
                ? '<span class="badge ok">Pagado</span>'
                : '<span class="badge warn">Pendiente</span>';
            return `
                <div class="day-crono-row" data-id="${c.id_cronograma}">
                    <div class="day-crono-info">
                        <span class="day-crono-nombre">${escapeHtml(c.nom_cronograma)}</span>
                        <span class="day-crono-total">${formatCurrency(c.total_a_pagar)}${rech > 0 ? ` · <b class="tcx-rechazo">${rech} rechazada${rech !== 1 ? 's' : ''}</b>` : ''}</span>
                    </div>
                    ${badge}
                    <i class="fas fa-chevron-right day-crono-ir" aria-hidden="true"></i>
                </div>
            `;
        }).join('');

        list.querySelectorAll('.day-crono-row').forEach(row => {
            row.addEventListener('click', () => {
                const crono = cronosDia.find(c => String(c.id_cronograma) === row.dataset.id);
                if (crono) {
                    closeDayModal();
                    openDetailModal(crono);
                }
            });
        });
    }

    show('modal-day');
}

function closeDayModal() {
    hide('modal-day');
}

// ============================================================
// 3. SELECCIÓN DE CUOTAS (checkboxes + total en vivo)
// ============================================================
function updateSeleccionCuotas() {
    const checkboxes = document.querySelectorAll('.cuota-checkbox:checked');
    const nominas    = document.querySelectorAll('.nomina-checkbox:checked');   // (cxp-nomina 30-nov)
    const claves = Array.from(checkboxes).map(cb => cb.value);
    const total  = [...checkboxes, ...nominas].reduce((sum, cb) => sum + parseFloat(cb.dataset.valor || '0'), 0);

    setVal('hid-cuotas-seleccionadas', claves.join(','));
    setVal('hid-nominas-seleccionadas', Array.from(nominas).map(cb => cb.value).join(','));
    // (09-dic) Notas crédito del proveedor: el total es lo que sale del banco
    const { totalNc } = ncPintarNuevo();
    setText('crono-total-seleccionado', formatCurrency(total - totalNc));
    const ncTxt = document.getElementById('crono-total-nc');
    if (ncTxt) { ncTxt.hidden = totalNc <= 0; ncTxt.textContent = totalNc > 0 ? `Notas crédito −${formatCurrency(totalNc)}` : ''; }

    // (01-dic) Contadores de las pestañas y casilla «todas» del encabezado
    setText('picker-cnt-cuotas', `${checkboxes.length} de ${document.querySelectorAll('.cuota-checkbox').length}`);
    setText('picker-cnt-nominas', `${nominas.length} de ${document.querySelectorAll('.nomina-checkbox').length}`);
    ['cuotas', 'nominas'].forEach(pintarCasillaTodas);
}

// ============================================================
// 3.1 MARCAR CUOTAS QUE VENCEN ANTES DE LA FECHA PROGRAMADA
// ------------------------------------------------------------
// - Todas las cuotas siempre están visibles y se pueden seleccionar.
// - Cada vez que cambia la fecha se reevalúan: las que vencen ANTES de
//   la fecha programada muestran la alerta roja "Vence antes de la fecha
//   programada"; las demás la ocultan.
// - Al guardar, si hay cuotas seleccionadas en ese estado, se pide
//   confirmación listando cuáles son (ver confirmarCuotasVencidas).
// ============================================================
function venceAntesDeFecha(cb, fecha) {
    return fecha !== '' && (cb.dataset.vence || '') !== '' && cb.dataset.vence < fecha;
}

function marcarCuotasPorFecha() {
    const fecha = val('new-fec-prog');
    let venceAntes = 0;

    document.querySelectorAll('.cuota-checkbox').forEach(cb => {
        const antes = venceAntesDeFecha(cb, fecha);
        cb.closest('.cuota-picker-row')?.classList.toggle('vence-antes', antes);
        if (antes) venceAntes++;
    });

    // (01-dic) El aviso ahora es el filtro «Vencen antes del pago (N)»
    setText('picker-cnt-vence', venceAntes);
    const chip = document.querySelector('.picker-chip[data-filtro="vence-antes"]');
    if (chip) {
        chip.disabled = !fecha;
        chip.classList.toggle('hay', venceAntes > 0);
        chip.title = !fecha
            ? 'Elija primero la fecha de programación'
            : (venceAntes
                ? `${venceAntes} cuota(s) vencen antes del ${formatDate(fecha)}. Puede incluirlas, pero se le pedirá confirmación al guardar.`
                : `Ninguna cuota vence antes del ${formatDate(fecha)}.`);
    }
    if (!fecha && picker.cuotas.filtro === 'vence-antes') cambiarFiltroPicker('cuotas', 'todas');
    else renderPicker('cuotas');
}

// Cuotas seleccionadas que vencen antes de la fecha programada
function getCuotasSeleccionadasVencidas() {
    const fecha = val('new-fec-prog');
    return Array.from(document.querySelectorAll('.cuota-checkbox:checked'))
        .filter(cb => venceAntesDeFecha(cb, fecha))
        .map(cb => {
            const [idFactura, idCuota] = cb.value.split(':');
            const proveedor = (cb.closest('.cuota-picker-row')
                ?.querySelector('.cuota-picker-prov')?.textContent || '')
                .split(' — ')[0].trim();
            return { idFactura, idCuota, proveedor, vence: cb.dataset.vence, valor: cb.dataset.valor };
        });
}

// ============================================================
// 3.0 (01-dic) PAGINADOR DE LAS VENTANAS
// Igual al de Cuentas por pagar (estilos comunes en tcx_modales.css):
// con más de 7 páginas siempre muestra 7 espacios y el texto reserva el
// ancho de su versión más larga, así las flechas y los números no se mueven.
// ============================================================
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

// ============================================================
// 3.0.1 (01-dic) NUEVO CRONOGRAMA: PESTAÑAS, FILTROS Y PAGINACIÓN
// ------------------------------------------------------------
// Todas las filas (con su casilla) siguen en la página; aquí solo se
// ocultan las que no van en la página o no coinciden con el filtro. Así la
// selección se conserva al cambiar de página o de filtro, y lo que se envía
// al servidor (hid-cuotas-seleccionadas / hid-nominas-seleccionadas) no cambia.
// ============================================================
const PICKER_POR_PAGINA = 5;
const picker = {
    activo:  'cuotas',
    cuotas:  { pagina: 1, filtro: 'todas', q: '' },
    nominas: { pagina: 1, filtro: 'todas', q: '' },
};
const PICKER_NOMBRE = { cuotas: 'cuotas', nominas: 'nóminas' };

const normPicker = t => String(t ?? '').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').trim();

function listaPicker(nombre) {
    return document.querySelector(`.cuota-picker-list[data-picker="${nombre}"]`);
}

// Filas (sin el encabezado) que coinciden con la búsqueda y el filtro
function filasFiltradas(nombre) {
    const lista = listaPicker(nombre);
    if (!lista) return [];
    const st = picker[nombre];
    const q  = normPicker(st.q);
    return [...lista.querySelectorAll('label.cuota-picker-row')].filter(row => {
        if (q && !normPicker(row.dataset.buscar).includes(q)) return false;
        const cb = row.querySelector('input[type="checkbox"]');
        switch (st.filtro) {
            case 'seleccionadas': return cb?.checked;
            case 'vence-antes':   return row.classList.contains('vence-antes');
            case 'rechazadas':    return row.dataset.rechazada === '1';
            case 'reenvios':      return row.dataset.reenvio === '1';
            default:              return true;
        }
    });
}

function renderPicker(nombre) {
    const lista = listaPicker(nombre);
    if (!lista) return;
    const st      = picker[nombre];
    const todas   = [...lista.querySelectorAll('label.cuota-picker-row')];
    const visibles = filasFiltradas(nombre);
    const paginas = Math.max(1, Math.ceil(visibles.length / PICKER_POR_PAGINA));
    st.pagina     = Math.min(Math.max(1, st.pagina), paginas);
    const ini     = (st.pagina - 1) * PICKER_POR_PAGINA;
    const pagina  = visibles.slice(ini, ini + PICKER_POR_PAGINA);

    todas.forEach(row => { row.hidden = !pagina.includes(row); });

    // Filas vacías hasta 5 (la lista no cambia de alto) y mensaje si no hay resultados
    lista.querySelectorAll('.picker-relleno, .picker-vacio').forEach(el => el.remove());
    if (todas.length) {
        if (!visibles.length) {
            lista.insertAdjacentHTML('beforeend', '<p class="picker-vacio">Ninguna coincide con la búsqueda o el filtro.</p>');
        } else {
            lista.insertAdjacentHTML('beforeend',
                '<div class="cuota-picker-row picker-relleno" aria-hidden="true"></div>'.repeat(PICKER_POR_PAGINA - pagina.length));
        }
    }

    pintarCasillaTodas(nombre);
    if (picker.activo === nombre) {
        const slot = document.getElementById('picker-pag-slot');
        if (slot) slot.innerHTML = htmlPaginadorModal({
            actual: st.pagina, paginas, ini, cantidad: pagina.length, total: visibles.length,
            nombre: PICKER_NOMBRE[nombre], attr: 'data-picker-pag', aria: `Páginas de ${PICKER_NOMBRE[nombre]}`,
        });
    }
}

// Casilla del encabezado: marcada si todas las filtradas lo están; a medias si solo algunas
function pintarCasillaTodas(nombre) {
    const casilla = document.querySelector(`.picker-todas[data-picker="${nombre}"]`);
    if (!casilla) return;
    const cbs = filasFiltradas(nombre).map(r => r.querySelector('input[type="checkbox"]'));
    const marcadas = cbs.filter(cb => cb.checked).length;
    casilla.checked       = cbs.length > 0 && marcadas === cbs.length;
    casilla.indeterminate = marcadas > 0 && marcadas < cbs.length;
    casilla.disabled      = cbs.length === 0;
}

function seleccionarTodasPicker(nombre, marcar) {
    filasFiltradas(nombre).forEach(row => {
        const cb = row.querySelector('input[type="checkbox"]');
        if (cb) cb.checked = marcar;
    });
    updateSeleccionCuotas();
    renderPicker(nombre);
}

function cambiarFiltroPicker(nombre, filtro) {
    picker[nombre].filtro = filtro;
    picker[nombre].pagina = 1;
    document.querySelectorAll(`.picker-chip[data-picker="${nombre}"]`).forEach(b =>
        b.classList.toggle('activa', b.dataset.filtro === filtro));
    renderPicker(nombre);
}

function cambiarPestanaPicker(nombre) {
    picker.activo = nombre;
    document.querySelectorAll('.picker-tab').forEach(t => {
        const activa = t.dataset.picker === nombre;
        t.classList.toggle('activa', activa);
        t.setAttribute('aria-selected', activa ? 'true' : 'false');
    });
    document.querySelectorAll('.picker-panel').forEach(p => { p.hidden = p.dataset.picker !== nombre; });
    renderPicker(nombre);
}

function reiniciarPicker() {
    ['cuotas', 'nominas'].forEach(nombre => {
        picker[nombre].pagina = 1;
        picker[nombre].q = '';
        const input = document.querySelector(`.picker-buscar-input[data-picker="${nombre}"]`);
        if (input) input.value = '';
        cambiarFiltroPicker(nombre, 'todas');
    });
    cambiarPestanaPicker('cuotas');
}

function initPicker() {
    document.querySelectorAll('.picker-tab').forEach(t =>
        t.addEventListener('click', () => cambiarPestanaPicker(t.dataset.picker)));
    document.querySelectorAll('.picker-chip').forEach(b =>
        b.addEventListener('click', () => { if (!b.disabled) cambiarFiltroPicker(b.dataset.picker, b.dataset.filtro); }));
    document.querySelectorAll('.picker-buscar-input').forEach(input =>
        input.addEventListener('input', () => {
            picker[input.dataset.picker].q = input.value;
            picker[input.dataset.picker].pagina = 1;
            renderPicker(input.dataset.picker);
        }));
    document.querySelectorAll('.picker-todas').forEach(c =>
        c.addEventListener('change', () => seleccionarTodasPicker(c.dataset.picker, c.checked)));
    document.getElementById('picker-pag-slot')?.addEventListener('click', e => {
        const btn = e.target.closest('[data-picker-pag]');
        if (!btn || btn.disabled) return;
        picker[picker.activo].pagina = parseInt(btn.dataset.pickerPag, 10) || 1;
        renderPicker(picker.activo);
    });
}

// ============================================================
// 3.2 MODAL: CONFIRMAR CUOTAS QUE VENCEN ANTES DE LA FECHA
// (01-dic) Lista de alto fijo, 4 por página, con el mismo paginador
// ============================================================
const VENCIDAS_POR_PAGINA = 4;
let vencidasActual = [];
let vencidasPagina = 1;

function renderVencidas() {
    const lista = document.getElementById('confirm-vencidas-list');
    if (!lista) return;
    const total   = vencidasActual.length;
    const paginas = Math.max(1, Math.ceil(total / VENCIDAS_POR_PAGINA));
    vencidasPagina = Math.min(Math.max(1, vencidasPagina), paginas);
    const ini    = (vencidasPagina - 1) * VENCIDAS_POR_PAGINA;
    const pagina = vencidasActual.slice(ini, ini + VENCIDAS_POR_PAGINA);

    lista.innerHTML = pagina.map(v => `
        <li>
            <span class="cv-principal">
                <strong>Factura #${escapeHtml(v.idFactura)} · Cuota ${escapeHtml(v.idCuota)}</strong>
                <small title="${escapeHtml(v.proveedor)}">${escapeHtml(v.proveedor)} · ${formatCurrency(v.valor)}</small>
            </span>
            <span class="cv-vence">Vence ${formatDate(v.vence)}</span>
        </li>
    `).join('') + '<li class="cv-vacia" aria-hidden="true"></li>'.repeat(VENCIDAS_POR_PAGINA - pagina.length);

    const slot = document.getElementById('confirm-vencidas-pag');
    if (slot) slot.innerHTML = htmlPaginadorModal({
        actual: vencidasPagina, paginas, ini, cantidad: pagina.length, total,
        nombre: 'cuotas', attr: 'data-vencidas-pag', aria: 'Páginas de cuotas que vencen antes',
    });
}

function confirmarCuotasVencidas(vencidas) {
    const fecha = val('new-fec-prog');
    setText('confirm-vencidas-body',
        `Está incluyendo ${vencidas.length} cuota(s) que vencen antes de la fecha de pago programada (${formatDate(fecha)}):`);

    vencidasActual = vencidas;
    vencidasPagina = 1;
    renderVencidas();
    const suma = vencidas.reduce((t, v) => t + (parseFloat(v.valor) || 0), 0);
    setText('confirm-vencidas-total-txt', `Total de ${vencidas.length === 1 ? 'la cuota' : `las ${vencidas.length} cuotas`}`);
    setText('confirm-vencidas-total', formatCurrency(suma));

    show('modal-confirm-vencidas');
}

function cerrarConfirmVencidas() {
    hide('modal-confirm-vencidas');
}

// ============================================================
// 3. MODAL: NUEVO CRONOGRAMA
// ============================================================
function openNewModal() {
    clearAllFieldErrors('new');
    setVal('new-nom-crono', '');
    setVal('new-fec-prog', '');
    setVal('hid-cuotas-seleccionadas', '');
    setVal('hid-nominas-seleccionadas', '');
    pintarCampoFecha('new-fec-prog');
    document.querySelectorAll('.cuota-checkbox, .nomina-checkbox').forEach(cb => { cb.checked = false; });
    Object.keys(ncSeleccion).forEach(k => delete ncSeleccion[k]);   // (09-dic) notas elegidas a mano
    reiniciarPicker();
    updateSeleccionCuotas();
    marcarCuotasPorFecha();
    show('modal-new-crono');
}

// Envía el formulario del nuevo cronograma al servidor
async function enviarNuevoCronograma() {
    const form = document.getElementById('new-crono-form');
    const formData = new FormData(form);

    try {
        const response = await fetch(window.location.href, { method: 'POST', body: formData });
        const text = await response.text();
        let result;
        try { result = JSON.parse(text); } catch (e) { result = { success: false, message: 'Respuesta inválida del servidor' }; }

        if (result.success) {
            showToast(result.message, 'success');
            closeNewModal();
            location.reload();
        } else if (result.errors && Object.keys(result.errors).length > 0) {
            Object.entries(result.errors).forEach(([spanId, mensaje]) => showFieldError(spanId, mensaje));
        } else {
            showToast(result.message || 'Error al guardar', 'error');
        }
    } catch (err) {
        showToast('Error de conexión', 'error');
    }
}

function closeNewModal() {
    cerrarSelectorFecha();
    hide('modal-new-crono');
}

// ============================================================
// 4. MODAL: EDITAR CRONOGRAMA
// ============================================================
function openEditModal(crono) {
    // Un cronograma ya pagado no se puede editar (el servidor también lo valida)
    if (estaPagado(crono)) {
        showToast('El cronograma ya fue pagado y no se puede editar.', 'error');
        return;
    }

    clearAllFieldErrors('edit');
    setVal('edit-crono-id', crono.id_cronograma);
    setVal('edit-nom-crono', crono.nom_cronograma);
    setVal('edit-fec-prog', crono.fec_programacion);
    setVal('edit-fec-original', crono.fec_programacion);
    pintarCampoFecha('edit-fec-prog');
    show('modal-edit-crono');
}

function closeEditModal() {
    cerrarSelectorFecha();
    hide('modal-edit-crono');
}


// ============================================================
// 5. MODAL: DETALLE DE CRONOGRAMA
// ------------------------------------------------------------
// Cada cuota trae estado_cuota (lo calcula $list_det_cronopagos):
//   PAGADA · RECHAZADA · PENDIENTE · EN_ARCHIVO · SIN_ENVIAR
// Un cronograma "Pagado" puede tener cuotas rechazadas: se cerró porque el
// banco ya respondió todo. Las rechazadas vuelven a la lista de cuotas
// pendientes para incluirlas en un cronograma nuevo.
// ============================================================
const ESTADOS_CUOTA = {
    PAGADA:     { texto: 'Pagada',            clase: 'pagada',     icono: 'fa-circle-check' },
    RECHAZADA:  { texto: 'Rechazada',         clase: 'rechazada',  icono: 'fa-circle-xmark' },
    PENDIENTE:  { texto: 'Pendiente banco',   clase: 'pendiente',  icono: 'fa-clock' },
    EN_ARCHIVO: { texto: 'Enviada al banco',  clase: 'en-archivo', icono: 'fa-paper-plane' },
    SIN_ENVIAR: { texto: 'Sin enviar',        clase: 'sin-enviar', icono: 'fa-circle' },
};

function estadoCuota(d) {
    return ESTADOS_CUOTA[d.estado_cuota] || ESTADOS_CUOTA.SIN_ENVIAR;
}

// "Pagada" → "pagadas" cuando son varias (primera palabra: Pagada, Rechazada,
// Pendiente, Enviada…; "Sin enviar", "Con rechazos", "En archivo plano" no cambian)
function textoEstadoPlural(texto, n) {
    const t = texto.toLowerCase();
    if (n === 1) return t;
    const [primera, ...resto] = t.split(' ');
    return /[ae]$/.test(primera) && !['sin', 'con', 'en'].includes(primera)
        ? [primera + 's', ...resto].join(' ')
        : t;
}

// Resumen de estados: "3 pagadas · 1 rechazada" (chips)
function renderResumenCuotas(detalle) {
    const cuenta = {};
    detalle.forEach(d => { cuenta[d.estado_cuota] = (cuenta[d.estado_cuota] || 0) + 1; });
    return ['PAGADA', 'RECHAZADA', 'PENDIENTE', 'EN_ARCHIVO', 'SIN_ENVIAR']
        .filter(k => cuenta[k])
        .map(k => {
            const e = ESTADOS_CUOTA[k];
            return `<span class="cuota-estado ${e.clase}"><i class="fas ${e.icono}"></i> ${cuenta[k]} ${textoEstadoPlural(e.texto, cuenta[k])}</span>`;
        }).join('');
}

// (01-dic) Fila de una cuota en la lista del detalle:
//   Pago (proveedor + factura/cuota) · Vence · Estado (+ respuesta del banco) · Valor · quitar
function renderCuotaDetalle(d, crono, pagado) {
    const e = estadoCuota(d);

    // Respuesta del banco debajo del estado (una línea; completa al pasar el mouse)
    let nota = '';
    if (d.estado_cuota === 'RECHAZADA') {
        nota = `${d.des_motivo || 'Sin motivo registrado'}${d.id_codigo ? ' (' + d.id_codigo + ')' : ''} · Archivo #${d.id_archivo_plano}${d.fec_pago ? ' · ' + formatDate(d.fec_pago) : ''}`;
    } else if (d.estado_cuota === 'PAGADA' && d.id_pago) {
        nota = `Archivo #${d.id_archivo_plano}${d.fec_pago ? ' · pagada el ' + formatDate(d.fec_pago) : ''}`;
    } else if (d.id_archivo_plano) {
        nota = `Archivo #${d.id_archivo_plano}`;
    }

    // (09-dic) Notas crédito descontadas de la cuota
    const ncCuota = (cd.nc || []).filter(a => String(a.id_factura) === String(d.id_factura) && String(a.id_cuota) === String(d.id_cuota));
    const valNc   = Number(d.val_nota_credito) || 0;
    if (d.estado_cuota === 'PAGADA' && !d.id_pago && valNc > 0) {
        nota = 'Pagada con notas crédito · no fue al banco';
    }
    const ncTexto = ncCuota.length
        ? ncCuota.map(a => `${a.num_nota_credito} ${formatCurrency(a.val_aplicado)}`).join(' · ')
        : (valNc > 0 ? `Notas crédito ${formatCurrency(valNc)}` : '');
    const puedeCambiarNc = !pagado && d.estado_cuota === 'SIN_ENVIAR' && !(d.ind_pagada === true || d.ind_pagada === 't')
        && (ncCuota.length > 0 || ncNotasDe(d.id_proveedor).length > 0);

    // Solo se puede quitar una cuota que todavía no ha ido al banco
    const puedeEliminar = !pagado && d.estado_cuota === 'SIN_ENVIAR' && !(d.ind_pagada === true || d.ind_pagada === 't');
    const accion = puedeEliminar
        ? `<button type="button" class="btn-icon-sm reject btn-del-detalle"
                data-cronograma="${escapeHtml(crono.id_cronograma)}" data-factura="${escapeHtml(d.id_factura)}" data-cuota="${escapeHtml(d.id_cuota)}"
                title="Quitar la cuota del cronograma" aria-label="Quitar la cuota ${escapeHtml(d.id_cuota)} de la factura ${escapeHtml(d.id_factura)}">
                <i class="fas fa-trash"></i>
           </button>`
        : '';
    // (10-dic) Notas crédito: botón en la columna de acciones (la fila no crece)
    const btnNc = puedeCambiarNc
        ? `<button type="button" class="btn-nc-cambiar${ncCuota.length ? ' con-notas' : ''}" data-factura="${escapeHtml(d.id_factura)}" data-cuota="${escapeHtml(d.id_cuota)}"
                title="${ncCuota.length ? 'Cambiar las notas crédito descontadas de esta cuota' : 'Descontar notas crédito del proveedor en esta cuota'}">
                <i class="fas fa-receipt"></i> ${ncCuota.length ? 'Cambiar notas' : 'Aplicar notas'}
           </button>`
        : '';

    return `
        <div class="cd-fila${d.estado_cuota === 'RECHAZADA' ? ' rechazada' : ''}">
            <span><b title="${escapeHtml(d.nom_tercero)}">${escapeHtml(d.nom_tercero)}</b><small title="${escapeHtml(ncTexto)}">Factura #${escapeHtml(d.id_factura)} · Cuota ${escapeHtml(d.id_cuota)}${valNc > 0 ? ` · <span class="cd-nc"><i class="fas fa-receipt"></i> NC −${formatCurrency(valNc)}</span>` : ''}</small></span>
            <span><b>${formatDate(d.fec_vencimiento)}</b></span>
            <span><span class="cuota-estado ${e.clase}"><i class="fas ${e.icono}"></i> ${e.texto}</span>${nota ? `<small class="${d.estado_cuota === 'RECHAZADA' ? 'rechazo' : ''}" title="${escapeHtml(nota)}">${escapeHtml(nota)}</small>` : ''}</span>
            <span class="cd-valor">${valNc > 0 ? `<s>${formatCurrency(d.val_cuota)}</s>` : ''}${formatCurrency(d.val_a_pagar)}</span>
            <div class="cd-acciones">${btnNc}${accion}</div>
        </div>`;
}

// ---- Nóminas del cronograma (cxp-nomina 30-nov) ----
// estado = fun_estado_cxp_nomina. Solo una nómina PROGRAMADA (sin archivo
// plano) se puede quitar del cronograma.
const ESTADOS_NOMINA_CRONO = {
    PROGRAMADA:   { texto: 'Sin archivo plano',  clase: 'sin-enviar', icono: 'fa-circle' },
    EN_ARCHIVO:   { texto: 'En archivo plano',   clase: 'pendiente',  icono: 'fa-file-csv' },
    EN_BANCO:     { texto: 'Enviada al banco',   clase: 'en-archivo', icono: 'fa-paper-plane' },
    PAGADA:       { texto: 'Pagada',             clase: 'pagada',     icono: 'fa-circle-check' },
    CON_RECHAZOS: { texto: 'Con rechazos',       clase: 'rechazada',  icono: 'fa-circle-xmark' },
};
const MESES_CORTO_NOM = ['Ene', 'Feb', 'Mar', 'Abr', 'May', 'Jun', 'Jul', 'Ago', 'Sep', 'Oct', 'Nov', 'Dic'];
const periodoNomina = n => `${MESES_CORTO_NOM[Number(n.mes_nomina) - 1] || n.mes_nomina} ${n.ano_nomina} · ${Number(n.val_periodo) === 1 ? '1.ª' : '2.ª'} quincena`;

// (01-dic) Fila de una nómina: Nómina (nombre + periodo) · Empleados · Estado · Valor · quitar
function renderNominaDetalle(n, crono, pagado) {
    const e = ESTADOS_NOMINA_CRONO[n.estado] || ESTADOS_NOMINA_CRONO.PROGRAMADA;
    const cant = Number(n.cant_empleados) || 0;
    const apr = Number(n.cant_aprobados) || 0, rec = Number(n.cant_rechazados) || 0;
    let nota = '';
    if (apr + rec > 0) nota = `${apr} pagado${apr === 1 ? '' : 's'}${rec ? ` · ${rec} rechazado${rec === 1 ? '' : 's'}` : ''}`;
    if (n.estado === 'CON_RECHAZOS') nota += ' · Gestión Humana corrige y reenvía a los rechazados';

    const puedeQuitar = !pagado && n.estado === 'PROGRAMADA';
    const accion = puedeQuitar
        ? `<button type="button" class="btn-icon-sm reject btn-del-nomina"
                data-cronograma="${escapeHtml(crono.id_cronograma)}" data-nomina="${escapeHtml(n.id_cxp_nomina)}" data-nombre="${escapeHtml(n.nom_cxp_nomina)}"
                title="Quitar la nómina del cronograma" aria-label="Quitar la nómina ${escapeHtml(n.nom_cxp_nomina)} del cronograma">
                <i class="fas fa-trash"></i>
           </button>`
        : '<span></span>';

    return `
        <div class="cd-fila${n.estado === 'CON_RECHAZOS' ? ' rechazada' : ''}">
            <span><b title="${escapeHtml(n.nom_cxp_nomina)}">${escapeHtml(n.nom_cxp_nomina)}</b><small>${escapeHtml(periodoNomina(n))}</small></span>
            <span><b>${cant} empleado${cant === 1 ? '' : 's'}</b>${n.id_archivo_plano ? `<small>Archivo #${escapeHtml(n.id_archivo_plano)}</small>` : ''}</span>
            <span><span class="cuota-estado ${e.clase}"><i class="fas ${e.icono}"></i> ${e.texto}</span>${nota ? `<small class="${rec ? 'rechazo' : ''}" title="${escapeHtml(nota)}">${escapeHtml(nota)}</small>` : ''}</span>
            <span class="cd-valor">${formatCurrency(n.val_a_pagar)}</span>
            ${accion}
        </div>`;
}

// ============================================================
// 5.0 (01-dic) DETALLE: PESTAÑAS, LISTA PAGINADA Y BARRA
// ------------------------------------------------------------
// La ventana mide siempre lo mismo: 4 filas por página (con filas vacías al
// final), el resumen o «Agregar nómina» en una barra de alto fijo y el
// paginador en el pie. Las acciones (quitar cuota / nómina) se escuchan en
// la lista (delegación), así sirven en cualquier página.
// ============================================================
const CD_POR_PAGINA = 4;
const cd = {
    crono: null, pagado: false, tab: 'cuotas',
    pagina: { cuotas: 1, nominas: 1 },
    detalle: [], nominas: [], disponibles: [],
    estado: 'cargando',          // 'cargando' | 'ok' | 'error'
};

function cdRenderTabs() {
    setText('cd-cnt-cuotas', cd.estado === 'ok' ? cd.detalle.length : '…');
    setText('cd-cnt-nominas', cd.estado === 'ok' ? cd.nominas.length : '…');
    document.querySelectorAll('.cd-tab').forEach(t => {
        const activa = t.dataset.cdTab === cd.tab;
        t.classList.toggle('activa', activa);
        t.setAttribute('aria-selected', activa ? 'true' : 'false');
    });
}

// Barra de la pestaña: resumen de estados (cuotas o nóminas) o «Agregar nómina»
function cdRenderBarra() {
    const resumen = document.getElementById('cd-resumen');
    const form    = document.getElementById('agregar-nomina-form');
    const puedeAgregar = cd.estado === 'ok' && cd.tab === 'nominas' && !cd.pagado && cd.disponibles.length > 0;

    if (form) {
        form.hidden = !puedeAgregar;
        setVal('agregar-nomina-crono', cd.crono?.id_cronograma ?? '');
        const sel = document.getElementById('agregar-nomina-sel');
        if (sel && puedeAgregar) {
            sel.innerHTML = cd.disponibles.map(n => `<option value="${escapeHtml(n.id_cxp_nomina)}">${escapeHtml(n.nom_cxp_nomina)} — ${escapeHtml(periodoNomina(n))} — ${escapeHtml(n.cant_empleados)} empl. — ${formatCurrency(n.val_total)}</option>`).join('');
        }
    }
    if (!resumen) return;
    resumen.hidden = puedeAgregar;
    if (cd.estado !== 'ok') { resumen.innerHTML = ''; return; }
    if (cd.tab === 'cuotas') {
        resumen.innerHTML = renderResumenCuotas(cd.detalle);
    } else {
        const cuenta = {};
        cd.nominas.forEach(n => { cuenta[n.estado] = (cuenta[n.estado] || 0) + 1; });
        resumen.innerHTML = Object.keys(ESTADOS_NOMINA_CRONO).filter(k => cuenta[k]).map(k => {
            const e = ESTADOS_NOMINA_CRONO[k];
            return `<span class="cuota-estado ${e.clase}"><i class="fas ${e.icono}"></i> ${cuenta[k]} ${textoEstadoPlural(e.texto, cuenta[k])}</span>`;
        }).join('');
    }
}

function cdRenderLista() {
    const lista = document.getElementById('detalle-cuotas-list');
    const slot  = document.getElementById('cd-pag-slot');
    if (!lista) return;
    if (slot) slot.innerHTML = '';

    if (cd.estado === 'cargando') {
        lista.innerHTML = '<div class="empty-state"><i class="fas fa-spinner fa-spin"></i><p>Cargando...</p></div>';
        return;
    }
    if (cd.estado === 'error') {
        lista.innerHTML = '<p class="tcx-lista-msg error">Error al cargar el detalle.</p>';
        return;
    }

    const esCuotas = cd.tab === 'cuotas';
    const filas    = esCuotas ? cd.detalle : cd.nominas;
    if (!filas.length) {
        lista.innerHTML = `<p class="tcx-lista-msg">${esCuotas
            ? 'Este cronograma no tiene cuotas de facturas.'
            : (!cd.pagado && cd.disponibles.length ? 'Este cronograma no tiene nóminas. Puede agregar una con «Agregar nómina».' : 'Este cronograma no tiene nóminas.')}</p>`;
        return;
    }

    const paginas = Math.max(1, Math.ceil(filas.length / CD_POR_PAGINA));
    cd.pagina[cd.tab] = Math.min(Math.max(1, cd.pagina[cd.tab]), paginas);
    const ini    = (cd.pagina[cd.tab] - 1) * CD_POR_PAGINA;
    const pagina = filas.slice(ini, ini + CD_POR_PAGINA);

    lista.innerHTML = `
        <div class="cd-fila cd-cab" aria-hidden="true">
            ${esCuotas
                ? '<span>Pago</span><span>Vence</span><span>Estado</span><span class="der">Valor</span><span></span>'
                : '<span>Nómina</span><span>Empleados</span><span>Estado</span><span class="der">Valor</span><span></span>'}
        </div>
        ${pagina.map(x => esCuotas ? renderCuotaDetalle(x, cd.crono, cd.pagado) : renderNominaDetalle(x, cd.crono, cd.pagado)).join('')}
        ${'<div class="cd-fila cd-vacia" aria-hidden="true"></div>'.repeat(CD_POR_PAGINA - pagina.length)}`;

    if (slot) slot.innerHTML = htmlPaginadorModal({
        actual: cd.pagina[cd.tab], paginas, ini, cantidad: pagina.length, total: filas.length,
        nombre: esCuotas ? 'cuotas' : 'nóminas', attr: 'data-cd-pag', aria: esCuotas ? 'Páginas de cuotas' : 'Páginas de nóminas',
    });
}

function cdRender() {
    cdRenderTabs();
    cdRenderBarra();
    cdRenderLista();
}

// Datos de arriba (fecha, total, cuotas, nóminas) una vez cargado el detalle
function cdRenderDatos() {
    if (cd.estado !== 'ok') return;
    const totalCuotas  = cd.detalle.reduce((s, d) => s + Number(d.val_a_pagar || 0), 0);
    const totalNominas = cd.nominas.reduce((s, n) => s + Number(n.val_a_pagar || 0), 0);
    setText('cd-total', formatCurrency(totalCuotas + totalNominas));
    const prov = new Set(cd.detalle.map(d => d.nom_tercero)).size;
    const emp  = cd.nominas.reduce((s, n) => s + (Number(n.cant_empleados) || 0), 0);
    setText('cd-cuotas', cd.detalle.length);
    setText('cd-cuotas-sub', cd.detalle.length ? `${prov} proveedor${prov === 1 ? '' : 'es'}` : 'Ninguna');
    setText('cd-nominas', cd.nominas.length);
    setText('cd-nominas-sub', cd.nominas.length ? `${emp} empleado${emp === 1 ? '' : 's'}` : 'Ninguna');
}

function initDetalleCronograma() {
    document.querySelectorAll('.cd-tab').forEach(t => t.addEventListener('click', () => {
        cd.tab = t.dataset.cdTab;
        cdRender();
    }));
    document.getElementById('cd-pag-slot')?.addEventListener('click', e => {
        const btn = e.target.closest('[data-cd-pag]');
        if (!btn || btn.disabled) return;
        cd.pagina[cd.tab] = parseInt(btn.dataset.cdPag, 10) || 1;
        cdRenderLista();
    });
    // Quitar cuota / nómina (delegación: sirve en cualquier página)
    document.getElementById('detalle-cuotas-list')?.addEventListener('click', e => {
        const delCuota = e.target.closest('.btn-del-detalle');
        if (delCuota) {
            eliminarDetalleCronograma(delCuota.dataset.cronograma, delCuota.dataset.factura, delCuota.dataset.cuota);
            return;
        }
        const delNom = e.target.closest('.btn-del-nomina');
        if (delNom) eliminarNominaCronograma(delNom.dataset.cronograma, delNom.dataset.nomina, delNom.dataset.nombre);
    });
}

async function agregarNominaCronograma() {
    const btn = document.getElementById('agregar-nomina-btn');
    if (btn?.disabled || !val('agregar-nomina-sel')) return;
    if (btn) btn.disabled = true;
    try {
        const response = await fetch(window.location.href, { method: 'POST', body: new FormData(document.getElementById('agregar-nomina-form')) });
        const text = await response.text();
        let result;
        try { result = JSON.parse(text); } catch (e) { result = { success: false, message: 'Respuesta inválida del servidor' }; }
        if (result.success) {
            showToast(result.message, 'success');
            recargarAlCerrarDetalle = true;
            if (window._cronoDetalleActual) openDetailModal(window._cronoDetalleActual);
        } else {
            showToast(result.message || 'No se pudo agregar la nómina.', 'error');
        }
    } catch (err) {
        showToast('Error de conexión', 'error');
    } finally {
        if (btn) btn.disabled = false;
    }
}

function eliminarNominaCronograma(idCronograma, idNomina, nombre) {
    abrirConfirmEliminar(
        `Quitar ${nombre}`,
        `¿Quitar la nómina ${nombre} del cronograma? Vuelve a quedar por programar en Cuentas por pagar → Nómina.`,
        () => ejecutarEliminarNominaCronograma(idCronograma, idNomina)
    );
}

function ejecutarEliminarNominaCronograma(idCronograma, idNomina) {
    const formData = new FormData();
    formData.append('btn_eliminar_detalle_nomina', '1');
    formData.append('hid_det_id_cronograma', idCronograma);
    formData.append('hid_det_id_cxp_nomina', idNomina);

    fetch(window.location.href, { method: 'POST', body: formData })
        .then(res => res.text())
        .then(text => {
            let result;
            try { result = JSON.parse(text); } catch (e) { result = { success: false, message: 'Respuesta inválida' }; }
            if (result.success) {
                showToast(result.message, 'success');
                recargarAlCerrarDetalle = true;
                if (window._cronoDetalleActual) openDetailModal(window._cronoDetalleActual);
            } else {
                showToast(result.message || 'Error al quitar la nómina', 'error');
            }
        })
        .catch(() => showToast('Error de conexión', 'error'));
}

// Si en el detalle se agregó o quitó una nómina, el total y la lista cambian:
// al cerrar se recarga la página.
let recargarAlCerrarDetalle = false;

function openDetailModal(crono) {
    // Si se vuelve a abrir el mismo cronograma (tras agregar o quitar algo), se
    // conservan la pestaña y la página
    const mismo = cd.crono && String(cd.crono.id_cronograma) === String(crono.id_cronograma);
    window._cronoDetalleActual = crono;
    cd.crono  = crono;
    cd.pagado = estaPagado(crono);
    cd.estado = 'cargando';
    if (!mismo) { cd.tab = 'cuotas'; cd.pagina = { cuotas: 1, nominas: 1 }; }

    const pagado = cd.pagado;
    const rechazadas = Number(crono.cant_rechazadas || 0);
    const empRechazados = Number(crono.emp_rechazados || 0);   // (cxp-nomina 30-nov)
    const totalRech = rechazadas + empRechazados;

    setText('detail-title', crono.nom_cronograma);
    setText('detail-subtitle', `Cronograma #${crono.id_cronograma} — ${pagado
        ? (totalRech > 0 ? `Pagado (con ${totalRech} pago${totalRech !== 1 ? 's' : ''} rechazado${totalRech !== 1 ? 's' : ''})` : 'Pagado')
        : 'Pendiente'}`);

    // Aviso de una línea (completo al pasar el mouse)
    const notas = [];
    if (rechazadas > 0)    notas.push('Las cuotas rechazadas ya están disponibles para un cronograma nuevo.');
    if (empRechazados > 0) notas.push('Los empleados rechazados vuelven a Liquidar Nómina para que Gestión Humana los corrija y reenvíe.');
    // (09-dic) Si todas las cuotas se pagaron con notas crédito, el cronograma no pasó por el banco
    const soloNotas = pagado && Number(crono.cant_pagadas_nc || 0) > 0
        && Number(crono.cant_pagadas_nc) === Number(crono.cant_cuotas || 0) && !Number(crono.cant_empleados || 0);
    const aviso = pagado
        ? { icono: 'fa-lock', clase: 'cerrado', texto: soloNotas
            ? 'Las notas crédito del proveedor cubrieron todas las cuotas: se pagó sin ir al banco y quedó cerrado.'
            : `El banco ya respondió este cronograma: quedó cerrado y no se puede editar.${notas.length ? ' ' + notas.join(' ') : ''}` }
        : { icono: 'fa-info-circle', clase: '', texto: 'Puede quitar las cuotas y nóminas que aún no van en un archivo plano (botón de la papelera).' };

    // Fecha: "en 3 días", "hoy", "hace 2 días"
    const iso = fechaCortaCro(crono.fec_programacion);
    let cuando = '';
    if (iso) {
        const [y, m, d] = iso.split('-').map(Number);
        const hoy = new Date(); hoy.setHours(0, 0, 0, 0);
        const dias = Math.round((new Date(y, m - 1, d) - hoy) / 86400000);
        cuando = dias === 0 ? 'Hoy' : dias === 1 ? 'Mañana' : dias > 1 ? `En ${dias} días` : `Hace ${-dias} día${dias === -1 ? '' : 's'}`;
    }

    document.getElementById('detail-content').innerHTML = `
        <p class="cd-aviso ${aviso.clase}" title="${escapeHtml(aviso.texto)}"><i class="fas ${aviso.icono}"></i><span>${escapeHtml(aviso.texto)}</span></p>
        <div class="detail-grid cd-datos">
            <div class="detail-item"><span class="detail-label">Fecha programada</span><span class="detail-value">${formatDate(iso)}${cuando ? ` <small>${cuando}</small>` : ''}</span></div>
            <div class="detail-item"><span class="detail-label">Total a pagar</span><span class="detail-value cd-total" id="cd-total">${formatCurrency(crono.total_a_pagar)}</span></div>
            <div class="detail-item"><span class="detail-label">Cuotas</span><span class="detail-value"><span id="cd-cuotas">…</span> <small id="cd-cuotas-sub"></small></span></div>
            <div class="detail-item"><span class="detail-label">Nóminas</span><span class="detail-value"><span id="cd-nominas">…</span> <small id="cd-nominas-sub"></small></span></div>
        </div>`;

    cdRender();
    show('modal-detail');

    const formData = new FormData();
    formData.append('btn_ver_detalle', '1');
    formData.append('hid_id_cronograma', crono.id_cronograma);

    fetch(window.location.href, { method: 'POST', body: formData })
        .then(res => res.text())
        .then(text => {
            let result;
            try { result = JSON.parse(text); } catch (e) { result = { success: false }; }
            if (cd.crono !== crono) return;   // se abrió otro mientras cargaba
            if (!result.success) { cd.estado = 'error'; cdRender(); return; }
            cd.detalle     = result.detalle || [];
            cd.nc          = result.notas_credito || [];   // (09-dic) notas crédito de sus cuotas
            cd.nominas     = result.nominas || [];
            cd.disponibles = result.nominas_disponibles || [];
            cd.estado      = 'ok';
            // Cronograma solo de nómina: abre directo en esa pestaña
            if (!mismo && !cd.detalle.length && cd.nominas.length) cd.tab = 'nominas';
            cdRenderDatos();
            cdRender();
        })
        .catch(() => {
            if (cd.crono !== crono) return;
            cd.estado = 'error';
            cdRender();
        });
}

function closeDetailModal() {
    hide('modal-detail');
    cd.crono = null;
    if (recargarAlCerrarDetalle) {
        recargarAlCerrarDetalle = false;
        location.reload();
    }
}


// ============================================================
// 5.1 MODAL DE CONFIRMACIÓN DE ELIMINACIÓN (estilo módulo Compras)
// ============================================================
let _confirmDeleteAction = null;

function abrirConfirmEliminar(titulo, mensaje, accion) {
    setText('confirm-eliminar-title', titulo);
    setText('confirm-eliminar-body', mensaje);
    _confirmDeleteAction = accion;
    show('modal-confirm-eliminar');
}

function cerrarConfirmEliminar() {
    hide('modal-confirm-eliminar');
    _confirmDeleteAction = null;
}

// ============================================================
// 5.2 ELIMINAR LÍNEA DE DETALLE DEL CRONOGRAMA
// ============================================================
function eliminarDetalleCronograma(idCronograma, idFactura, idCuota) {
    abrirConfirmEliminar(
        `Eliminar Cuota ${idCuota}`,
        `¿Eliminar la Cuota ${idCuota} de la Factura #${idFactura} del cronograma? Esta acción no se puede deshacer.`,
        () => ejecutarEliminarDetalleCronograma(idCronograma, idFactura, idCuota)
    );
}

function ejecutarEliminarDetalleCronograma(idCronograma, idFactura, idCuota) {
    const formData = new FormData();
    formData.append('btn_eliminar_detalle', '1');
    formData.append('hid_det_id_cronograma', idCronograma);
    formData.append('hid_det_id_factura',    idFactura);
    formData.append('hid_det_id_cuota',      idCuota);

    fetch(window.location.href, { method: 'POST', body: formData })
        .then(res => res.text())
        .then(text => {
            let result;
            try { result = JSON.parse(text); } catch (e) { result = { success: false, message: 'Respuesta inválida' }; }

            if (result.success) {
                showToast(result.message, 'success');
                recargarAlCerrarDetalle = true;
                // Recargar el detalle sin cerrar el modal
                const cronoActual = window._cronoDetalleActual;
                if (cronoActual) {
                    // Actualizar el total en el header del modal (el trigger lo recalculó en BD)
                    openDetailModal(cronoActual);
                }
            } else {
                showToast(result.message || 'Error al eliminar la cuota', 'error');
            }
        })
        .catch(() => showToast('Error de conexión', 'error'));
}

// ============================================================
// 6. ELIMINAR CRONOGRAMA (función global)
// ============================================================
window.eliminarCronograma = function(id, nombre) {
    // Un cronograma ya pagado no se puede eliminar (el servidor también lo valida)
    const crono = (cronogramasData || []).find(c => String(c.id_cronograma) === String(id));
    if (crono && estaPagado(crono)) {
        showToast('El cronograma ya fue pagado y no se puede eliminar.', 'error');
        return;
    }

    // (01-dic) Se avisa qué pasa con sus pagos: vuelven a quedar pendientes por programar
    const cuotas  = Number(crono?.cant_cuotas)  || 0;
    const nominas = Number(crono?.cant_nominas) || 0;
    const partes  = [];
    if (cuotas)  partes.push(`${cuotas} ${cuotas === 1 ? 'cuota' : 'cuotas'}`);
    if (nominas) partes.push(`${nominas} ${nominas === 1 ? 'nómina' : 'nóminas'}`);
    const pagos = partes.length
        ? ` Sus ${partes.join(' y ')} volverán a quedar pendientes para programarse en otro cronograma.`
        : '';
    abrirConfirmEliminar(
        `Eliminar "${nombre}"`,
        `¿Desea eliminar el cronograma "${nombre}"?${pagos}`,
        () => ejecutarEliminarCronograma(id)
    );
};

function ejecutarEliminarCronograma(id) {
    const formData = new FormData();
    formData.append('btn_eliminar', '1');
    formData.append('hid_del_id', id);
    fetch(window.location.href, { method: 'POST', body: formData })
        .then(res => res.text())
        .then(text => {
            let result;
            try { result = JSON.parse(text); } catch (e) { result = { success: false, message: 'Respuesta inválida' }; }
            if (result.success) {
                showToast(result.message, 'success');
                location.reload();
            } else {
                showToast(result.message || 'Error al eliminar', 'error');
            }
        })
        .catch(() => showToast('Error de conexión', 'error'));
}

// ============================================================
// 7. LISTA: INDICADORES, FILTROS, ORDEN Y PAGINADOR (vista Tabla)
// La tabla la pinta este archivo desde cronogramasData (PHP). Paginador y
// orden: componentes compartidos del ERP (erp_ui.js) — GUIA_PANTALLAS_ERP §4-§5.
// Sin botón de "ver": clic (o Enter/espacio) en la fila abre el detalle.
// ============================================================
let pag = null, orden = null;
const normCro = t => (window.erpNormalizar ? erpNormalizar(t) : String(t ?? '').toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '').trim());
const datosCro = () => (typeof cronogramasData !== 'undefined' && Array.isArray(cronogramasData) ? cronogramasData : []);
const fechaCortaCro = v => String(v || '').slice(0, 10);

function updateStats() {
    const data = datosCro();
    const pagados = data.filter(estaPagado);
    const pendientes = data.filter(c => !estaPagado(c));
    const conRechazo = pagados.filter(c => Number(c.cant_rechazadas || 0) + Number(c.emp_rechazados || 0) > 0).length;
    setText('stat-total', data.length);
    setText('stat-pendientes', pendientes.length);
    setText('stat-pagados', pagados.length);
    setText('stat-pagados-hint', conRechazo ? `${conRechazo} con pagos rechazados` : 'El banco ya respondió');
    setText('stat-programado', formatCurrency(pendientes.reduce((t, c) => t + (Number(c.total_a_pagar) || 0), 0)));
    setText('cro-cnt-all', data.length);
    setText('cro-cnt-pendiente', pendientes.length);
    setText('cro-cnt-pagado', pagados.length);
}

function prepararLista() {
    if (!pag && window.ErpPaginador) {
        pag = ErpPaginador.crear({ lista: document.getElementById('cronos-tbody'), onCambio: renderCronos, tam: 25 });
    }
    if (!orden && window.ErpOrden) {
        orden = ErpOrden.crear({
            tabla: document.getElementById('cronos-table'),
            columnas: {
                'Cronograma':       { valor: c => c.nom_cronograma },
                'Fecha programada': { valor: c => fechaCortaCro(c.fec_programacion), tipo: 'fecha' },
                'Pagos':            { valor: c => (Number(c.cant_cuotas) || 0) + (Number(c.cant_empleados) || 0), tipo: 'numero' },
                'Total a pagar':    { valor: c => Number(c.total_a_pagar) || 0, tipo: 'numero' },
                'Archivo plano':    { valor: c => Number(c.id_archivo_plano) || 0, tipo: 'numero' },
                'Avance del pago':  { valor: c => avancePago(c).pct, tipo: 'numero' },
                'Estado':           { valor: c => (estaPagado(c) ? 1 : 0), tipo: 'numero' },
            },
            onCambio: () => { if (pag) pag.inicio(); renderCronos(); },
        });
    }
}

function hayFiltros() {
    return val('crono-search').trim() !== '' || (val('crono-filtro-estado') || 'all') !== 'all';
}

function getFilteredCronos() {
    const q = normCro(val('crono-search'));
    const estado = val('crono-filtro-estado') || 'all';
    return datosCro().filter(c => {
        const pagado = estaPagado(c);
        if (estado === 'pendiente' && pagado) return false;
        if (estado === 'pagado' && !pagado) return false;
        if (q && !normCro(`${c.id_cronograma} ${c.nom_cronograma} ${formatDate(fechaCortaCro(c.fec_programacion))}`).includes(q)) return false;
        return true;
    });
}

function applyFilters() {
    if (pag) pag.inicio();
    renderCronos();
}

function clearFilters() {
    setVal('crono-search', '');
    setVal('crono-filtro-estado', 'all');
    if (window.ErpFiltros) ErpFiltros.sincronizar();
    applyFilters();
}

function badgeCrono(c) {
    return estaPagado(c) ? '<span class="badge ok">Pagado</span>' : '<span class="badge warn">Pendiente</span>';
}

// ---- Columnas de la lista ----
const esVerdad = v => v === true || v === 't' || v === 'true' || v === 1;

// Cuántos pagos aprobó o rechazó el banco (sale de la consulta de la lista).
// Un pago es una cuota de factura o un empleado de una nómina programada.
function avancePago(c) {
    const total = (Number(c.cant_cuotas) || 0) + (Number(c.cant_empleados) || 0);
    const pagadas = (Number(c.cant_pagadas) || 0) + (Number(c.emp_pagados) || 0);
    const rechazadas = (Number(c.cant_rechazadas) || 0) + (Number(c.emp_rechazados) || 0);
    return { total, pagadas, rechazadas, pct: total ? Math.round(pagadas * 100 / total) : 0 };
}

// "Hoy", "En 3 días", "Vencido hace 2 días" (solo para los pendientes)
function cuandoCrono(c) {
    if (estaPagado(c)) return '';
    const iso = fechaCortaCro(c.fec_programacion);
    if (!iso) return '';
    const [a, m, d] = iso.split('-').map(Number);
    const hoy = new Date(); hoy.setHours(0, 0, 0, 0);
    const dias = Math.round((new Date(a, m - 1, d) - hoy) / 86400000);
    if (dias === 0) return '<span class="tcx-sub crono-cuando hoy">Hoy</span>';
    if (dias === 1) return '<span class="tcx-sub crono-cuando">Mañana</span>';
    if (dias > 1)   return `<span class="tcx-sub crono-cuando">En ${dias} días</span>`;
    return `<span class="tcx-sub crono-cuando vencido">Vencido hace ${-dias === 1 ? '1 día' : `${-dias} días`}</span>`;
}

function celdaCuotas(c) {
    const cuotas  = Number(c.cant_cuotas) || 0;
    const prov    = Number(c.cant_proveedores) || 0;
    const nominas = Number(c.cant_nominas) || 0;
    const emp     = Number(c.cant_empleados) || 0;
    const lineas = [];
    if (cuotas)  lineas.push(`${cuotas} ${cuotas === 1 ? 'cuota' : 'cuotas'} · ${prov} ${prov === 1 ? 'proveedor' : 'proveedores'}`);
    if (nominas) lineas.push(`${nominas} ${nominas === 1 ? 'nómina' : 'nóminas'} · ${emp} ${emp === 1 ? 'empleado' : 'empleados'}`);
    if (!lineas.length) return '<span class="tcx-sub">—</span>';
    return `<span class="tcx-fuerte">${lineas[0]}</span>${lineas[1] ? `<span class="tcx-sub">${lineas[1]}</span>` : ''}`;
}

// Archivo plano más reciente con cuotas de este cronograma
function celdaArchivo(c) {
    if (!c.id_archivo_plano) {
        return estaPagado(c)
            ? '<span class="tcx-sub">—</span>'
            : '<span class="crono-sin-archivo"><i class="fas fa-file-circle-plus" aria-hidden="true"></i> Sin archivo</span>';
    }
    const generado = esVerdad(c.archivo_generado);
    const otros = (Number(c.cant_archivos) || 1) - 1;
    return `<span class="tcx-fuerte">${escapeHtml(c.nom_archivo)}</span>
            <span class="tcx-sub">#${escapeHtml(c.id_archivo_plano)} · <span class="crono-arch-estado ${generado ? 'ok' : 'warn'}">${generado ? 'Generado' : 'Por generar'}</span>${otros > 0 ? ` · +${otros} más` : ''}</span>`;
}

// Barra: verde = pagadas, rojo = rechazadas, gris = sin respuesta del banco
function celdaAvance(c) {
    const { total, pagadas, rechazadas } = avancePago(c);
    if (!total) return '<span class="tcx-sub">—</span>';
    const pctPag = pagadas * 100 / total, pctRech = rechazadas * 100 / total;
    const sinResp = total - pagadas - rechazadas;
    const texto = pagadas + rechazadas === 0
        ? 'Sin respuesta del banco'
        : (Number(c.cant_pagadas_nc || 0) === total && pagadas === total)
        ? (total === 1 ? 'Pagado con nota crédito' : 'Pagados con notas crédito')
        : `${pagadas} de ${total} ${pagadas === 1 && total === 1 ? 'pagado' : 'pagados'}${rechazadas ? ` · <b>${rechazadas} ${rechazadas === 1 ? 'rechazado' : 'rechazados'}</b>` : ''}`;
    return `<div class="crono-avance" title="${pagadas} pagos aprobados · ${rechazadas} rechazados · ${sinResp} sin respuesta">
                <div class="crono-barra" aria-hidden="true">
                    <span class="ok"  style="width:${pctPag}%"></span><span class="bad" style="width:${pctRech}%"></span>
                </div>
                <span class="crono-avance-txt">${texto}</span>
            </div>`;
}

// Lista: filtrar → contar → ordenar → paginar → pintar
function renderCronos() {
    prepararLista();
    let filas = getFilteredCronos();
    setText('cronos-count', `${filas.length} resultado${filas.length !== 1 ? 's' : ''}`);
    const btnClear = document.getElementById('btn-clear-filters');
    if (btnClear) btnClear.hidden = !hayFiltros();

    const tbody = document.getElementById('cronos-tbody');
    if (!tbody) return;
    if (filas.length === 0) {
        const hayDatos = datosCro().length > 0;
        tbody.innerHTML = `<tr><td colspan="8"><div class="empty-state">
            <i class="fas ${hayDatos ? 'fa-search' : 'fa-calendar-alt'}"></i>
            <p>${hayDatos ? 'Ningún cronograma coincide con los filtros' : 'No hay cronogramas para mostrar'}</p>
            <span>${hayDatos ? 'Cambie la búsqueda o use «Limpiar»' : 'Use «Nuevo cronograma» para registrar el primero'}</span>
        </div></td></tr>`;
        if (pag) pag.paginar([]);
        return;
    }
    if (orden) filas = orden.ordenar(filas);
    const pagina = pag ? pag.paginar(filas) : filas;
    tbody.innerHTML = pagina.map(c => {
        const id = escapeHtml(c.id_cronograma);
        const nombre = escapeHtml(c.nom_cronograma);
        const acciones = estaPagado(c)
            ? `<span class="accion-bloqueada" title="Cronograma pagado (el banco ya respondió): no se puede editar ni eliminar"><i class="fas fa-lock" aria-hidden="true"></i></span>`
            : `<button type="button" class="btn-icon-sm edit" data-cro-accion="editar" title="Editar cronograma" aria-label="Editar ${nombre}"><i class="fas fa-pen"></i></button>
               <button type="button" class="btn-icon-sm reject" data-cro-accion="eliminar" title="Eliminar cronograma" aria-label="Eliminar ${nombre}"><i class="fas fa-trash"></i></button>`;
        return `<tr data-fila-abre data-id="${id}" tabindex="0" aria-label="Ver el cronograma ${nombre}">
            <td><span class="tcx-fuerte">${nombre}</span><span class="tcx-sub">#${id}</span></td>
            <td class="tcx-num"><span class="tcx-fuerte">${escapeHtml(formatDate(fechaCortaCro(c.fec_programacion)))}</span>${cuandoCrono(c)}</td>
            <td>${celdaCuotas(c)}</td>
            <td class="text-center tcx-num"><span class="tcx-fuerte">${formatCurrency(c.total_a_pagar)}</span></td>
            <td>${celdaArchivo(c)}</td>
            <td>${celdaAvance(c)}</td>
            <td><div class="crono-estado">${badgeCrono(c)}</div></td>
            <td class="col-acciones"><div class="actions-cell">${acciones}</div></td>
        </tr>`;
    }).join('');
}

// ============================================================
// 8. INICIALIZACIÓN GENERAL
// ============================================================
document.addEventListener('DOMContentLoaded', function() {
    initCronoModule();
});

function initCronoModule() {
    // Los modales los mueve a <body> el componente "modales" (erp_ui.js); en el HTML
    // las confirmaciones van después del modal que las abre, para quedar encima.
    // El calendario y el aviso se mueven aquí: así no los tapa el difuminado.
    ['dp-pop', 'toast'].forEach(id => {
        const el = document.getElementById(id);
        if (el && el.parentElement !== document.body) document.body.appendChild(el);
    });

    document.getElementById('btn-add-crono')?.addEventListener('click', openNewModal);

    document.getElementById('crono-search')?.addEventListener('input', applyFilters);
    document.getElementById('crono-filtro-estado')?.addEventListener('change', applyFilters);
    document.getElementById('btn-clear-filters')?.addEventListener('click', clearFilters);

    // Clic (o Enter/espacio) en la fila abre el detalle; los botones hacen lo suyo
    const tbody = document.getElementById('cronos-tbody');
    const cronoDe = tr => datosCro().find(x => String(x.id_cronograma) === tr.dataset.id);
    tbody?.addEventListener('click', e => {
        const tr = e.target.closest('tr[data-fila-abre]');
        if (!tr) return;
        const crono = cronoDe(tr);
        if (!crono) return;
        const b = e.target.closest('[data-cro-accion]');
        if (b) {
            if (b.dataset.croAccion === 'editar') openEditModal(crono);
            if (b.dataset.croAccion === 'eliminar') window.eliminarCronograma(crono.id_cronograma, crono.nom_cronograma);
            return;
        }
        if (e.target.closest('button, a, input, select, textarea')) return;
        openDetailModal(crono);
    });
    tbody?.addEventListener('keydown', e => {
        if (e.key !== 'Enter' && e.key !== ' ') return;
        const tr = e.target.closest('tr[data-fila-abre]');
        if (!tr || e.target !== tr) return;
        e.preventDefault();
        const crono = cronoDe(tr);
        if (crono) openDetailModal(crono);
    });

    // ---------- LISTA (vista Tabla) ----------
    updateStats();
    renderCronos();
    if (window.ErpListaFija) ErpListaFija.ajustar();
    const mod = document.getElementById('mod-cronograma');
    requestAnimationFrame(() => requestAnimationFrame(() => mod?.classList.add('is-listo')));

    // Esc cierra solo las ventanas de lectura y confirmación (la de más arriba primero).
    // Los formularios (nuevo / editar) se cierran solo con la X o Cancelar.
    document.addEventListener('keydown', e => {
        if (e.key !== 'Escape' || selectorFechaAbierto()) return;
        if (ncModalAbierto()) return;   // (10-dic) es un formulario: no cierra nada (ni el detalle de abajo)
        const abierto = id => { const m = document.getElementById(id); return m && !m.classList.contains('hidden'); };
        if (abierto('modal-confirm-vencidas')) cerrarConfirmVencidas();
        else if (abierto('modal-confirm-eliminar')) cerrarConfirmEliminar();
        else if (abierto('modal-detail')) closeDetailModal();
        else if (abierto('modal-day')) closeDayModal();
    });

    // ---------- TOGGLE TABLA / CALENDARIO ----------
    document.querySelectorAll('.view-toggle').forEach(btn => {
        btn.addEventListener('click', () => switchView(btn.dataset.view));
    });
    document.getElementById('cal-prev-year')?.addEventListener('click', () => changeYear(-1));
    document.getElementById('cal-next-year')?.addEventListener('click', () => changeYear(1));
    document.getElementById('cal-side-detail')?.addEventListener('click', () => openDayModal(calSelectedDate));
    document.getElementById('close-day-modal')?.addEventListener('click', closeDayModal);
    document.getElementById('close-day-btn')?.addEventListener('click', closeDayModal);

    // Los modales NO se cierran al hacer clic por fuera (en el fondo oscuro):
    // así no se pierde lo que se lleva escrito en un formulario por un clic
    // accidental. Se cierran solo con la X, "Cancelar" o "Cerrar".

    document.querySelectorAll('.cuota-checkbox, .nomina-checkbox').forEach(cb => {
        cb.addEventListener('change', updateSeleccionCuotas);
    });
    initPicker();   // (01-dic) pestañas, filtros y paginación del nuevo cronograma
    initDetalleCronograma();   // (01-dic) pestañas y paginación del detalle
    document.getElementById('confirm-vencidas-pag')?.addEventListener('click', e => {
        const btn = e.target.closest('[data-vencidas-pag]');
        if (!btn || btn.disabled) return;
        vencidasPagina = parseInt(btn.dataset.vencidasPag, 10) || 1;
        renderVencidas();
    });
    document.getElementById('agregar-nomina-btn')?.addEventListener('click', agregarNominaCronograma);

    // ---------- CALENDARIO DE FECHA DE PAGO ----------
    initSelectorFecha();

    // Al elegir la fecha programada se marcan las cuotas que vencen antes
    document.getElementById('new-fec-prog')?.addEventListener('change', marcarCuotasPorFecha);

    // ---------- MODAL: CONFIRMAR CUOTAS QUE VENCEN ANTES ----------
    document.getElementById('confirm-vencidas-cancel-btn')?.addEventListener('click', cerrarConfirmVencidas);
    document.getElementById('confirm-vencidas-ok-btn')?.addEventListener('click', () => {
        cerrarConfirmVencidas();
        enviarNuevoCronograma();
    });

    document.querySelectorAll('.btn-close-new-modal, .btn-cancel-new-modal')
        .forEach(btn => btn.addEventListener('click', closeNewModal));
    document.querySelectorAll('.btn-close-edit-modal, .btn-cancel-edit-modal')
        .forEach(btn => btn.addEventListener('click', closeEditModal));

    document.getElementById('close-detail-modal')?.addEventListener('click', closeDetailModal);
    document.getElementById('close-detail-btn')?.addEventListener('click', closeDetailModal);


    // ---------- MODAL: CONFIRMAR ELIMINACIÓN ----------
    document.getElementById('confirm-eliminar-cancel-btn')?.addEventListener('click', cerrarConfirmEliminar);
    document.getElementById('confirm-eliminar-ok-btn')?.addEventListener('click', () => {
        const accion = _confirmDeleteAction;
        cerrarConfirmEliminar();
        if (typeof accion === 'function') accion();
    });

    // ---------- SUBMIT: NUEVO CRONOGRAMA ----------
    // 1) La fecha debe ser día de pago y no festivo (si no, no se envía).
    // 2) Si hay cuotas seleccionadas que vencen antes de la fecha programada,
    //    se muestra la advertencia; solo al aceptar se envía.
    document.getElementById('new-btn-save')?.addEventListener('click', function() {
        clearAllFieldErrors('new');

        if (!revisarFechaInput('new-fec-prog', 'err-new-fecha')) {
            return;
        }

        const vencidas = getCuotasSeleccionadasVencidas();
        if (vencidas.length > 0) {
            confirmarCuotasVencidas(vencidas);
        } else {
            enviarNuevoCronograma();
        }
    });

    // ---------- SUBMIT: EDITAR CRONOGRAMA ----------
    document.getElementById('edit-btn-save')?.addEventListener('click', async function() {
        const form = document.getElementById('edit-crono-form');
        clearAllFieldErrors('edit');

        if (!revisarFechaInput('edit-fec-prog', 'err-edit-fecha', val('edit-fec-original'))) {
            return;
        }

        const formData = new FormData(form);

        try {
            const response = await fetch(window.location.href, { method: 'POST', body: formData });
            const text = await response.text();
            let result;
            try { result = JSON.parse(text); } catch (e) { result = { success: false, message: 'Respuesta inválida del servidor' }; }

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


// ============================================================
// 9. (09-dic) NOTAS CRÉDITO DEL PROVEEDOR
// ------------------------------------------------------------
// Las notas son de Compras (notasCreditoData: notas con saldo por aplicar).
// Al marcar una cuota se sugieren solas: primero las de la misma orden de
// compra de la cuota y después de la más antigua a la más reciente. Si
// Parámetros de Tesorería lo permite (ncManualPermitido), «Elegir notas» deja
// escoger cuáles y cuánto de cada una (también una parte de una nota).
// La pantalla solo muestra la cuenta: la base vuelve a calcular y valida los
// saldos al guardar (fun_aplicar_nc_compro).
// ============================================================
function ncId(n) { return `${n.id_devolucion}-${n.id_conformidad}`; }
function ncNotasDe(prov) {
    return (typeof notasCreditoData !== 'undefined' ? notasCreditoData : []).filter(n => String(n.id_proveedor) === String(prov));
}
function ncFecha(f) { return formatDate(String(f || '').slice(0, 10)); }

function ncOrdenSugerido(notas, orden) {
    return [...notas].sort((a, b) =>
        (String(b.id_ordencompra) === String(orden)) - (String(a.id_ordencompra) === String(orden))
        || String(a.fec_resolucion).localeCompare(String(b.fec_resolucion))
        || Number(a.id_devolucion) - Number(b.id_devolucion)
        || Number(a.id_conformidad) - Number(b.id_conformidad));
}

// Reparte las notas de un proveedor en una cuota. disponibles: { idNota: saldo }.
// elegidas: null = automático, o la lista elegida a mano. Devuelve [{nota, valor}].
function ncRepartir(notas, orden, valMax, disponibles, elegidas) {
    let restante = Number(valMax) || 0;
    const usadas = [];
    const usar = (nota, pedido) => {
        const v = Math.max(0, Math.min(Number(pedido) || 0, disponibles[ncId(nota)] || 0, restante));
        if (v > 0) { usadas.push({ nota, valor: v }); disponibles[ncId(nota)] -= v; restante -= v; }
    };
    if (elegidas) {
        elegidas.forEach(e => { const n = notas.find(x => ncId(x) === ncId(e)); if (n) usar(n, e.valor); });
    } else {
        ncOrdenSugerido(notas, orden).forEach(n => usar(n, Infinity));
    }
    return usadas;
}

// Cuenta de las cuotas marcadas en el nuevo cronograma, en el orden de la lista
// (el mismo en que se envían y la base las aplica).
function ncCalcularNuevo() {
    const saldos = {};
    (typeof notasCreditoData !== 'undefined' ? notasCreditoData : []).forEach(n => { saldos[ncId(n)] = Number(n.val_saldo) || 0; });
    const res = {};
    document.querySelectorAll('.cuota-checkbox:checked').forEach(cb => {
        const notas = ncNotasDe(cb.dataset.proveedor);
        if (!notas.length) return;
        const antes  = { ...saldos };
        const usadas = ncRepartir(notas, cb.dataset.orden, Number(cb.dataset.valor), saldos, ncSeleccion[cb.value] || null);
        res[cb.value] = { usadas, total: usadas.reduce((s, u) => s + u.valor, 0), manual: !!ncSeleccion[cb.value], antes };
    });
    return res;
}

// (10-dic) Pinta en cada cuota un botón de notas en su propia columna (la fila
// no crece: alto fijo de 52px) y el valor neto; devuelve el total descontado.
//   · Cuota marcada con notas: «−$40.000 · 2 notas (Automático)» + «Cambiar».
//   · Cuota sin marcar:        «$X disponibles» + «Usar notas» (la marca y abre).
function ncPintarNuevo() {
    const calc = ncCalcularNuevo();
    let totalNc = 0, hayNotas = false;
    document.querySelectorAll('.cuota-checkbox').forEach(cb => {
        const row   = cb.closest('label');
        const span  = row?.querySelector('.cuota-picker-nc');
        const valor = row?.querySelector('.cuota-picker-valor');
        if (!span || !valor) return;
        const notas  = ncNotasDe(cb.dataset.proveedor);
        const cuenta = calc[cb.value];
        const bruto  = Number(cb.dataset.valor) || 0;
        if (!notas.length) { span.innerHTML = ''; valor.innerHTML = formatCurrency(bruto); return; }
        hayNotas = true;

        const clave = escapeHtml(cb.value);
        if (cb.checked && cuenta) {
            totalNc += cuenta.total;
            const lista = cuenta.usadas.map(u => `${u.nota.num_nota_credito} ${formatCurrency(u.valor)}`).join(' · ');
            const cant  = cuenta.usadas.length;
            const modo  = cuenta.manual ? 'a mano' : 'automático';
            span.innerHTML = cuenta.total > 0
                ? `<button type="button" class="nc-chip aplicada" data-clave="${clave}" title="${escapeHtml(lista)} — clic para ${ncManualPermitido ? 'cambiar' : 'ver'} las notas">
                       <i class="fas fa-receipt nc-chip-ico"></i>
                       <span class="nc-chip-txt"><b>−${formatCurrency(cuenta.total)}</b><small>${cant} nota${cant === 1 ? '' : 's'} · ${modo}</small></span>
                       <span class="nc-chip-accion">${ncManualPermitido ? '<i class="fas fa-pen"></i> Cambiar' : 'Ver'}</span>
                   </button>`
                : `<button type="button" class="nc-chip" data-clave="${clave}" title="Las notas del proveedor ya se usaron en otras cuotas marcadas">
                       <i class="fas fa-receipt nc-chip-ico"></i>
                       <span class="nc-chip-txt"><b>Sin notas aplicadas</b><small>Saldo usado en otras cuotas</small></span>
                       <span class="nc-chip-accion">Ver</span>
                   </button>`;
            valor.innerHTML = cuenta.total > 0
                ? `<s>${formatCurrency(bruto)}</s>${formatCurrency(bruto - cuenta.total)}`
                : formatCurrency(bruto);
        } else {
            const saldo = notas.reduce((s, n) => s + (Number(n.val_saldo) || 0), 0);
            span.innerHTML = `<button type="button" class="nc-chip disponible" data-clave="${clave}" title="El proveedor tiene ${notas.length} nota${notas.length === 1 ? '' : 's'} crédito por aplicar. Clic para marcar la cuota y elegirlas">
                    <i class="fas fa-receipt nc-chip-ico"></i>
                    <span class="nc-chip-txt"><b>${formatCurrency(saldo)}</b><small>disponible${notas.length === 1 ? '' : 's'} en ${notas.length} nota${notas.length === 1 ? '' : 's'}</small></span>
                    <span class="nc-chip-accion"><i class="fas fa-plus"></i> Usar</span>
                </button>`;
            valor.innerHTML = formatCurrency(bruto);
        }
    });
    // La columna de notas solo aparece si algún proveedor de la lista tiene notas
    document.getElementById('cuotas-pendientes-list')?.classList.toggle('con-nc', hayNotas);

    // Lo que se envía: solo las cuotas marcadas con notas elegidas a mano
    const marcadas = new Set([...document.querySelectorAll('.cuota-checkbox:checked')].map(cb => cb.value));
    const envio = {};
    Object.entries(ncSeleccion).forEach(([clave, notas]) => {
        if (marcadas.has(clave)) envio[clave] = { notas: notas.map(n => ({ id_devolucion: n.id_devolucion, id_conformidad: n.id_conformidad, valor: n.valor })) };
    });
    setVal('hid-notas-cuotas', Object.keys(envio).length ? JSON.stringify(envio) : '');
    return { calc, totalNc };
}

// ============================================================
// 9.1 (10-dic) VENTANA «NOTAS CRÉDITO DE LA CUOTA»
// ------------------------------------------------------------
// Una sola ventana de tamaño fijo para el nuevo cronograma y para el
// detalle (antes el editor se abría debajo de la fila y estiraba la lista).
//   · Resumen: valor de la cuota, notas aplicadas y lo que va al banco.
//   · Modo: Automático / Elegir a mano (si Parámetros lo permite).
//   · Lista: 4 notas por página (filas de alto fijo + filas vacías) y el
//     paginador en el pie.
// Los cambios son un borrador: en el nuevo cronograma «Aplicar a la cuota»
// los pasa a ncSeleccion; en el detalle «Guardar notas» los envía al servidor.
// Cancelar / X los descartan.
// ============================================================
const NC_POR_PAGINA = 4;

// m: { origen:'nuevo'|'detalle', clave, d?, notas:[{nota, disponible}], orden, valMax, elegidas, pagina }
function ncSugeridas(m) {
    const disp = {}; m.notas.forEach(x => { disp[ncId(x.nota)] = x.disponible; });
    return ncRepartir(m.notas.map(x => x.nota), m.orden, m.valMax, disp, null)
        .map(u => ({ id_devolucion: u.nota.id_devolucion, id_conformidad: u.nota.id_conformidad, valor: u.valor }));
}
function ncActuales(m)   { return m.elegidas || ncSugeridas(m); }
function ncValorDe(m, n) { const e = ncActuales(m).find(x => ncId(x) === ncId(n)); return e ? Number(e.valor) || 0 : 0; }
function ncAplicado(m)   { return ncActuales(m).reduce((s, e) => s + (Number(e.valor) || 0), 0); }

function ncPintarModal() {
    const m = ncModal;
    const cont = document.getElementById('nc-modal-editor');
    if (!m || !cont) return;
    const manual   = !!m.elegidas;
    const ordenadas = ncOrdenSugerido(m.notas.map(x => x.nota), m.orden);
    const paginas  = Math.max(1, Math.ceil(ordenadas.length / NC_POR_PAGINA));
    m.pagina       = Math.min(Math.max(1, m.pagina || 1), paginas);
    const ini      = (m.pagina - 1) * NC_POR_PAGINA;
    const pagina   = ordenadas.slice(ini, ini + NC_POR_PAGINA);

    const filas = pagina.map(n => {
        const disp   = m.notas.find(x => ncId(x.nota) === ncId(n)).disponible;
        const v      = ncValorDe(m, n);
        const propia = String(n.id_ordencompra) === String(m.orden);
        return `<label class="nc-fila${v > 0 ? ' usada' : ''}${manual ? '' : ' auto'}" data-nota="${ncId(n)}">
            <input type="checkbox" class="nc-chk" ${v > 0 ? 'checked' : ''} ${manual ? '' : 'disabled'} aria-label="Usar la nota ${escapeHtml(n.num_nota_credito)}">
            <span class="nc-info"><b>${escapeHtml(n.num_nota_credito)}${propia ? ' <span class="nc-tag">De esta orden</span>' : ''}</b>
                <small>Devolución DEV-${escapeHtml(n.id_devolucion)} · ${ncFecha(n.fec_resolucion)} · saldo ${formatCurrency(disp)}</small></span>
            <span class="nc-valor-wrap"><span class="nc-pesos" aria-hidden="true">$</span><input type="text" inputmode="numeric" maxlength="13" class="nc-valor form-input" value="${v > 0 ? formatNumero(v) : ''}" placeholder="0" ${manual && v > 0 ? '' : 'disabled'} aria-label="Valor a aplicar de ${escapeHtml(n.num_nota_credito)}"></span>
            <span class="nc-queda">${formatCurrency(disp - v)}</span>
        </label>`;
    }).join('');
    const relleno = ordenadas.length ? '<div class="nc-fila nc-relleno" aria-hidden="true"></div>'.repeat(NC_POR_PAGINA - pagina.length) : '';

    const modos = ncManualPermitido
        ? `<div class="nc-modos" role="radiogroup" aria-label="Cómo descontar las notas">
               <button type="button" class="nc-modo ${manual ? '' : 'activa'}" data-modo="A" role="radio" aria-checked="${!manual}"><i class="fas fa-wand-magic-sparkles"></i> Automático</button>
               <button type="button" class="nc-modo ${manual ? 'activa' : ''}" data-modo="M" role="radio" aria-checked="${manual}"><i class="fas fa-hand-pointer"></i> Elegir a mano</button>
           </div>`
        : `<span class="nc-modo-fijo"><i class="fas fa-wand-magic-sparkles"></i> Automático</span>`;
    const ayuda = !ncManualPermitido
        ? 'La elección manual está desactivada en Parámetros de Tesorería.'
        : manual
            ? 'Marque las notas y escriba cuánto aplicar de cada una (máximo su saldo o lo que falte de la cuota).'
            : 'Se usan primero las notas de la misma orden de compra y luego de la más antigua a la más reciente.';

    cont.innerHTML = `
        <div class="nc-resumen">
            <div><span>Valor de la cuota</span><b>${formatCurrency(m.valMax)}</b></div>
            <div class="nc-res-nc"><span>Notas crédito</span><b class="nc-total">−${formatCurrency(ncAplicado(m))}</b></div>
            <div class="nc-res-neto"><span>A pagar al banco</span><b class="nc-neto">${formatCurrency(m.valMax - ncAplicado(m))}</b></div>
        </div>
        <div class="nc-modo-barra">${modos}<span class="nc-ayuda" title="${escapeHtml(ayuda)}">${escapeHtml(ayuda)}</span></div>
        <div class="nc-lista">
            <div class="nc-fila nc-fila-cab"><span></span><span>Nota crédito</span><span class="der">Aplicar</span><span class="der">Le queda</span></div>
            ${filas || '<p class="nc-vacio"><i class="fas fa-receipt"></i>Este proveedor no tiene notas crédito por aplicar.</p>'}
            ${relleno}
        </div>`;

    const slot = document.getElementById('nc-modal-pag');
    if (slot) slot.innerHTML = htmlPaginadorModal({
        actual: m.pagina, paginas, ini, cantidad: pagina.length, total: ordenadas.length,
        nombre: 'notas', attr: 'data-nc-pag', aria: 'Páginas de notas crédito',
    });
}

// Solo los textos que cambian al escribir (no se repinta: el cursor sigue en su campo)
function ncRefrescarTextos() {
    const m = ncModal, cont = document.getElementById('nc-modal-editor');
    if (!m || !cont) return;
    cont.querySelectorAll('.nc-fila[data-nota]').forEach(f => {
        const x = m.notas.find(y => ncId(y.nota) === f.dataset.nota);
        const v = ncValorDe(m, x.nota);
        f.querySelector('.nc-queda').textContent = formatCurrency(x.disponible - v);
        f.classList.toggle('usada', v > 0);
    });
    const ap = ncAplicado(m);
    const t = cont.querySelector('.nc-total'); if (t) t.textContent = `−${formatCurrency(ap)}`;
    const n = cont.querySelector('.nc-neto');  if (n) n.textContent = formatCurrency(m.valMax - ap);
}

function formatNumero(v) { return Number(v || 0).toLocaleString('es-CO', { maximumFractionDigits: 0 }); }

function ncAbrirModal(ctx) {
    ncModal = { pagina: 1, ...ctx, elegidas: ctx.elegidas ? ctx.elegidas.map(n => ({ ...n })) : null };
    setText('nc-modal-guardar-txt', ctx.origen === 'detalle' ? 'Guardar notas' : 'Aplicar a la cuota');
    ncPintarModal();
    show('modal-nc-cuota');
}
function ncCerrarModal() {
    hide('modal-nc-cuota');
    ncModal = null;
}
function ncModalAbierto() {
    const m = document.getElementById('modal-nc-cuota');
    return !!m && !m.classList.contains('hidden');
}

// ---- Nuevo cronograma: abrir para una cuota (si no está marcada, se marca) ----
function ncAbrirEditorNuevo(clave) {
    const cb = document.querySelector(`.cuota-checkbox[value="${CSS.escape(clave)}"]`);
    if (!cb) return;
    if (!cb.checked) { cb.checked = true; updateSeleccionCuotas(); }
    const calc  = ncCalcularNuevo()[clave];
    const notas = ncNotasDe(cb.dataset.proveedor);
    // Saldo de cada nota antes de esta cuota (las cuotas de arriba ya usaron parte)
    const antes = calc ? calc.antes : Object.fromEntries(notas.map(n => [ncId(n), Number(n.val_saldo) || 0]));
    const row   = cb.closest('label');
    setText('nc-modal-titulo', `Notas crédito · Factura #${clave.split(':')[0]}, cuota ${clave.split(':')[1]}`);
    setText('nc-modal-sub', row?.querySelector('.cuota-picker-prov')?.textContent.split(' — ')[0] || 'Elija qué notas del proveedor descontar');
    ncAbrirModal({
        origen: 'nuevo', clave,
        notas: notas.map(n => ({ nota: n, disponible: antes[ncId(n)] ?? 0 })).filter(x => x.disponible > 0),
        orden: cb.dataset.orden,
        valMax: Number(cb.dataset.valor) || 0,
        elegidas: ncSeleccion[clave] || null,
    });
}

// ---- Detalle del cronograma: «Notas crédito» de una cuota sin enviar ----
function abrirCambiarNotas(d) {
    const aplicadas = (cd.nc || []).filter(a => String(a.id_factura) === String(d.id_factura) && String(a.id_cuota) === String(d.id_cuota));
    const mapa = {};
    ncNotasDe(d.id_proveedor).forEach(n => { mapa[ncId(n)] = { nota: n, disponible: Number(n.val_saldo) || 0 }; });
    aplicadas.forEach(a => {
        const id = ncId(a);
        if (!mapa[id]) mapa[id] = { nota: { ...a, id_proveedor: d.id_proveedor }, disponible: 0 };
        mapa[id].disponible += Number(a.val_aplicado) || 0;     // lo de esta cuota se libera al guardar
    });
    const manualActual = aplicadas.length && aplicadas.every(a => a.ind_modo === 'M');
    setText('nc-modal-titulo', `Notas crédito · Factura #${d.id_factura}, cuota ${d.id_cuota}`);
    setText('nc-modal-sub', d.nom_tercero || '');
    ncAbrirModal({
        origen: 'detalle', clave: `${d.id_factura}:${d.id_cuota}`, d,
        notas: Object.values(mapa),
        orden: d.id_ordencompra,
        valMax: Number(d.val_cuota) || 0,
        elegidas: manualActual ? aplicadas.map(a => ({ id_devolucion: a.id_devolucion, id_conformidad: a.id_conformidad, valor: Number(a.val_aplicado) })) : null,
    });
}

async function ncGuardarModal() {
    const m = ncModal;
    if (!m) return;
    const elegidas = m.elegidas ? m.elegidas.filter(n => Number(n.valor) > 0).map(n => ({ ...n })) : null;

    if (m.origen === 'nuevo') {
        if (elegidas) ncSeleccion[m.clave] = elegidas; else delete ncSeleccion[m.clave];
        ncCerrarModal();
        updateSeleccionCuotas();
        return;
    }

    const btn = document.getElementById('nc-modal-guardar');
    btn.disabled = true;
    const fd = new FormData();
    fd.append('btn_cambiar_notas', '1');
    fd.append('hid_nc_cronograma', m.d.id_cronograma);
    fd.append('hid_nc_factura', m.d.id_factura);
    fd.append('hid_nc_cuota', m.d.id_cuota);
    fd.append('hid_nc_modo', elegidas ? 'M' : 'A');
    fd.append('hid_nc_notas', JSON.stringify(elegidas || []));
    try {
        const r = await fetch(window.location.href, { method: 'POST', body: fd });
        let res; try { res = JSON.parse(await r.text()); } catch (e) { res = { success: false, message: 'Respuesta inválida del servidor' }; }
        if (res.success) {
            showToast(res.message, 'success');
            ncCerrarModal();
            recargarAlCerrarDetalle = true;       // cambian los saldos y el total del cronograma
            openDetailModal(cd.crono);
        } else {
            showToast(res.message || 'No se pudieron cambiar las notas', 'error');
        }
    } catch (e) {
        showToast('Error de conexión', 'error');
    } finally {
        btn.disabled = false;
    }
}

// ---- Eventos de la ventana (una sola vez: leen ncModal) ----
(function initModalNotas() {
    const cont = document.getElementById('nc-modal-editor');
    if (!cont) return;

    cont.addEventListener('click', e => {
        const modo = e.target.closest('.nc-modo');
        if (!modo || !ncModal) return;
        e.preventDefault();
        ncModal.elegidas = modo.dataset.modo === 'M' ? (ncModal.elegidas || ncSugeridas(ncModal)) : null;
        ncPintarModal();
    });
    cont.addEventListener('change', e => {
        const m = ncModal;
        if (!m || !e.target.classList.contains('nc-chk') || !m.elegidas) return;
        const fila = e.target.closest('.nc-fila');
        const x = m.notas.find(y => ncId(y.nota) === fila.dataset.nota);
        m.elegidas = m.elegidas.filter(n => ncId(n) !== fila.dataset.nota);
        if (e.target.checked) {
            const libre = Math.max(0, Math.min(x.disponible, m.valMax - ncAplicado(m)));
            if (libre <= 0) { e.target.checked = false; showToast('Las notas elegidas ya cubren toda la cuota.', 'error'); return; }
            m.elegidas.push({ id_devolucion: x.nota.id_devolucion, id_conformidad: x.nota.id_conformidad, valor: libre });
        }
        ncPintarModal();
        if (e.target.checked) cont.querySelector(`.nc-fila[data-nota="${CSS.escape(fila.dataset.nota)}"] .nc-valor`)?.select();
    });
    cont.addEventListener('input', e => {
        const m = ncModal;
        if (!m || !e.target.classList.contains('nc-valor') || !m.elegidas) return;
        const fila  = e.target.closest('.nc-fila');
        const x     = m.notas.find(y => ncId(y.nota) === fila.dataset.nota);
        const otros = m.elegidas.filter(n => ncId(n) !== fila.dataset.nota).reduce((s, n) => s + Number(n.valor), 0);
        const tope  = Math.max(0, Math.min(x.disponible, m.valMax - otros));
        let v = parseInt(e.target.value.replace(/\D/g, ''), 10) || 0;
        if (v > tope) v = tope;
        e.target.value = v ? formatNumero(v) : '';
        const elegida = m.elegidas.find(n => ncId(n) === fila.dataset.nota);
        if (elegida) elegida.valor = v;
        ncRefrescarTextos();
    });
    document.getElementById('nc-modal-pag')?.addEventListener('click', e => {
        const b = e.target.closest('[data-nc-pag]');
        if (!b || b.disabled || !ncModal) return;
        ncModal.pagina = parseInt(b.dataset.ncPag, 10) || 1;
        ncPintarModal();
    });
    document.getElementById('nc-modal-guardar')?.addEventListener('click', ncGuardarModal);
    document.getElementById('nc-modal-cancelar')?.addEventListener('click', ncCerrarModal);
    document.getElementById('nc-modal-cerrar-x')?.addEventListener('click', ncCerrarModal);
})();

// Botón de notas de una cuota del nuevo cronograma. Está dentro del <label>:
// no debe marcar ni desmarcar la cuota por su cuenta.
document.addEventListener('click', e => {
    const btn = e.target.closest('.nc-chip');
    if (!btn) return;
    e.preventDefault();
    e.stopPropagation();
    ncAbrirEditorNuevo(btn.dataset.clave);
}, true);

// Botón «Notas crédito» de una cuota en el detalle
document.addEventListener('click', e => {
    const b = e.target.closest('.btn-nc-cambiar');
    if (!b) return;
    const d = (cd.detalle || []).find(x => String(x.id_factura) === b.dataset.factura && String(x.id_cuota) === b.dataset.cuota);
    if (d) abrirCambiarNotas(d);
});
