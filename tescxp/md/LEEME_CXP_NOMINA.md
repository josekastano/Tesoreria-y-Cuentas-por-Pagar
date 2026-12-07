# Nómina como cuenta por pagar (Tesorería) — 30-nov-2026

Busque `(cxp-nomina 30-nov)` en el código para ver cada cambio.

## Flujo nuevo

1. **Gestión Humana** liquida y pulsa «Enviar a Tesorería» → `fun_enviar_nomina_tesoreria` crea una **cuenta por pagar de nómina** (ya no un archivo plano).
2. **Cuentas por pagar → pestaña Nómina**: Tesorería ve la nómina y sus empleados. Si algo está mal, la **devuelve a Gestión Humana con un motivo** (solo mientras no esté en un cronograma).
3. **Cronograma de pagos**: la nómina se incluye al crear el cronograma o se **agrega a uno pendiente** desde su detalle. También se puede quitar (si no tiene archivo plano).
4. **Archivo plano → Nuevo archivo plano**: se elige el cronograma y, si tiene nóminas, qué se paga (cuotas de proveedores o una nómina). Un archivo lleva un solo tipo de pago.
5. Antes de descargarlo, el archivo de nómina se puede **anular**: la nómina vuelve a quedar programada para generar otro.
6. La respuesta del banco (Historial de pagos) funciona igual. El cronograma se cierra cuando el banco respondió todas sus cuotas **y** todos los empleados de sus nóminas.
7. Los empleados rechazados vuelven a Liquidar Nómina; Gestión Humana corrige y los reenvía, y llegan como una nómina nueva (`_R2`, `_R3`...).

Estados de una nómina por pagar (`fun_estado_cxp_nomina`):
`PENDIENTE` (por programar) → `PROGRAMADA` → `EN_ARCHIVO` → `EN_BANCO` → `PAGADA` / `CON_RECHAZOS`, o `DEVUELTA`.

## Instalación

**Base nueva:** `script_bd_erpadso_ejecutable_v1.15.sql` (o `tescxp_db.sql`) ya crea todo. Después, como siempre: `triggers_tescxp.sql`, `fun_inserts_tescxp.sql`, `fun_updates_tescxp.sql`, `fun_deletes_tescxp.sql`.

**Base en uso:** una vez `migracion_cxp_nomina_tescxp.sql` y luego los cuatro archivos de arriba. No borra datos. Los archivos de nómina que ya existían siguen funcionando (descarga, respuesta del banco y anular).

## Para Gestión Humana (módulo gehnom)

