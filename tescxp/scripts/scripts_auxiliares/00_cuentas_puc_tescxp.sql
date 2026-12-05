-- =====================================================================
-- CUENTAS PUC QUE NECESITA TESORERÍA PARA SUS COMPROBANTES DE PAGO
-- ERP ADSO · Tesorería y Cuentas por Pagar (tescxp) · 04-dic-2026
--
-- Revisión hecha contra datos/datos_iniciales_contabilidad.sql (el PUC que
-- Contabilidad sacó de producción el 23-nov-2026): LAS 6 CUENTAS YA EXISTEN,
-- están activas, son auxiliares (sin subcuentas) y tienen la naturaleza que
-- se necesita. En el servidor NO hay que crear nada.
--
--   Concepto      Cuenta  Nombre                     Naturaleza  Pide tercero
--   BANCO         111005  MONEDA NACIONAL (bancos)   Débito      No
--   PROVEEDOR     220505  PROVEEDORES NACIONALES     Crédito     Sí
--   NOMINA        250505  SALARIOS POR PAGAR         Crédito     Sí
--   INV_CAPITAL   219505  PARTICULARES (otras oblig.)Crédito     No
--   INV_INTERES   530520  INTERESES (gasto)          Débito      No
--   INV_RETEFTE   236535  RENDIMIENTOS FINANCIEROS   Crédito     Sí
--
-- Este archivo es para una base LOCAL o de pruebas donde falten: las crea
-- (con sus cuentas padre) usando fun_insert_puc de Contabilidad, con las
-- mismas validaciones de su pantalla. Lo que ya existe se salta, así que se
-- puede ejecutar varias veces. No cambia cuentas existentes.
-- Corre igual en pgAdmin (F5) y en psql. Va ANTES de la migración.
-- =====================================================================
BEGIN;

-- ---------------------------------------------------------------------
-- 1. Cuentas padre (clase, grupo y cuenta), por si la base está vacía
-- ---------------------------------------------------------------------
SELECT fun_insert_puc(v.cod, v.nom, v.natura, v.descrip, v.tercero, TRUE, NULL)
  FROM (VALUES (1, '1',    'ACTIVO',                   TRUE,  'Bienes y derechos del ente económico',                 FALSE),
               (2, '11',   'DISPONIBLE',               TRUE,  'Recursos de liquidez inmediata',                       FALSE),
               (3, '1110', 'BANCOS',                   TRUE,  'Depósitos en moneda nacional y extranjera en bancos',  FALSE),
               (4, '2',    'PASIVO',                   FALSE, 'Obligaciones contraídas por el ente económico',        FALSE),
               (5, '21',   'OBLIGACIONES FINANCIERAS', FALSE, 'Obligaciones con entidades financieras y particulares',FALSE),
               (6, '2195', 'OTRAS OBLIGACIONES',       FALSE, 'Otras obligaciones financieras',                       FALSE),
               (7, '22',   'PROVEEDORES',              FALSE, 'Obligaciones por adquisición de bienes o servicios',   TRUE),
               (8, '2205', 'NACIONALES',               FALSE, 'Proveedores nacionales',                               TRUE),
               (9, '23',   'CUENTAS POR PAGAR',        FALSE, 'Obligaciones diferentes a proveedores',                TRUE),
               (10,'2365', 'RETENCION EN LA FUENTE',   FALSE, 'Retención en la fuente',                               TRUE),
               (11,'25',   'OBLIGACIONES LABORALES',   FALSE, 'Pasivos a favor de trabajadores',                      FALSE),
               (12,'2505', 'SALARIOS POR PAGAR',       FALSE, 'Salarios por pagar',                                   FALSE),
               (13,'5',    'GASTOS',                   TRUE,  'Cargos operativos y financieros',                      FALSE),
               (14,'53',   'NO OPERACIONALES',         TRUE,  'Gastos no relacionados con la explotación',            FALSE),
               (15,'5305', 'FINANCIEROS',              TRUE,  'Gastos financieros',                                   FALSE))
       AS v(orden, cod, nom, natura, descrip, tercero)
 WHERE NOT EXISTS (SELECT 1 FROM tab_puc AS a WHERE a.id_cod_puc = v.cod)
 ORDER BY v.orden;

