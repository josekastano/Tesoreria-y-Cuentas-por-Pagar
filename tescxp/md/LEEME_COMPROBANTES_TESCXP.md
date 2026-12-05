# Comprobantes contables de Tesorería — 04-dic-2026

Aplicación de la guía «Comprobantes contables de cada módulo» (la misma que ya aplicó Compras) al módulo **tescxp**.

## 1. Cuándo se genera el comprobante

El hecho contable de Tesorería es **la salida del dinero**: cuando el banco **aprueba** un pago (estado 2) en Historial de pagos › Importar respuesta del banco (o al resolver un pago pendiente).

- Un trigger anota cada pago aprobado en `tab_pagos_contab_tescxp`.
- Al final de la transacción (trigger diferido) los pagos de cada archivo plano se juntan en un **lote** y se genera **un comprobante por lote**: documento `PAG-<archivo>-<lote>`, por ejemplo `PAG-000045-01`. Como la importación es «todo o nada», cada importación deja un comprobante por archivo (no uno por empleado ni por cuota).
- Si un lote tiene más de 190 beneficiarios (60 si son inversores), se parte en varios lotes: Contabilidad recibe máximo 200 líneas.
- Si el comprobante no se puede armar (falta una cuenta, un empleado no está en Terceros…), **la respuesta del banco no se aplica** y el usuario ve el motivo. Es la misma regla de Compras al aprobar una orden.
- Los pagos rechazados por el banco no generan nada.

## 2. Los asientos

Todo en pesos enteros. Débitos = créditos.

**Pago a proveedores** — tipo 3 «Comprobante de egreso»

| Cuenta | Débito | Crédito | Tercero |
|---|---|---|---|
| 220505 Proveedores nacionales (una línea por proveedor) | lo pagado | | NIT del proveedor |
| 111005 Bancos (o la cuenta de esa cuenta bancaria) | | total | |

Salda lo que Compras acreditó en 220505 al aprobar la orden de compra.

**Pago de nómina** — tipo 26 «Pago de nómina»

| Cuenta | Débito | Crédito | Tercero |
|---|---|---|---|
| 250505 Salarios por pagar (una línea por empleado) | neto pagado | | documento del empleado |
| 111005 Bancos | | total | |

Salda lo que Gestión Humana acreditó en 250505 al liquidar. La 250505 exige tercero, así que **cada empleado debe estar registrado en Terceros** con su documento.

**Pago a inversores** — tipo 3 «Comprobante de egreso» (por inversor)

| Cuenta | Débito | Crédito | Tercero |
|---|---|---|---|
| 219505 Particulares (capital) | capital | | NIT del inversor |
| 530520 Intereses (gasto, con área) | interés bruto | | NIT del inversor |
| 236535 Retención por rendimientos financieros | | retención | NIT del inversor |
| 111005 Bancos | | neto girado | |

Neto = capital + interés − retención (los valores salen de `tab_cuotas_inversion`). Si Financiación ya causó los intereses, en Parámetros se elige una cuenta 2335 en lugar de la 530520.

## 2.1 Los comprobantes no se anulan

Estados: PENDIENTE → ENVIADO o RECHAZADO; RECHAZADO → ENVIADO (reenvío); ENVIADO → REVERTIDO.
- Si uno está errado: se envía, se pide la reversión (Contabilidad crea `REV-<doc>`) y se genera de nuevo con las cuentas actuales.
- Fuera de período: Contabilidad debe abrir el período de esa fecha para poder enviarlo.
- Rechazado: se corrige la causa (cuenta inactiva, tercero, período…) y se vuelve a enviar; se reenvía con las mismas líneas.

## 3. Cuentas del PUC

Revisadas contra `datos_iniciales_contabilidad.sql` (PUC de producción): **las 6 cuentas existen**, están activas, son auxiliares y tienen la naturaleza correcta. En el servidor no hay que crear nada. Para una base local o de pruebas donde falten está `scripts/comprobantes/00_cuentas_puc_tescxp.sql` (idempotente, usa `fun_insert_puc`).

Todas se pueden cambiar sin tocar código en **Parámetros de Tesorería › Cuentas PUC**, que además permite:
- elegir una cuenta del PUC por cada cuenta bancaria de la empresa (para que la conciliación bancaria cuadre cuenta por cuenta);
- apagar un tipo de pago (proveedores, nómina o inversores) si otro módulo ya registra ese pago en Contabilidad.

## 4. Qué confirmar con los otros módulos

