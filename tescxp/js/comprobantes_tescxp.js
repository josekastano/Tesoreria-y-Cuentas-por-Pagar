/* ==========================================================
   TESORERÍA — COMPROBANTES CONTABLES (04-dic-2026)
   Pantalla: modules/tescxp/comprobantes_tescxp.php
   Tomada de Compras (comprobantes_compro.js) con el prefijo cpt-.
   Un comprobante = un lote de pagos aprobados por el banco (PAG-<archivo>-<lote>).
   Estados: PENDIENTE · ENVIADO · RECHAZADO · REVERTIDO (no se anulan)
   ========================================================== */
(function () {
    'use strict';

    const ESTADOS = {
        PENDIENTE: { label: 'Pendiente', cls: 'pendiente' },
        RECHAZADO: { label: 'Rechazado', cls: 'rechazado' },
        ENVIADO:   { label: 'Enviado',   cls: 'enviado'   },
        REVERTIDO: { label: 'Revertido', cls: 'revertido' },
    };
    const PAGOS = { CXP: 'Pago a proveedores', NOM: 'Pago de nómina', INV: 'Pago a inversores' };
    const ICONOS = { CXP: 'fa-truck', NOM: 'fa-users', INV: 'fa-hand-holding-dollar' };
    const RESULTADOS = {
        ENVIADO:       { label: 'Enviado',          cls: 'enviado'   },
        RECHAZADO:     { label: 'Rechazado',        cls: 'rechazado' },
        FUERA_PERIODO: { label: 'Fuera de período', cls: 'fuera'     },
    };

    const STATE = { datos: [], abierto: null };
    let pag = null;      // paginador compartido (ErpPaginador)
    let orden = null;    // orden por columna (ErpOrden)

    // ------------------------------------------------------------
    // UTILIDADES
    // ------------------------------------------------------------
    const $ = id => document.getElementById(id);
    const esVerdad = v => v === true || v === 't' || v === 'true' || v === 1;
    const clave = c => `${Number(c.num_comprobante)}-${Number(c.id_tipcomprobante)}`;
    const norm = t => window.erpNormalizar ? window.erpNormalizar(t) : String(t ?? '').normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase().trim();

    function escapeHtml(str) {
        if (str === null || str === undefined) return '';
        return String(str).replace(/[&<>"']/g, m => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[m]));
    }
    function pesos(n) {
        return '$' + Math.round(Number(n) || 0).toString().replace(/\B(?=(\d{3})+(?!\d))/g, '.');
    }
    function lineasDe(c) {
        if (Array.isArray(c.lineas)) return c.lineas;
        try { return JSON.parse(c.lineas || '[]') || []; } catch { return []; }
    }
    function showToast(msg, tipo = 'success') {
        const t = $('toast'), s = $('toast-message');
        if (t && t.parentElement !== document.body) document.body.appendChild(t);
        if (!t || !s) return;
        s.textContent = msg;
        t.classList.toggle('toast-error', tipo === 'error');
        t.classList.remove('hidden');
        clearTimeout(t._timer);
        t._timer = setTimeout(() => t.classList.add('hidden'), 4200);
    }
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
    function showFieldError(id, msg) {
        const el = $(id);
        if (el) mostrarFieldError(el, msg, 4000);
    }
    function clearErrors(scope) {
        (scope || document).querySelectorAll('.field-error').forEach(el => ocultarFieldError(el, true));
    }
    function estadoBadge(c) {
        const info = ESTADOS[c.ind_estado] || { label: c.ind_estado, cls: 'anulado' };
        return `<span class="cpt-badge cpt-${info.cls}">${info.label}</span>`;
    }
    const fuera = c => esVerdad(c.ind_fuera_periodo);
    const porEnviar = c => c.ind_estado === 'PENDIENTE' || c.ind_estado === 'RECHAZADO';

    async function post(datos) {
        const fd = new FormData();
        Object.entries(datos).forEach(([k, v]) => fd.append(k, v ?? ''));
        const res = await fetch(window.location.href, { method: 'POST', body: fd });
        const txt = await res.text();
        try { return JSON.parse(txt); }
        catch { return { success: false, message: 'El servidor devolvió una respuesta inválida.' }; }
    }
    async function conBoton(btn, fn) {
        if (!btn || btn.disabled) return;
        btn.disabled = true;
        try { await fn(); }
        catch (err) { console.error(err); showToast('Error de conexión. Intente de nuevo.', 'error'); }
        finally { btn.disabled = false; }
    }

    // ------------------------------------------------------------
    // LISTADO
    // ------------------------------------------------------------
    function renderKpis() {
        const pend = STATE.datos.filter(c => porEnviar(c) && !fuera(c));
        const env  = STATE.datos.filter(c => c.ind_estado === 'ENVIADO');
        $('kpi-pendientes').textContent       = pend.length;
        $('kpi-pendientes-valor').textContent = pesos(pend.reduce((a, c) => a + Number(c.total_debe), 0)) + ' por enviar';
        $('kpi-rechazados').textContent       = STATE.datos.filter(c => c.ind_estado === 'RECHAZADO').length;
        $('kpi-fuera').textContent            = STATE.datos.filter(c => porEnviar(c) && fuera(c)).length;
        $('kpi-enviados').textContent         = env.length;
        $('kpi-enviados-valor').textContent   = pesos(env.reduce((a, c) => a + Number(c.total_debe), 0)) + ' recibidos';
        $('cpt-cnt-porenviar').textContent = STATE.datos.filter(porEnviar).length;
        $('cpt-cnt-ENVIADO').textContent   = env.length;
        $('cpt-cnt-cerrados').textContent  = STATE.datos.filter(c => c.ind_estado === 'REVERTIDO').length;
        $('cpt-cnt-all').textContent       = STATE.datos.length;
        renderDevueltos();
    }

    // Aviso: comprobantes que Contabilidad devolvió y que aún no tienen uno nuevo vigente
    function renderDevueltos() {
        const caja = $('cpt-devuelto');
        if (!caja) return;
        // Por documento, solo cuenta su comprobante más reciente (los datos llegan del más nuevo al más viejo)
        const ultimo = new Map();
        STATE.datos.forEach(c => { if (!ultimo.has(c.val_doc_origen)) ultimo.set(c.val_doc_origen, c); });
        const docs = [...ultimo.values()]
            .filter(c => c.ind_estado === 'REVERTIDO' && String(c.txt_motivo || '').startsWith('Devuelto por Contabilidad'))
            .map(c => c.val_doc_origen);
        caja.classList.toggle('hidden', docs.length === 0);
        if (!docs.length) return;
        const lista = docs.slice(0, 4).map(escapeHtml).join(', ') + (docs.length > 4 ? ` y ${docs.length - 4} más` : '');
        $('cpt-devuelto-texto').innerHTML = docs.length === 1
            ? `Contabilidad devolvió <b>${lista}</b>. Revise el motivo en «Revertidos» y genérelo de nuevo para reenviarlo.`
            : `Contabilidad devolvió <b>${docs.length}</b> comprobantes (${lista}). Revise el motivo en «Revertidos» y genérelos de nuevo para reenviarlos.`;
    }

    const hayFiltros = () => ($('cpt-search').value || '').trim() !== ''
        || $('cpt-filtro-estado').value !== 'porenviar' || $('cpt-filtro-tipo').value !== 'all';

    function coincideEstado(c, est) {
        if (est === 'all') return true;
        if (est === 'porenviar') return porEnviar(c);
        if (est === 'cerrados') return c.ind_estado === 'REVERTIDO';
        return c.ind_estado === est;
    }

    // Flujo de la guía: filtrar → contar → ordenar → paginar → pintar
    function renderTabla() {
        const q = norm($('cpt-search').value);
        const est = $('cpt-filtro-estado').value;
        const tipo = $('cpt-filtro-tipo').value;
        let filas = STATE.datos.filter(c => {
            if (!coincideEstado(c, est)) return false;
            if (tipo !== 'all' && c.tip_pago !== tipo) return false;
            if (!q) return true;
            const texto = [c.val_doc_origen, 'archivo ' + Number(c.id_archivo_plano), c.nom_archivo, c.val_beneficiario,
                           c.num_oficial_contab, c.val_concepto, PAGOS[c.tip_pago]].join(' ');
            return norm(texto).includes(q);
        });
        $('cpt-count').textContent = `${filas.length} resultado${filas.length === 1 ? '' : 's'}`;
        $('cpt-clear-filters').hidden = !hayFiltros();
        filas = pag ? pag.paginar(orden ? orden.ordenar(filas) : filas) : filas;

        const tbody = $('cpt-tbody');
        if (!filas.length) {
            const conFiltro = STATE.datos.length > 0;
            tbody.innerHTML = `<tr><td colspan="7"><div class="empty-state"><i class="fas ${conFiltro ? 'fa-filter' : 'fa-book'}"></i>
                <p>${conFiltro ? 'Ningún comprobante coincide con los filtros' : 'Todavía no hay comprobantes'}</p>
                <span>${conFiltro ? 'Cambie la búsqueda o use «Limpiar»' : 'Se generan solos cuando el banco aprueba pagos (Historial de pagos › Importar respuesta del banco)'}</span></div></td></tr>`;
            return;
        }
        tbody.innerHTML = filas.map(c => {
            const k = clave(c);
            const tipoTxt = PAGOS[c.tip_pago] || '';
            let contab = '<span class="cpt-muted">—</span>';
            if (c.ind_estado === 'ENVIADO' || c.ind_estado === 'REVERTIDO') {
                contab = `<span class="tcx-fuerte">N.° ${escapeHtml(c.num_oficial_contab)}</span><span class="tcx-sub">${escapeHtml(String(c.fec_envio || '').slice(0, 10))}</span>`;
            } else if (porEnviar(c) && fuera(c)) {
                contab = '<span class="cpt-badge cpt-fuera">Fuera de período</span>';
            }
            const motivo = (c.ind_estado === 'RECHAZADO' && c.txt_motivo)
                ? `<small class="cpt-motivo" title="${escapeHtml(c.txt_motivo)}">${escapeHtml(c.txt_motivo)}</small>` : '';
            return `<tr data-fila-abre data-clave="${k}" tabindex="0" aria-label="Ver el comprobante ${escapeHtml(c.val_doc_origen)}">
                <td class="tcx-num"><span class="tcx-fuerte">${escapeHtml(c.val_doc_origen)}</span><span class="tcx-sub">${tipoTxt} · N.° ${Number(c.num_comprobante)}</span></td>
                <td class="tcx-num cpt-fecha">${escapeHtml(c.fecha_comprobante)}</td>
                <td><span class="tcx-fuerte">${escapeHtml(c.val_beneficiario)}</span><span class="tcx-sub">${Number(c.cant_pagos)} pago${Number(c.cant_pagos) === 1 ? '' : 's'} · archivo #${Number(c.id_archivo_plano)}</span></td>
                <td class="text-right tcx-num">${pesos(c.total_debe)}</td>
                <td>${estadoBadge(c)}${motivo}</td>
                <td class="tcx-num">${contab}</td>
                <td class="col-acciones"><button type="button" class="btn-icon-sm" data-cpt-abrir="${k}" title="Ver asiento" aria-label="Ver el comprobante ${escapeHtml(c.val_doc_origen)}"><i class="fas fa-eye"></i></button></td>
            </tr>`;
        }).join('');
    }
    function aplicarFiltros() { pag && pag.inicio(); renderTabla(); }

    async function recargar() {
        const r = await post({ btn_listar: '1' });
        if (!r.success) { showToast(r.message || 'No se pudo actualizar la lista.', 'error'); return; }
        if (r.devueltos > 0) {
            showToast(`Contabilidad devolvió ${r.devueltos} ${r.devueltos === 1 ? 'comprobante' : 'comprobantes'}: quedaron revertidos.`, 'error');
        }
        STATE.datos = r.comprobantes || [];
        renderKpis();
        renderTabla();
        if (STATE.abierto && !$('cpt-modal').classList.contains('hidden')) abrirDetalle(STATE.abierto);
    }

    // ------------------------------------------------------------
    // DETALLE
    // ------------------------------------------------------------
    function cabeceraHtml(c) {
        const pagoTxt = PAGOS[c.tip_pago] || '';
        const origen = `Archivo plano #${Number(c.id_archivo_plano)} (${c.nom_archivo || ''}) · lote ${Number(c.num_lote)} · cuenta ${c.cta_empresa || ''}`;
        return `
        <div class="ficha-perfil">
            <div class="ficha-avatar ficha-icono"><i class="fas ${ICONOS[c.tip_pago] || 'fa-money-check-dollar'}"></i></div>
            <div class="ficha-info">
                <h3>${escapeHtml(c.val_doc_origen)} · ${escapeHtml(c.val_beneficiario)}</h3>
                <div class="ficha-meta">${escapeHtml(origen)} · Fecha contable ${escapeHtml(c.fecha_comprobante)}</div>
                <div class="ficha-etiquetas">${estadoBadge(c)}<span class="ficha-tag"><i class="fas fa-book"></i> Tipo ${Number(c.id_tipcomprobante)} · ${escapeHtml(c.nom_tipcomprobante || pagoTxt)}</span>
                    <span class="ficha-tag"><i class="fas ${ICONOS[c.tip_pago] || 'fa-money-check-dollar'}"></i> ${escapeHtml(pagoTxt)}</span>
                    ${porEnviar(c) && fuera(c) ? '<span class="cpt-badge cpt-fuera">Fuera de período</span>' : ''}</div>
            </div>
            <div class="ficha-total"><small>Salió del banco</small><b>${pesos(c.total_debe)}</b><em>Débitos = créditos</em></div>
        </div>`;
    }

    function infoHtml(c) {
        const fila = (lbl, val) => `<div class="ficha-fila"><span>${lbl}</span><b>${val}</b></div>`;
        let contab = '';
        if (c.ind_estado === 'ENVIADO' || c.ind_estado === 'REVERTIDO') {
            contab = fila('N.° oficial', escapeHtml(c.num_oficial_contab)) + fila('N.° interno', escapeHtml(c.num_comp_contab))
                   + fila('Enviado', `${escapeHtml(c.fec_envio)} · ${escapeHtml(c.usuario_envio)}`);
        } else if (porEnviar(c)) {
            contab = `<p class="ficha-texto">${fuera(c)
                ? 'Su fecha está en un período que Contabilidad ya no recibe. Para enviarlo, anúlelo y genérelo de nuevo (queda con la fecha de hoy).'
                : 'Aún no está en Contabilidad: se envía con el botón «Enviar a Contabilidad».'}</p>`;
        } else {
            contab = '<p class="ficha-texto">No está en Contabilidad.</p>';
        }
        let motivo = '';
        if (c.txt_motivo && ['RECHAZADO', 'REVERTIDO'].includes(c.ind_estado)) {
            const titulo = { RECHAZADO: 'Motivo del rechazo de Contabilidad', REVERTIDO: 'Motivo de la reversión' }[c.ind_estado];
            motivo = `<p class="ficha-texto cpt-motivo-caja cpt-motivo-${c.ind_estado.toLowerCase()}"><b>${titulo}:</b> ${escapeHtml(c.txt_motivo)}</p>`;
        }
        return `<section class="ficha-sec"><h4><i class="fas fa-building-columns"></i> Contabilidad</h4>${contab}${motivo}</section>
                <section class="ficha-sec"><h4><i class="fas fa-clipboard-list"></i> Registro</h4>
                    ${fila('Concepto', escapeHtml(c.val_concepto))}
                    ${fila('Pagos del lote', `${Number(c.cant_pagos)} aprobado${Number(c.cant_pagos) === 1 ? '' : 's'} por el banco`)}
                    ${fila('Área', c.nom_area_elabora ? escapeHtml(c.nom_area_elabora) : '<span class="cpt-muted">Sin área (quien lo generó no es responsable de una sola área)</span>')}
                    ${fila('Generado', `${escapeHtml(c.fec_crea)} · ${escapeHtml(c.usuario_crea)}`)}</section>`;
    }

    function lineasHtml(c) {
        const ls = lineasDe(c);
        let deb = 0, cre = 0;
        const filas = ls.map(l => {
            deb += Number(l.debito) || 0;
            cre += Number(l.credito) || 0;
            return `<tr>
                <td><b>${escapeHtml(l.id_cod_puc)}</b><small class="cpt-muted cpt-cuenta">${escapeHtml(l.nom_cuenta)}</small></td>
                <td>${escapeHtml(l.descrip)}${l.id_tercero ? `<small class="cpt-muted">${escapeHtml(l.nom_tercero || '')} · Doc. ${escapeHtml(l.id_tercero)}</small>` : ''}</td>
                <td>${l.nom_area ? escapeHtml(l.nom_area) : '<span class="cpt-muted">—</span>'}</td>
                <td class="text-right">${Number(l.debito) > 0 ? pesos(l.debito) : ''}</td>
                <td class="text-right">${Number(l.credito) > 0 ? pesos(l.credito) : ''}</td>
            </tr>`;
        }).join('');
        return (filas || '<tr><td colspan="5" class="cpt-muted text-center">Sin líneas</td></tr>')
            + `<tr class="cpt-total"><td colspan="3">Totales</td><td class="text-right">${pesos(deb)}</td><td class="text-right">${pesos(cre)}</td></tr>`;
    }

    function accionHtml(c) {
        const motivo = (que, ej) => `
            <div class="form-group">
                <label class="form-label" for="cpt-motivo">Motivo de la ${que} <span class="required">*</span></label>
                <textarea id="cpt-motivo" class="form-control form-input" rows="2" maxlength="500" data-texto="texto" data-error="err-cpt-motivo" placeholder="${ej}"></textarea>
                <span class="field-error" id="err-cpt-motivo"></span>
            </div>`;
        if (porEnviar(c)) {
            // Los comprobantes de Tesorería no se anulan
            const txt = fuera(c)
                ? 'Contabilidad no recibe comprobantes con esta fecha. Pídale que abra ese período y vuelva a enviarlo.'
                : c.ind_estado === 'RECHAZADO'
                    ? 'Corrija lo que indica el motivo (en Contabilidad, Terceros o Parámetros › Cuentas PUC) y vuelva a pulsar «Enviar a Contabilidad».'
                    : 'Se envía con «Enviar a Contabilidad». Los comprobantes de Tesorería no se anulan: si está errado, envíelo y después pida la reversión.';
            return `<p class="cpt-ayuda"><i class="fas fa-circle-info"></i> ${txt}</p>`;
        }
        if (c.ind_estado === 'ENVIADO') {
            return `<details class="cpt-accion">
                <summary>Pedir la reversión a Contabilidad</summary>
                <p class="cpt-ayuda">Contabilidad no borra comprobantes: registra uno espejo (REV-${escapeHtml(c.val_doc_origen)}) que lo deja sin efecto. Después puede generarlo de nuevo.</p>
                ${motivo('reversión', 'Ej.: se contabilizó con la cuenta bancaria equivocada')}
                <button type="button" class="btn-eliminar" id="cpt-btn-revertir"><i class="fas fa-rotate-left"></i> Revertir en Contabilidad</button>
            </details>`;
        }
        const vigente = STATE.datos.some(x => x.val_doc_origen === c.val_doc_origen && x.ind_estado !== 'REVERTIDO');
        if (vigente) {
            return `<p class="cpt-ayuda"><i class="fas fa-circle-info"></i> El lote ${escapeHtml(c.val_doc_origen)} ya tiene otro comprobante vigente.</p>`;
        }
        return `<div class="cpt-accion-box">
            <p class="cpt-ayuda">Se genera otra vez el comprobante de ${escapeHtml(c.val_doc_origen)} (los mismos pagos) con las cuentas actuales de Parámetros y la fecha de hoy. Queda pendiente por enviar.</p>
            <button type="button" class="btn-guardar" id="cpt-btn-regenerar"><i class="fas fa-rotate"></i> Generar de nuevo</button>
        </div>`;
    }

    function abrirDetalle(k) {
        const c = STATE.datos.find(x => clave(x) === k);
        if (!c) { showToast('No se encontró el comprobante.', 'error'); return; }
        STATE.abierto = k;
        $('cpt-modal-titulo').textContent = `Comprobante ${c.val_doc_origen}`;
        $('cpt-modal-subtitulo').textContent = `${PAGOS[c.tip_pago] || ''} · N.° ${Number(c.num_comprobante)} de Tesorería`;
        $('cpt-cabecera').innerHTML = cabeceraHtml(c);
        $('cpt-info').innerHTML = infoHtml(c);
        $('cpt-lineas').innerHTML = lineasHtml(c);
        $('cpt-accion').innerHTML = accionHtml(c);
        $('cpt-modal').classList.remove('hidden');
    }
    function cerrarDetalle() {
        $('cpt-modal').classList.add('hidden');
        STATE.abierto = null;
    }

    // ------------------------------------------------------------
    // ACCIONES
    // ------------------------------------------------------------
    function datosAbierto() {
        const c = STATE.datos.find(x => clave(x) === STATE.abierto);
        return c ? { num_comprobante: Number(c.num_comprobante), id_tipcomprobante: Number(c.id_tipcomprobante) } : null;
    }

    async function accionConMotivo(btn, accion) {
        clearErrors($('cpt-accion'));
        const motivo = ($('cpt-motivo')?.value || '').trim();
        if (motivo.length < 5) { showFieldError('err-cpt-motivo', 'Escriba el motivo (mínimo 5 caracteres).'); return; }
        const base = datosAbierto();
        if (!base) return;
        await conBoton(btn, async () => {
            const r = await post({ [accion]: '1', ...base, motivo });
            if (!r.success) {
                const errs = r.errors || {};
                Object.keys(errs).forEach(k => showFieldError(k, errs[k]));
                if (!Object.keys(errs).length) showToast(r.message || 'No se pudo completar la operación.', 'error');
                return;
            }
            showToast(r.message);
            await recargar();
        });
    }

    async function regenerar(btn) {
        const base = datosAbierto();
        if (!base) return;
        await conBoton(btn, async () => {
            const r = await post({ btn_regenerar: '1', ...base });
            if (!r.success) { showToast(r.message || 'No se pudo generar el comprobante.', 'error'); return; }
            showToast(r.message);
            await recargar();
            if (r.nuevo && r.nuevo.num_comprobante) {
                const nuevo = `${Number(r.nuevo.num_comprobante)}-${base.id_tipcomprobante}`;
                if (STATE.datos.some(x => clave(x) === nuevo)) abrirDetalle(nuevo);
            }
        });
    }

    // Confirmación propia (sin confirm() nativo)
    function confirmar(texto) {
        return new Promise(resolve => {
            $('cpt-confirm-texto').innerHTML = texto;
            const fin = v => { $('cpt-confirm').classList.add('hidden'); $('cpt-confirm-si').onclick = null; $('cpt-confirm-no').onclick = null; resolve(v); };
            $('cpt-confirm-si').onclick = () => fin(true);
            $('cpt-confirm-no').onclick = () => fin(false);
            $('cpt-confirm').classList.remove('hidden');
        });
    }

    async function enviar(btn) {
        const listos = STATE.datos.filter(c => porEnviar(c) && !fuera(c));
        if (!listos.length) {
            showToast('No hay comprobantes por enviar en el período que recibe Contabilidad.', 'error');
            return;
        }
        const total = listos.reduce((a, c) => a + Number(c.total_debe), 0);
        const mes = (window.CPT_PERIODO && window.CPT_PERIODO.mes) || '';
        const ok = await confirmar(`Se ${listos.length === 1 ? 'enviará' : 'enviarán'} <b>${listos.length}</b> comprobante${listos.length === 1 ? '' : 's'} por <b>${pesos(total)}</b>`
            + (mes ? ` del período <b>${escapeHtml(mes)}</b>` : '') + '. Después de enviados solo se pueden revertir en Contabilidad. ¿Continuar?');
        if (!ok) return;
        await conBoton(btn, async () => {
            const r = await post({ btn_enviar: '1' });
            if (!r.success) { showToast(r.message || 'No se pudo enviar.', 'error'); return; }
            mostrarResultado(r);
            await recargar();
        });
    }

    function mostrarResultado(r) {
        const res = r.resultados || [];
        if (!res.length) { showToast(r.message); return; }
        $('cpt-res-resumen').textContent = r.message;
        $('cpt-res-lineas').innerHTML = res.map(x => {
            const info = RESULTADOS[x.ind_resultado] || { label: x.ind_resultado, cls: 'anulado' };
            return `<tr><td><b>${escapeHtml(x.val_doc_origen)}</b></td>
                        <td><span class="cpt-badge cpt-${info.cls}">${info.label}</span></td>
                        <td>${escapeHtml(x.txt_mensaje)}</td></tr>`;
        }).join('');
        $('cpt-res-modal').classList.remove('hidden');
    }
    const cerrarResultado = () => $('cpt-res-modal').classList.add('hidden');

    // ------------------------------------------------------------
    // INICIO
    // ------------------------------------------------------------
    function init() {
        if (!$('mod-comprobantes-tescxp')) return;
        STATE.datos = Array.isArray(window.CPT_DATOS) ? window.CPT_DATOS : [];
        pag = window.ErpPaginador ? ErpPaginador.crear({ lista: $('cpt-tbody'), onCambio: renderTabla, tam: 25 }) : null;
        const ordenEstado = { RECHAZADO: 1, PENDIENTE: 2, ENVIADO: 3, REVERTIDO: 4 };
        orden = window.ErpOrden ? ErpOrden.crear({
            tabla: $('tabla-comprobantes-tescxp'),
            onCambio: aplicarFiltros,
            columnas: {   // por el texto del encabezado (GUIA_PANTALLAS_ERP §5)
                'Documento':    { valor: c => c.val_doc_origen },
                'Fecha':        { valor: c => c.fecha_comprobante, tipo: 'fecha' },
                'Beneficiario': { valor: c => c.val_beneficiario },
                'Valor':        { valor: c => Number(c.total_debe), tipo: 'numero' },
                'Estado':       { valor: c => ordenEstado[c.ind_estado] || 9, tipo: 'numero' },
                'Contabilidad': { valor: c => Number(c.num_oficial_contab) || 0, tipo: 'numero' },
            },
        }) : null;
        renderKpis();
        renderTabla();

        $('cpt-search').addEventListener('input', aplicarFiltros);
        $('cpt-filtro-estado').addEventListener('change', aplicarFiltros);   // lo cambia el componente "filtros"
        $('cpt-filtro-tipo').addEventListener('change', aplicarFiltros);
        $('cpt-clear-filters').addEventListener('click', () => {
            $('cpt-search').value = '';
            $('cpt-filtro-estado').value = 'porenviar';
            $('cpt-filtro-tipo').value = 'all';
            if (window.ErpFiltros) ErpFiltros.sincronizar();
            aplicarFiltros();
        });

        // Clic (o Enter / espacio) en la fila abre el comprobante; el botón de la fila también
        $('cpt-tbody').addEventListener('click', e => {
            const b = e.target.closest('[data-cpt-abrir]');
            if (b) { abrirDetalle(b.dataset.cptAbrir); return; }
            if (e.target.closest('button, a, input, select')) return;
            const tr = e.target.closest('tr[data-fila-abre]');
            if (tr) abrirDetalle(tr.dataset.clave);
        });
        $('cpt-tbody').addEventListener('keydown', e => {
            if ((e.key === 'Enter' || e.key === ' ') && e.target.matches('tr[data-fila-abre]')) { e.preventDefault(); abrirDetalle(e.target.dataset.clave); }
        });
        $('cpt-modal-close').addEventListener('click', cerrarDetalle);
        $('cpt-modal').addEventListener('click', e => {
            const t = e.target.closest('button');
            if (!t) return;
            if (t.id === 'cpt-btn-revertir') accionConMotivo(t, 'btn_revertir');
            else if (t.id === 'cpt-btn-regenerar') regenerar(t);
        });
        $('cpt-btn-enviar').addEventListener('click', function () { enviar(this); });
        $('cpt-res-close').addEventListener('click', cerrarResultado);
        $('cpt-res-ok').addEventListener('click', cerrarResultado);

        // El detalle tiene formularios: se cierra solo con la X (regla del sistema, docs/GUIA_MODALES_MODULOS.md)
        if (window.ErpListaFija) ErpListaFija.ajustar();
        requestAnimationFrame(() => requestAnimationFrame(() => $('mod-comprobantes-tescxp').classList.add('is-listo')));
    }

    setTimeout(init, 0);
})();