-- ---------------------------------------------------------------------
-- 2. Las 6 cuentas auxiliares que usa Tesorería
-- ---------------------------------------------------------------------
SELECT fun_insert_puc('111005', 'MONEDA NACIONAL', TRUE,
       'Depósitos en bancos en moneda nacional. Tesorería la acredita al pagar (sale el dinero del banco).', FALSE, TRUE, NULL)
WHERE NOT EXISTS (SELECT 1 FROM tab_puc AS a WHERE a.id_cod_puc = '111005');

SELECT fun_insert_puc('220505', 'PROVEEDORES NACIONALES', FALSE,
       'Lo que se debe a cada proveedor nacional. Compras la acredita al aprobar la orden de compra y Tesorería la debita al pagar (con el NIT del proveedor).', TRUE, TRUE, NULL)
WHERE NOT EXISTS (SELECT 1 FROM tab_puc AS a WHERE a.id_cod_puc = '220505');

SELECT fun_insert_puc('250505', 'SALARIOS POR PAGAR', FALSE,
       'Nómina neta por pagar a cada empleado. Gestión Humana la acredita al liquidar y Tesorería la debita al pagar (con el documento del empleado).', TRUE, TRUE, NULL)
WHERE NOT EXISTS (SELECT 1 FROM tab_puc AS a WHERE a.id_cod_puc = '250505');

SELECT fun_insert_puc('219505', 'PARTICULARES', FALSE,
       'Obligaciones con particulares (capital de los inversores). Tesorería la debita al devolver el capital.', FALSE, TRUE, NULL)
WHERE NOT EXISTS (SELECT 1 FROM tab_puc AS a WHERE a.id_cod_puc = '219505');

SELECT fun_insert_puc('530520', 'INTERESES', TRUE,
       'Intereses pagados a los inversores (gasto financiero).', FALSE, TRUE, NULL)
WHERE NOT EXISTS (SELECT 1 FROM tab_puc AS a WHERE a.id_cod_puc = '530520');

SELECT fun_insert_puc('236535', 'RENDIMIENTOS FINANCIEROS', FALSE,
       'Retención en la fuente sobre los intereses pagados a los inversores.', TRUE, TRUE, NULL)
WHERE NOT EXISTS (SELECT 1 FROM tab_puc AS a WHERE a.id_cod_puc = '236535');

-- ---------------------------------------------------------------------
-- 3. OPCIONAL (no se ejecuta): una cuenta auxiliar por cada cuenta bancaria
--    Sirve para que la conciliación bancaria de Contabilidad (que es por cuenta
--    del PUC) cuadre cuenta por cuenta. OJO: al crear hijas de 111005, la 111005
--    deja de ser auxiliar y hay que cambiar la cuenta BANCO en Parámetros de
--    Tesorería › Cuentas PUC (y asignar cada hija a su cuenta bancaria).
--    Pídalo a Contabilidad antes de hacerlo en el servidor.
-- ---------------------------------------------------------------------
-- SELECT fun_insert_puc('11100501', 'BANCOLOMBIA CTA CORRIENTE 0000000000', TRUE, 'Cuenta bancaria de la empresa', FALSE, TRUE, NULL)
-- WHERE NOT EXISTS (SELECT 1 FROM tab_puc AS a WHERE a.id_cod_puc = '11100501');

COMMIT;

-- Verificación: deben salir las 6 cuentas, activas y sin subcuentas
SELECT a.id_cod_puc, a.nom_cuenta,
       CASE WHEN a.ind_natura THEN 'Débito' ELSE 'Crédito' END AS naturaleza,
       CASE WHEN a.ind_req_tercero THEN 'Sí' ELSE 'No' END AS pide_tercero,
       CASE WHEN a.ind_estado THEN 'Activa' ELSE 'INACTIVA' END AS estado,
       (SELECT COUNT(h.id_cod_puc) FROM tab_puc AS h WHERE h.cod_superior = a.id_cod_puc AND h.ind_borrado = FALSE) AS subcuentas
FROM tab_puc AS a
WHERE a.id_cod_puc IN ('111005', '220505', '250505', '219505', '530520', '236535')
ORDER BY a.id_cod_puc;