- `fun_enviar_nomina_tesoreria(año, mes, periodo)` mantiene el mismo nombre y parámetros, pero ahora **devuelve el id de la cuenta por pagar de nómina**, no el de un archivo plano. Ajustar el mensaje del botón (p. ej. «Nómina enviada a Tesorería como cuenta por pagar #N»).
- Ya no exige que Tesorería tenga cuenta bancaria ni días de pago configurados: eso se valida cuando Tesorería genera el archivo.
- `tab_nomina.id_archivo_plano` queda en NULL al enviar; se llena cuando Tesorería genera el archivo. `estado_pago` sigue igual: 0 sin enviar, 1 enviada a Tesorería, 2 pagada, 3 rechazada.
- Si Tesorería devuelve la nómina, los empleados vuelven a `estado_pago` 0 (o 3 si ya tenían un rechazo) y se puede volver a liquidar. El motivo queda en `tab_enc_cxp_nomina.obs_devolucion` (con `fec_devolucion` e `id_usuario_devolucion`), por si quieren mostrarlo en Liquidar Nómina.
- `fun_devolver_nomina_tesoreria` ya no existe (la reemplazan `fun_devolver_cxp_nomina` y `fun_anular_archivo_nomina`, que usa Tesorería).

## Detalle de factura y estado del archivo plano — 01-dic-2026

Busque `(detalle-factura 01-dic)` en el código.

- El estado del archivo plano sale como insignia de color en la lista de nóminas y en los dos detalles: **DESCARGADO** (verde), **SIN DESCARGAR** (amarillo), **SIN ARCHIVO** (gris). Lo pinta `badgeArchivo()` en `cuentasxpagar.js`.
- El detalle de una factura queda como el de la nómina: qué sigue según el estado, datos en 3 columnas (proveedor, origen OC / compra directa, estado, cuotas pagadas, pagado, saldo, cronograma(s) y archivo(s) plano(s)) y, por cada cuota, su cronograma, su archivo plano y la respuesta del banco (con el motivo si la rechazó y cuántos rechazos anteriores tuvo).
- Las cuotas se ven de a 4 por página, con el mismo paginador que los empleados de la nómina (en el pie de la ventana). La ventana es de alto fijo y sin barra de desplazamiento: siempre muestra 4 filas (se completan con filas vacías aunque la factura tenga 1 cuota) y cada bloque (aviso, datos, lista) mide siempre lo mismo, también mientras carga. Los textos largos se cortan con «…» y se leen completos al pasar el mouse.
- «Compra directa» sale en un óvalo gris, como las demás insignias.
- Solo cambia la consulta `$list_cuotasxfactura` (prepare_tescxp.php). No hay cambios en la base de datos.
- Las dos ventanas de consulta (detalle de factura y detalle de nómina) tienen el mismo tamaño (960 × 608 px) y la misma estructura: aviso de una línea, datos en 4 columnas × 3 filas y una lista de 4 filas con el paginador en el pie. Los empleados de la nómina también se ven de a 4 por página. En la nómina, la última fila de datos muestra el archivo plano y la respuesta del banco («N pagados · M rechazados»), o, si se devolvió, cuándo y el motivo.
- «Seleccionar orden de compra» tiene paginación (5 órdenes por página, el mismo paginador de los detalles, en el pie) y tamaño fijo (960 px de ancho, como los detalles) haya 1 o muchas órdenes, con o sin filtros. Al abrirla con una orden ya elegida, abre en la página donde está. Cambiar un filtro vuelve a la página 1. «Limpiar» pasó a la fila de la búsqueda y se oculta sin perder su lugar; la cantidad de órdenes va a la derecha del aviso del proveedor, que ahora siempre se muestra. La lista se ve como las de cuotas y empleados: recuadro con encabezado, filas separadas por líneas, la orden elegida marcada con una franja azul y la página completada con filas vacías.
- Paginador de las ventanas (cuotas, empleados y órdenes de compra): uno solo para las tres (`htmlPaginadorModal`). Con más de 7 páginas siempre muestra 7 espacios (`1 2 3 4 5 … N`, `1 … a-1 a a+1 … N`, `1 … N-4 … N`), botones y «…» del mismo ancho, y el texto «1–4 de 40» reserva el ancho de su versión más larga: las flechas y los números no se mueven al cambiar de página.
- En «Seleccionar orden de compra», «Cancelar» y «Usar esta orden» van en un grupo que no se parte (`.oc-footer-btns`): «Usar esta orden» siempre queda a la derecha de «Cancelar».

## Parámetros de Tesorería — días programados — 01-dic-2026

- Tarjeta de resumen: «Días programados» muestra una mini semana (L M M J V S) con los días elegidos encendidos, sus nombres y el **próximo día de pago** (el primero desde hoy que no sea festivo).
- Formulario: debajo de los días, la vista previa **«Próximas fechas»** en una sola fila de etiquetas (6 fechas) con la misma regla de Cronograma de pagos: desde hoy, solo en los días elegidos y marcando en rojo los festivos (ese día el cronograma no deja programar). Se actualiza al marcar o desmarcar días, antes de guardar.
- `pmtros_tescxp.php` ahora carga los festivos de los próximos 6 meses con `$list_festivos` (ya existía en prepare_tescxp.php). No hay cambios en la base de datos.
- Versión compacta para que la página entre sin scroll (575 px de alto contra 747 de la original): franja de días más baja, la línea «Haga clic en un día…» pasó a la ayuda del contador «x de 3», y se quitó el recuadro azul de ayuda del final (lo del NIT quedó en el subtítulo).
- Panel derecho rediseñado como filas de configuración (nombre y explicación a la izquierda, control a la derecha, una línea entre ajustes). Días de pago: selector de una sola pieza «Lun · Mar · Mié · Jue · Vie · Sáb» (elegidos en azul con ✓) y contador «x de 3 elegidos» (amarillo si faltan). Reembolso mínimo: se ve con puntos de miles (500.000); al servidor va solo el número en el campo oculto `txt_min_reembolso`, así que la validación del servidor no cambia.
- (Ajuste) Volvieron las fichas de los días (letra en círculo + nombre) y el formulario de antes. Las próximas fechas ahora son un **calendario de las próximas 2 semanas** dentro del mismo recuadro de los días, en las mismas 6 columnas (lunes a sábado): cada fecha queda debajo de su día. Días de pago en azul, festivo en día de pago en rojo y tachado, días ya pasados atenuados y «HOY» marcado. Se mantiene el monto con puntos de miles.

## Cronograma de pagos — nuevo cronograma y cuotas que vencen antes — 01-dic-2026

- **Nuevo cronograma**: ventana de tamaño fijo (960 px, sin scroll). Cuotas y nóminas en dos pestañas («Cuotas de facturas» y «Nóminas», cada una con «x de N» seleccionadas) y el total seleccionado siempre a la vista. Cada lista tiene búsqueda, filtros rápidos (Todas · Seleccionadas · Vencen antes del pago (N) · Rechazadas antes; en nóminas: Reenvíos), casilla en el encabezado para seleccionar todas las que coinciden con el filtro y 5 filas por página con el paginador en el pie. El aviso «N cuota(s) vencen antes…» ahora es el filtro «Vencen antes del pago (N)» (se habilita al elegir la fecha).
- Todas las filas y sus casillas siguen en la página: el JS solo oculta las que no van en la página o el filtro. La selección se conserva al cambiar de página, filtro o pestaña, y lo que se envía al servidor no cambia.
- **Cuotas que vencen antes del pago**: lista de 4 por página con el mismo paginador y tamaño fijo. El total va como última fila del mismo recuadro («Total de las N cuotas … $X», como el pie de una tabla) y el paginador queda centrado debajo.
- El paginador de las ventanas pasó a `tcx_modales.css` (común a todas las pantallas de Tesorería); `cuentasxpagar.css` ya no lo repite.

## Eliminar un cronograma — 01-dic-2026

**Hay que volver a ejecutar `scripts/fun_deletes_tescxp.sql` en la base** (solo reemplaza funciones, no toca datos).

- Antes un cronograma con cuotas no se podía eliminar de ninguna forma: `fun_delete_enc_cronopagos` lo impedía («tiene detalle asociado») y `fun_delete_det_cronopagos` no dejaba quitar la última cuota («elimine el cronograma completo»).
- Ahora `fun_delete_enc_cronopagos` lo elimina si ninguna cuota ni nómina está en un archivo plano: sus cuotas y nóminas vuelven a quedar pendientes por programar.
- Mensajes formales, con el nombre y el número del cronograma:
  - «No es posible eliminar el cronograma «Pagos viernes» (#3) porque 2 de sus cuotas ya forman parte del archivo plano #20. Un cronograma con pagos en proceso no puede eliminarse.»
  - «No es posible eliminar el cronograma «Nómina quincena» (#13) porque 1 de sus nóminas ya forma parte del archivo plano #30. Un cronograma con pagos en proceso no puede eliminarse.»
  - «El cronograma #… no existe o ya fue eliminado.»
  - Quitar la última cuota: «No es posible quitar la única cuota del cronograma #…. Un cronograma debe conservar al menos un pago; si ya no lo necesita, elimínelo completo desde la lista de cronogramas.»
- La confirmación en pantalla avisa: «¿Desea eliminar el cronograma "…"? Sus 3 cuotas y 1 nómina volverán a quedar pendientes para programarse en otro cronograma.»

## Cronograma de pagos — detalle del cronograma — 01-dic-2026

- La ventana de detalle (clic en un cronograma) ya no se sale de la pantalla: tamaño fijo (960 px), sin scroll. Aviso de una línea, 4 datos (fecha programada con «en N días», total, cuotas con proveedores, nóminas con empleados), pestañas **Cuotas / Nóminas** y lista con encabezado y líneas, **4 filas por página** con el paginador fijo en el pie.
- La respuesta del banco va debajo del estado (motivo del rechazo, archivo, fecha de pago). Las filas rechazadas llevan franja roja.
- La barra de la pestaña muestra el resumen de estados («4 pagadas · 2 rechazadas»); en Nóminas, si el cronograma está pendiente, ahí va «Agregar nómina».
- Quitar una cuota o nómina sigue igual; al recargar el detalle se conservan la pestaña y la página. Un cronograma solo de nómina abre en la pestaña Nóminas.

## Archivo plano — nuevo archivo plano — 01-dic-2026

- La ventana «Nuevo archivo plano» tiene **tamaño fijo** (1180 px de ancho, sin scroll) y ya no crece con la cantidad de proveedores del cronograma.
- Los proveedores se ven de **a 4 por página**, con el mismo paginador fijo de las otras ventanas, en el pie. Todas las filas siguen en la página (el JS solo oculta las de otras páginas): la cuenta elegida de cada proveedor no se pierde al cambiar de página y lo que se envía al servidor no cambia.
- «Cronograma pendiente» y **«¿Qué se paga en este archivo?»** quedan lado a lado; lo segundo ahora es un selector (antes, una tarjeta por cada nómina). Sin nóminas queda deshabilitado mostrando «Cuotas de proveedores». El servidor sigue usando solo `hid_id_cxp_nomina`.
- Barra de alto fijo: a la izquierda el resumen (pagos, proveedores, total) y a la derecha los avisos como etiquetas cortas («1 proveedor sin cuenta», «1 reintento», «Se paga completa», «Reenvío 2»), con el texto completo al pasar el mouse.
- Facturas y cuotas de cada proveedor en una línea: la primera (un reintento va primero) y «+N». **Al hacer clic se abre un panel flotante con todas las cuotas del proveedor** (factura, cuota, vencimiento, valor, reintentos y total), sin cambiar el tamaño de la ventana; se cierra con la X, Esc, clic por fuera o al cambiar de página. Para el vencimiento, `$list_cuotas_de_cronograma` (prepare_tescxp.php) ahora trae `c.fec_vencimiento` y `cargar_proveedores_cronograma` lo envía.
- Se quitaron los títulos «1 Datos del archivo» y «2 Pagos a incluir» (una línea separa las dos partes) para que la ventana quepa sin scroll. Cada campo de arriba tiene una línea de ayuda de alto fijo.

## Archivo plano — detalle del archivo — 01-dic-2026

- La ventana de detalle (clic en un archivo) tiene **tamaño fijo** (960 × ~643 px, sin scroll): las tres pestañas miden lo mismo, haya 1 o 200 pagos.
- **Pagos**: 4 por página. Arriba, una barra de una línea con la respuesta del banco («8 aprobados · 3 rechazados · 3 sin respuesta») y, a la derecha, los botones de alerta («5 inconsistencias →», «2 descargas distintas →»); antes era un recuadro grande que aparecía y desaparecía.
- **Seguridad**: las inconsistencias de a 4 por página (2 × 2), con el aviso en una sola línea.
- **Foto y descargas**: la foto arriba y las descargas de a 4 por página.
- El paginador es el mismo de las otras ventanas, va en el pie y cambia según la pestaña; cada pestaña recuerda su página mientras la ventana está abierta. Los textos largos se cortan con «…» y se leen completos al pasar el mouse.

## Historial de pagos — ventanas — 01-dic-2026

Archivos: `pagos_tescxp.php`, `js/pagos_tescxp.js`, `css/pagos_tescxp.css`. No cambia nada en el servidor ni en lo que se envía al importar (`hid_filas_importar`).

- **Importar respuesta del banco**: tamaño fijo (960 px, sin scroll), haya 1 o 500 filas. La tabla muestra **5 filas por página** (primero las que tienen error) con el mismo paginador fijo de las otras ventanas, en el pie; los botones Cancelar y Aplicar van juntos a la derecha. Lo que va a pasar al aplicar («Se aplicarán 19 pagos; las 4 filas con error se omiten») ahora va en el subtítulo. La ayuda «¿Qué debe traer el archivo?» pasó al recuadro del archivo y se abre como panel flotante (se cierra con clic por fuera): ya no alarga la ventana.
- **Detalle del pago**: 960 px y alto fijo. Arriba una franja con el estado (verde aprobado, amarilla pendiente, roja rechazado con el motivo y el código); luego el beneficiario con el valor y 6 datos en tarjetas (fecha de pago, factura/cuota o nómina o proyecto, archivo plano, cronograma u origen, código y respuesta del banco).
- **No se aplicó ningún pago**: 960 px y alto fijo. Los «datos que no coinciden» y los «otros problemas» van en **pestañas** con su número; los datos de a 4 por página (2 × 2) y los problemas de a 6, con el paginador en el pie. Solo aparece la pestaña que tiene algo. El aviso de seguridad queda en una línea (completo al pasar el mouse).
- Los textos largos (nombres, motivos, errores) se cortan con «…» y se leen completos al pasar el mouse. En el celular las ventanas vuelven a alto automático.

## Toda factura va ligada a una orden de compra — 04-dic-2026

Ya no se registran facturas sin orden de compra (desaparece la «compra directa»).

**Instalación:** es para una base nueva. Corra los scripts como siempre (`tescxp_db.sql` o `script_bd_erpadso_ejecutable_v1.15.sql`, y después `fun_inserts_tescxp.sql`); no hay script de migración.

**Modelo** (`tescxp_db.sql` y `script_bd_erpadso_ejecutable_v1.15.sql`)
- `tab_cuentasxpagar.id_ordencompra` es `NOT NULL CHECK (id_ordencompra > 0)`, con su llave a `tab_enc_ordcomp`.
- Índice nuevo `idx_facturas_ordencompra` (para sumar lo ya facturado contra cada orden).
- Corrección: en `tescxp_db.sql`, `tab_det_cronopagos_nomina` tenía una coma sobrante después del último `CONSTRAINT` y el script fallaba.

**Función `fun_insert_cuentasxpagar`**
- Sin orden: «La factura N debe estar ligada a una orden de compra: no se registran facturas sin orden de compra.»
- Sigue validando que la orden exista, sea del mismo proveedor, esté aprobada (no pendiente ni anulada) y tenga saldo. Mensaje nuevo si la orden ya está facturada por completo.
- La orden se bloquea (`FOR UPDATE`) mientras se valida su saldo: si dos personas facturan la misma orden al tiempo, la segunda ve el saldo ya descontado y no se puede facturar más que el valor de la orden.

**Pantalla (Cuentas por pagar → Nueva factura)**
- Se quitó la pregunta «¿La factura tiene orden de compra?». La orden de compra es el primer campo y es obligatoria; de ella salen el proveedor, el valor (su saldo por facturar, siempre bloqueado) y la modalidad (contado: 1 cuota; crédito: hasta el máximo pactado con el proveedor).
- Si no hay órdenes aprobadas con saldo, la ventana lo avisa en amarillo y no deja guardar.
- El servidor rechaza la factura si no llega la orden (aunque alguien altere el formulario).
- En la lista y en el detalle ya no aparece «Compra directa».

**Compras (compro):** no necesita cambios. Una orden solo se puede modificar o anular mientras está Pendiente, y solo las Aprobadas se facturan, así que una orden facturada no puede anularse después.
- La orden de compra se muestra en la lista y en el detalle como un óvalo azul oscuro, igual que el del estado: «ORDEN DE COMPRA #N».

## Modelo de la nómina por pagar sin datos repetidos — 07-dic-2026

- `tab_det_cxp_nomina` ya **no repite** `ano_nomina`, `mes_nomina` ni `val_periodo`: el periodo vive solo en `tab_enc_cxp_nomina`. La llave del detalle sigue siendo `(id_cxp_nomina, id_empleado)`; el periodo del empleado se obtiene uniendo con el encabezado.
- Como `tab_nomina` se identifica por periodo + empleado, la llave foránea detalle → `tab_nomina` ya no se puede declarar. La reemplazan dos triggers (`triggers_tescxp.sql`, sección 7.1): el encabezado exige que el periodo exista en `tab_nomina` (y no deja cambiarlo), y cada línea exige que el empleado tenga liquidación en el periodo del encabezado. El detalle ahora sí referencia `tab_empleados`.
- Índice `idx_detcxpnom_empleado` ahora solo por `id_empleado`.
- `tab_det_archivo_nomina` conserva el periodo (hace parte de su llave y de la de `tab_pagos_nomina`); al crear el archivo se copia del encabezado.
- Funciones ajustadas: `fun_enviar_nomina_tesoreria`, `fun_crear_archivo_nomina` (`fun_inserts_tescxp.sql`) y `fun_devolver_cxp_nomina` (`fun_deletes_tescxp.sql`). El PHP no cambia.
- **Base en uso:** correr `migracion_cxp_nomina_tescxp.sql` (verifica que ninguna línea tenga un periodo distinto al de su encabezado y quita las columnas), y luego `triggers_tescxp.sql`, `fun_inserts_tescxp.sql` y `fun_deletes_tescxp.sql`. **Base nueva:** el flujo de siempre.