1. **Contabilidad**: agregar Tesorería a `fun_uso_tipo_comprobante` (tipos **3** y **26**), para que no se puedan borrar ni desactivar.
2. **Financiación**: según `fun_uso_tipo_comprobante`, Financiación usa los tipos 2 y 3. Confirme que Financiación **no** contabiliza ya el pago de las cuotas a inversores; si lo hace, apague «Pagos a inversores» en Parámetros para no duplicar el asiento. También confirme que la cuenta del capital (219505) es la misma que Financiación acredita al recibir el aporte.
3. **Gestión Humana**: que cada empleado esté en Terceros (si no, la respuesta del banco de la nómina no se aplica) y que la liquidación acredite 250505.

## 5. Instalación en una base NUEVA

Todo quedó integrado en los archivos del módulo (busque `(04-dic)`). Orden:

1. Script base `script_bd_erpadso_ejecutable_v1.15.sql` y funciones generales del núcleo.
2. Contabilidad completa: funciones y `datos_iniciales_contabilidad.sql` (trae el PUC y los tipos 3 y 26).
3. `scripts/tescxp_db.sql` — incluye las tablas 23 a 28 de comprobantes. Si el PUC ya está cargado, deja las 6 cuentas configuradas; si no, quedan vacías y se eligen en Parámetros.
4. `scripts/triggers_tescxp.sql` — sección 12: protecciones y el trigger del pago aprobado.
5. `scripts/fun_inserts_tescxp.sql` — generador del comprobante, cuentas y apoyo.
6. `scripts/fun_updates_tescxp.sql` — Parámetros › Cuentas PUC, enviar, revertir, sincronizar.
7. `scripts/fun_deletes_tescxp.sql` — sin funciones nuevas: los comprobantes nunca se borran ni se anulan (solo se revierten en Contabilidad).
8. Menús del ERP (los de Tesorería) y después `scripts/comprobantes/07_menu_comprobantes_tescxp_v1.0.sql`, que cuelga «Comprobantes Contables» junto a «Historial de pagos».
9. Los PHP, JS y CSS del módulo.

Base local sin PUC: `scripts/comprobantes/00_cuentas_puc_tescxp.sql` antes del paso 3.

**Base que ya tiene Tesorería** (por ejemplo el servidor actual): en lugar de los pasos 3 a 8, corra solo `scripts/migracion_comprobantes_tescxp_v1.0.sql` (una transacción, se puede correr dos veces) y después suba los PHP.

Pagos aprobados **antes** de instalar: no tienen comprobante. Para contabilizarlos, una sola vez: `SELECT fun_encolar_pagos_aprobados_tescxp('2026-12-01');`

## 6. Archivos

Nuevos:
- `comprobantes_tescxp.php`, `js/comprobantes_tescxp.js`, `css/comprobantes_tescxp.css` (pantalla Comprobantes Contables)
- `scripts/comprobantes/00_cuentas_puc_tescxp.sql` (cuentas para una base local) y `07_menu_comprobantes_tescxp_v1.0.sql` (menú)
- `scripts/migracion_comprobantes_tescxp_v1.0.sql` (solo para bases que ya existían)

Modificados (busque `(04-dic)`):
- `scripts/tescxp_db.sql`, `triggers_tescxp.sql`, `fun_inserts_tescxp.sql`, `fun_updates_tescxp.sql`, `fun_deletes_tescxp.sql`
- `prepare_tescxp.php` — bloque 16 con las sentencias preparadas.
- `pmtros_tescxp.php`, `js/pmtros_tescxp.js`, `css/pmtros_tescxp.css` — pestaña Cuentas PUC.
- `pagos_tescxp.php` — si el comprobante no se puede generar al confirmar, avisa y no aplica ningún pago.

## 7. Pruebas hechas (PostgreSQL 16 con el script v1.15 y Contabilidad de producción)

- Proveedores: 2 aprobados + 1 rechazado en una importación → 1 comprobante de 2 proveedores, cuadrado.
- Nómina: empleado que no está en Terceros → la importación no se aplica, con el mensaje; registrado → comprobante tipo 26.
- Inversores: capital, interés con área, retención y banco; un pago pendiente resuelto después → lote 2.
- Cuenta sin configurar → la importación no se aplica; configurada → se aplica.
- Cuenta propia por cuenta bancaria (112005) en lugar de la general.
- Envío a Contabilidad (aprobados con número oficial), reversión desde Tesorería (REV-), generar de nuevo y reenvío (`/R1`), devolución desde Contabilidad + sincronizar.
- Borrar o editar comprobantes y líneas, y pasarlos a anulado (los triggers lo impiden).
- Tipo de pago apagado y luego `fun_encolar_pagos_aprobados_tescxp`.
- 200 empleados en un archivo → 2 lotes (190 + 10), enviados.
- Instalación nueva con tescxp_db, triggers, inserts, updates y deletes, corrida dos veces; y la migración corrida dos veces sobre una base existente.
- Pantallas renderizadas con PHP y sus acciones POST probadas contra la base de prueba.
