'use strict';

// ============================================================
// 1. HELPERS GENERALES (mismos que tescxp.js)
// ============================================================
function val(id)           { return document.getElementById(id)?.value ?? ''; }
function setVal(id, value) { const el = document.getElementById(id); if (el) el.value = value ?? ''; }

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

function clearAllFieldErrors() {
    document.querySelectorAll('#pmtros-form [id^="err-"]').forEach(el => {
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
    const ico = toast.querySelector('i');
    if (ico) ico.className = type === 'error' ? 'fas fa-exclamation-circle' : 'fas fa-check-circle';
    toast.classList.remove('hidden');
    clearTimeout(toast._timer);
    toast._timer = setTimeout(() => toast.classList.add('hidden'), 3500);
}

// ============================================================
// 2. ESTADO DEL FORMULARIO (cambios sin guardar)
// ============================================================
// (01-dic) El monto se compara por el campo oculto (solo dígitos), no por el visible con puntos
const CAMPOS      = ['diapago1', 'diapago2', 'diapago3', 'min-reembolso-val', 'nc-manual-val'];
const CAMPOS_DIA  = ['diapago1', 'diapago2', 'diapago3'];
const MAX_DIAS    = 3;
const NOMBRES_DIA = { 1: 'Lunes', 2: 'Martes', 3: 'Miércoles', 4: 'Jueves', 5: 'Viernes', 6: 'Sábado' };

let snapshotInicial = {};

function leerFormulario() {
    const datos = {};
    CAMPOS.forEach(id => { datos[id] = val(id); });
    return datos;
}

function tomarSnapshot() {
    snapshotInicial = leerFormulario();
    marcarEstado();
}

function hayCambios() {
    const actual = leerFormulario();
    return CAMPOS.some(id => actual[id] !== snapshotInicial[id]);
}

function marcarEstado() {
    const sucio = hayCambios();
    const ind   = document.getElementById('pmt-chg-ind');
    const btn   = document.getElementById('btn-guardar-pmtros');
    if (ind) ind.classList.toggle('visible', sucio);
    if (btn) btn.disabled = !sucio;
}

// ============================================================
// 3. DÍAS DE PAGO: los campos ocultos son la fuente de verdad
// ============================================================
function leerDias() {
    return CAMPOS_DIA
        .map(id => parseInt(val(id), 10))
        .filter(n => !isNaN(n));
}

// Escribe los días en los campos ocultos, ordenados y sin duplicados
function escribirDias(dias) {
    const ordenados = [...new Set(dias)].sort((a, b) => a - b);
    CAMPOS_DIA.forEach((id, i) => setVal(id, ordenados[i] ?? ''));
}

function updateWeekStrip() {
    const seleccionados = leerDias().sort((a, b) => a - b);
    const lleno = seleccionados.length >= MAX_DIAS;

    const strip = document.getElementById('week-strip');
    if (strip) strip.classList.toggle('full', lleno);

    document.querySelectorAll('#week-strip .week-day').forEach(dayEl => {
        const dia    = parseInt(dayEl.dataset.dia, 10);
        const activo = seleccionados.includes(dia);
        dayEl.classList.toggle('active', activo);
        dayEl.setAttribute('aria-pressed', activo ? 'true' : 'false');
    });

    const contador = document.getElementById('week-count');
    if (contador) {
        contador.textContent = `${seleccionados.length} de ${MAX_DIAS}`;
        contador.classList.toggle('complete', lleno);
    }

    const kpiDias = document.getElementById('kpi-dias');
    if (kpiDias) kpiDias.textContent = `${seleccionados.length}/${MAX_DIAS}`;

    const kpiNombres = document.getElementById('kpi-dias-nombres');
    if (kpiNombres) {
        kpiNombres.textContent = seleccionados.length
            ? seleccionados.map(n => NOMBRES_DIA[n]).join(' · ')
            : 'Sin definir';
    }

    // (01-dic) Mini semana de la tarjeta de resumen
    document.querySelectorAll('#kpi-semana .pmt-cc-week-day').forEach(el => {
        el.classList.toggle('on', seleccionados.includes(parseInt(el.dataset.dia, 10)));
    });

    renderProximasFechas(seleccionados);
}

// ============================================================
// 3.1 (01-dic) PRÓXIMAS FECHAS DE PAGO
// ------------------------------------------------------------
// Misma regla de Cronograma de pagos: se programa desde hoy, solo en los
// días de pago y nunca en un festivo. Los festivos (próximos 6 meses) los
// inyecta pmtros_tescxp.php en festivosPmt. Se recalcula al marcar o
// desmarcar un día, antes de guardar, para ver el efecto del cambio.
// ============================================================
const PROXIMAS_FECHAS = 6;
const DIA_CORTO = ['Dom', 'Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb'];
const DIA_LARGO = ['domingo', 'lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado'];
const MES_CORTO = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
const MES_LARGO = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'];

function escapeHtml(str) {
    return String(str ?? '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
        .replace(/"/g, '&quot;').replace(/'/g, '&#039;');
}

// Fecha local en 'YYYY-MM-DD' (toISOString usa UTC: en la noche de Colombia daría el día siguiente)
function isoLocal(f) {
    return `${f.getFullYear()}-${String(f.getMonth() + 1).padStart(2, '0')}-${String(f.getDate()).padStart(2, '0')}`;
}

function festivos() {
    return (typeof festivosPmt !== 'undefined' && festivosPmt) ? festivosPmt : {};
}

// Próximas fechas (desde hoy) que caen en los días elegidos. Incluye las que son
// festivo, marcadas, para avisar que ese día no se podrá programar.
function proximasFechas(dias, cuantas) {
    const out = [];
    if (!dias.length) return out;
    const f = new Date();
    f.setHours(0, 0, 0, 0);
    for (let i = 0; i < 120 && out.length < cuantas; i++) {
        const js  = f.getDay();                 // 0 = domingo
        const dia = js === 0 ? 7 : js;          // 1 = lunes ... 7 = domingo
        if (dias.includes(dia)) {
            const iso = isoLocal(f);
            out.push({ fecha: new Date(f), iso, festivo: festivos()[iso] || null });
        }
        f.setDate(f.getDate() + 1);
    }
    return out;
}

function esHoy(fecha) { return isoLocal(fecha) === isoLocal(new Date()); }

// Calendario de las próximas 2 semanas, en 6 columnas (lunes a sábado) que
// quedan justo debajo de las fichas de los días. Cada celda es una fecha:
//   pago     → día elegido, desde hoy y no festivo (se podrá programar)
//   festivo  → día elegido que cae en festivo (no se podrá programar)
//   pasado   → ya pasó esta semana
//   (sin clase) → no es día de pago
function renderCalendario(dias) {
    const grid = document.getElementById('pmt-cal-grid');
    if (!grid) return;
    const hoy = new Date(); hoy.setHours(0, 0, 0, 0);
    const lunes = new Date(hoy);
    const js = hoy.getDay();                           // 0 = domingo
    lunes.setDate(hoy.getDate() - (js === 0 ? 6 : js - 1));
    if (js === 0) lunes.setDate(lunes.getDate() + 7);  // domingo: arranca la semana que viene

    let html = '';
    for (let semana = 0; semana < 2; semana++) {
        for (let d = 0; d < 6; d++) {                  // lunes (0) a sábado (5)
            const f = new Date(lunes);
            f.setDate(lunes.getDate() + semana * 7 + d);
            const iso     = isoLocal(f);
            const festivo = festivos()[iso] || null;
            const esPago  = dias.includes(d + 1);
            const pasado  = f < hoy;
            const clases  = ['pmt-cal-dia'];
            let titulo    = `${DIA_LARGO[f.getDay()]} ${f.getDate()} de ${MES_LARGO[f.getMonth()]}`;
            if (pasado)                 { clases.push('pasado');  titulo += ' · ya pasó'; }
            else if (esPago && festivo) { clases.push('festivo'); titulo += ` · festivo (${festivo}): no se pueden programar pagos`; }
            else if (esPago)            { clases.push('pago');    titulo += ' · se pueden programar pagos'; }
            else if (festivo)           { clases.push('festivo-libre'); titulo += ` · festivo (${festivo})`; }
            else                        { titulo += ' · no es día de pago'; }
            if (iso === isoLocal(hoy)) clases.push('hoy');
            html += `<span class="${clases.join(' ')}" title="${escapeHtml(titulo)}">`
                  + `${iso === isoLocal(hoy) ? '<small>Hoy</small>' : ''}<b>${f.getDate()}</b> ${MES_CORTO[f.getMonth()]}`
                  + `${esPago && festivo && !pasado ? ' <i class="fas fa-flag"></i>' : ''}</span>`;
        }
    }
    grid.innerHTML = html;
}

function renderProximasFechas(dias) {
    const nota = document.getElementById('pmt-proximas-nota');
    const kpi  = document.getElementById('kpi-proximo');
    const fechas = proximasFechas(dias, PROXIMAS_FECHAS);

    // Tarjeta de resumen: el próximo día en que SÍ se puede programar (no festivo)
    const proximo = fechas.find(x => !x.festivo);
    if (kpi) {
        kpi.innerHTML = proximo
            ? `<i class="fas fa-calendar-day"></i><span>Próximo pago: <b>${esHoy(proximo.fecha) ? 'hoy, ' : ''}${DIA_LARGO[proximo.fecha.getDay()]} ${proximo.fecha.getDate()} de ${MES_LARGO[proximo.fecha.getMonth()]}</b></span>`
            : '';
    }

    renderCalendario(dias);

    if (!nota) return;
    // Nota (una línea): festivos en día de pago dentro del calendario, o cuántos días faltan
    const hasta = new Date(); hasta.setDate(hasta.getDate() + 14);
    const fest  = fechas.filter(x => x.festivo && x.fecha <= hasta);
    if (!dias.length) {
        nota.className = 'pmt-proximas-nota';
        nota.textContent = 'Elija los días de pago: en el calendario verá en qué fechas se podrán programar pagos.';
    } else if (fest.length) {
        const m = fest.map(x => `${DIA_LARGO[x.fecha.getDay()]} ${x.fecha.getDate()} de ${MES_LARGO[x.fecha.getMonth()]} (${escapeHtml(x.festivo)})`).join(', ');
        nota.className = 'pmt-proximas-nota aviso';
        nota.innerHTML = `<i class="fas fa-flag"></i><span>Festivo: ${m}. Ese día no se podrán programar pagos.</span>`;
    } else if (dias.length < MAX_DIAS) {
        const faltan = MAX_DIAS - dias.length;
        nota.className = 'pmt-proximas-nota';
        nota.textContent = `Falta${faltan === 1 ? '' : 'n'} ${faltan} día${faltan === 1 ? '' : 's'} por elegir.`;
    } else {
        nota.className = 'pmt-proximas-nota';
        nota.textContent = '';
    }
}

// ============================================================
// 3.2 (01-dic) MONTO CON PUNTOS DE MILES
// El campo visible muestra 500.000; el oculto (txt_min_reembolso) guarda
// solo los dígitos, que es lo que valida y recibe el servidor.
// ============================================================
const MAX_DIGITOS_REEMBOLSO = 8;   // hasta 99.999.999 (misma regla del servidor)

function formatoMiles(digitos) {
    return digitos ? Number(digitos).toLocaleString('es-CO') : '';
}

function pintarReembolso() {
    setVal('min-reembolso', formatoMiles(val('min-reembolso-val')));
}

function onInputReembolso(e) {
    const campo   = e.target;
    const digitos = campo.value.replace(/\D/g, '').replace(/^0+(?=\d)/, '').slice(0, MAX_DIGITOS_REEMBOLSO);
    setVal('min-reembolso-val', digitos);
    campo.value = formatoMiles(digitos);
    marcarEstado();
}

function toggleDia(dia) {
    const dias = leerDias();
    const idx  = dias.indexOf(dia);

    if (idx >= 0) {
        dias.splice(idx, 1);
    } else {
        if (dias.length >= MAX_DIAS) {
            showFieldError('err-dias', `Solo puede seleccionar ${MAX_DIAS} días. Quite uno para elegir otro.`);
            return;
        }
        dias.push(dia);
    }

    escribirDias(dias);
    updateWeekStrip();
    marcarEstado();
}

// ============================================================
// 4. INICIALIZACIÓN
// ============================================================
document.addEventListener('DOMContentLoaded', initPmtrosModule);

function initPmtrosModule() {
    const form = document.getElementById('pmtros-form');
    if (!form) return;   // La página se cargó sin empresa configurada

    // Normaliza el orden de los días guardados antes de tomar el snapshot,
    // para que reordenarlos no cuente como un cambio.
    escribirDias(leerDias());
    tomarSnapshot();
    updateWeekStrip();

    document.querySelectorAll('#week-strip .week-day').forEach(dayEl => {
        dayEl.addEventListener('click', () => toggleDia(parseInt(dayEl.dataset.dia, 10)));
    });

    document.getElementById('min-reembolso')?.addEventListener('input', onInputReembolso);

    // (09-dic) Interruptor de notas crédito: el campo oculto lleva 1/0 al servidor
    document.getElementById('chk-nc-manual')?.addEventListener('change', e => {
        setVal('nc-manual-val', e.target.checked ? '1' : '0');
        marcarEstado();
    });

    // ---------- RESTABLECER ----------
    document.getElementById('btn-reset-pmtros')?.addEventListener('click', () => {
        CAMPOS.forEach(id => setVal(id, snapshotInicial[id]));
        pintarReembolso();
        const chkNc = document.getElementById('chk-nc-manual');
        if (chkNc) chkNc.checked = val('nc-manual-val') === '1';
        clearAllFieldErrors();
        updateWeekStrip();
        marcarEstado();
    });

    // ---------- GUARDAR ----------
    document.getElementById('btn-guardar-pmtros')?.addEventListener('click', async function () {
        const btn = this;
        clearAllFieldErrors();

        // Validación rápida en el cliente
        if (leerDias().length !== MAX_DIAS) {
            showFieldError('err-dias', `Seleccione exactamente ${MAX_DIAS} días de pago.`);
            return;
        }

        btn.disabled = true;
        const htmlOriginal = btn.innerHTML;
        btn.innerHTML = '<i class="fas fa-spinner fa-spin"></i> Guardando...';

        try {
            const response = await fetch(window.location.href, {
                method: 'POST',
                body: new FormData(form)
            });
            const text = await response.text();
            let result;
            try { result = JSON.parse(text); }
            catch (e) { result = { success: false, message: 'Respuesta inválida del servidor' }; }

            if (result.success) {
                showToast(result.message, 'success');
                setVal('hid-existe', '1');

                // KPI: estado
                const kpiEstado = document.getElementById('kpi-estado');
                if (kpiEstado) kpiEstado.textContent = 'Configurada';

                const iconEstado = document.getElementById('stat-estado-icon');
                if (iconEstado) {
                    iconEstado.classList.remove('amber', 'yellow');
                    iconEstado.classList.add('green');
                    iconEstado.innerHTML = '<i class="fas fa-check-circle"></i>';
                    iconEstado.parentElement?.classList.replace('pend', 'ok');
                }

                // KPI: reembolso
                const reembolso = parseFloat(val('min-reembolso-val')) || 0;
                const kpiReembolso = document.getElementById('kpi-reembolso');
                if (kpiReembolso) kpiReembolso.textContent = '$' + reembolso.toLocaleString('es-CO');

                tomarSnapshot();   // el estado guardado pasa a ser el nuevo punto de partida
            } else if (result.errors && Object.keys(result.errors).length > 0) {
                Object.entries(result.errors).forEach(([spanId, mensaje]) => {
                    // Los errores de los tres días se muestran en un único mensaje bajo la semana
                    const destino = spanId.startsWith('err-diapago') ? 'err-dias' : spanId;
                    showFieldError(destino, mensaje);
                });
            } else {
                showToast(result.message || 'Error al guardar', 'error');
            }
        } catch (err) {
            showToast('Error de conexión', 'error');
        } finally {
            btn.innerHTML = htmlOriginal;
            marcarEstado();
        }
    });
}

// ============================================================
// 5. (04-dic) PESTAÑAS General / Cuentas PUC
// ============================================================
function mostrarPestanaPmt(nombre, enfocar = false) {
    document.querySelectorAll('#mod-pmtros-tescxp [data-pmt-tab]').forEach(tab => {
        const activa = tab.dataset.pmtTab === nombre;
        tab.classList.toggle('activa', activa);
        tab.setAttribute('aria-selected', activa ? 'true' : 'false');
        tab.tabIndex = activa ? 0 : -1;
        const panel = document.getElementById(tab.getAttribute('aria-controls'));
        if (panel) panel.hidden = !activa;
        if (activa && enfocar) tab.focus();
    });
}

function initPestanasPmt() {
    const tabs = [...document.querySelectorAll('#mod-pmtros-tescxp [data-pmt-tab]')];
    tabs.forEach((tab, i) => {
        tab.addEventListener('click', () => mostrarPestanaPmt(tab.dataset.pmtTab));
        // Teclado: flechas izquierda/derecha entre pestañas
        tab.addEventListener('keydown', e => {
            if (e.key !== 'ArrowRight' && e.key !== 'ArrowLeft') return;
            e.preventDefault();
            const sig = tabs[(i + (e.key === 'ArrowRight' ? 1 : tabs.length - 1)) % tabs.length];
            mostrarPestanaPmt(sig.dataset.pmtTab, true);
        });
    });
    // Llegar con #cuentas en la dirección abre la pestaña (lo usa el aviso de la pantalla de comprobantes)
    if (window.location.hash === '#cuentas') mostrarPestanaPmt('cuentas');
}

// ============================================================
// 6. (04-dic) CUENTAS PUC DE LOS COMPROBANTES DE PAGO
// Cada <select> guarda en data-inicial lo que está en la base.
// ============================================================
const ctaSelects   = () => [...document.querySelectorAll('#pmt-form-cuentas select[data-pmt-cuenta]')];
const bancoSelects = () => [...document.querySelectorAll('#pmt-form-cuentas select[data-pmt-banco]')];
const errorDe = el => el.matches('[data-pmt-cuenta]') ? 'err-tcx-cta-' + el.id.replace('pmt-cta-', '')
                     : 'err-tcx-banco-' + el.id.replace('pmt-banco-', '');

function limpiarErrorCta(id) {
    const el = document.getElementById(id);
    if (!el) return;
    ocultarFieldError(el, true);
}

function hayCambiosCuentas() {
    return [...ctaSelects(), ...bancoSelects()].some(sel => sel.value !== (sel.dataset.inicial || ''));
}

function marcarCambiadoCuentas() {
    const cambio = hayCambiosCuentas();
    document.getElementById('pmt-cta-chg-ind')?.classList.toggle('visible', cambio);
    const btn = document.getElementById('pmt-cta-btn-save');
    if (btn) btn.disabled = !cambio;
}

function descartarCuentas() {
    [...ctaSelects(), ...bancoSelects()].forEach(sel => { sel.value = sel.dataset.inicial || ''; limpiarErrorCta(errorDe(sel)); });
    marcarCambiadoCuentas();
}

// Tarjeta resumen y número de la pestaña: cuántas cuentas faltan
function actualizarResumenCuentas(cuentas) {
    const total = Object.keys(cuentas).length;
    const configuradas = Object.values(cuentas).filter(v => v !== null && v !== '').length;
    const faltan = total - configuradas;
    const txt   = document.getElementById('stat-cuentas');
    const wrap  = document.getElementById('stat-cuentas-wrap');
    const ico   = document.getElementById('stat-cuentas-ico');
    const aviso = document.getElementById('pmt-tab-aviso');
    if (txt)  txt.textContent = `${configuradas} de ${total} configuradas`;
    if (wrap) { wrap.classList.toggle('ok', faltan === 0); wrap.classList.toggle('pend', faltan > 0); }
    if (ico)  { ico.classList.toggle('fa-check-circle', faltan === 0); ico.classList.toggle('fa-exclamation-triangle', faltan > 0); }
    if (aviso) { aviso.textContent = faltan; aviso.hidden = faltan === 0; }
}

// Quita la opción «ya no se puede usar» cuando lo guardado ya es otra cuenta
function quitarOpcionVieja(sel, guardada) {
    [...sel.options].forEach(op => {
        if (op.value === '' || op.value === guardada) return;
        if (/ya no se puede usar\)$/.test(op.text.trim())) op.remove();
    });
}

async function guardarCuentas() {
    [...ctaSelects(), ...bancoSelects()].forEach(sel => limpiarErrorCta(errorDe(sel)));

    const btn = document.getElementById('pmt-cta-btn-save');
    const htmlOriginal = btn?.innerHTML;
    if (btn) { btn.disabled = true; btn.innerHTML = '<i class="fas fa-spinner fa-spin"></i> Guardando...'; }

    try {
        const res  = await fetch(window.location.href, { method: 'POST', body: new FormData(document.getElementById('pmt-form-cuentas')) });
        const text = await res.text();
        let result;
        try { result = JSON.parse(text); }
        catch { result = { success: false, message: 'Respuesta inválida del servidor' }; }

        if (result.success) {
            showToast(result.message, 'success');
            ctaSelects().forEach(sel => {
                const guardada = result.cuentas?.[sel.id.replace('pmt-cta-', '')] ?? '';
                sel.dataset.inicial = guardada || '';
                quitarOpcionVieja(sel, guardada);
            });
            bancoSelects().forEach(sel => {
                const guardada = result.bancos?.[sel.id.replace('pmt-banco-', '')] ?? '';
                sel.dataset.inicial = guardada || '';
                quitarOpcionVieja(sel, guardada);
            });
            actualizarResumenCuentas(result.cuentas || {});
        } else if (result.errors && Object.keys(result.errors).length) {
            Object.entries(result.errors).forEach(([id, msg]) => showFieldError(id, msg, 9000));
        } else {
            showToast(result.message || 'No se pudieron guardar las cuentas.', 'error');
        }
    } catch (err) {
        console.error(err);
        showToast('Error de conexión', 'error');
    } finally {
        if (btn) btn.innerHTML = htmlOriginal;
        marcarCambiadoCuentas();
    }
}

function initCuentasPmt() {
    if (!document.getElementById('pmt-form-cuentas')) return;
    initPestanasPmt();
    [...ctaSelects(), ...bancoSelects()].forEach(el => {
        el.addEventListener('change', () => { limpiarErrorCta(errorDe(el)); marcarCambiadoCuentas(); });
    });
    document.getElementById('pmt-cta-btn-save')?.addEventListener('click', guardarCuentas);
    document.getElementById('pmt-cta-btn-reset')?.addEventListener('click', descartarCuentas);
    marcarCambiadoCuentas();
}

document.addEventListener('DOMContentLoaded', initCuentasPmt);