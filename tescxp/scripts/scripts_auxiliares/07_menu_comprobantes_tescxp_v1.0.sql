-- =============================================================================
-- MENÚ: Tesorería › Comprobantes Contables                           (2026-12-04)
-- Archivo: tescxp/scripts/comprobantes/07_menu_comprobantes_tescxp_v1.0.sql
-- Pantalla: modules/tescxp/comprobantes_tescxp.php
--
-- Paso 6 de la guía (C9). No toca el menú principal del núcleo: agrega la opción
-- en el MISMO grupo donde está «Historial de pagos» (pagos_tescxp.php), con el
-- código siguiente libre de ese grupo.
-- Se puede correr varias veces: si el menú ya existe no se vuelve a crear y la
-- asignación no se repite.
--
-- A quién se le asigna:
--   - admin: lo hace el trigger de menús del núcleo al crearlo.
--   - Los usuarios que ya tienen «Historial de pagos»: son quienes importan la
--     respuesta del banco (el momento en que se generan los comprobantes).
--   - A los demás, desde la pantalla Menús de usuario.
-- =============================================================================
DO $$
DECLARE
    wwpadre     tab_menus.ind_id_padre%TYPE;
    wwprograma  tab_menus.nom_programa%TYPE;
    wwcodigo    INTEGER;
BEGIN
    -- ¿Ya existe?
    IF EXISTS (SELECT 1 FROM tab_menus AS m WHERE m.nom_programa LIKE '%tescxp/comprobantes_tescxp.php') THEN
        RAISE NOTICE 'El menú Comprobantes Contables de Tesorería ya existe.';
        RETURN;
    END IF;

    -- Grupo de «Historial de pagos» (o, si no está, el de cualquier pantalla de Tesorería)
    -- La ruta se toma de la de «Historial de pagos» (misma carpeta), así queda igual a las demás
    SELECT m.ind_id_padre, REPLACE(m.nom_programa, 'pagos_tescxp.php', 'comprobantes_tescxp.php')
      INTO wwpadre, wwprograma
    FROM tab_menus AS m
    WHERE m.nom_programa LIKE '%tescxp/pagos_tescxp.php'
    ORDER BY m.id_menu
    LIMIT 1;
    IF wwpadre IS NULL THEN
        SELECT m.ind_id_padre INTO wwpadre
        FROM tab_menus AS m
        WHERE m.nom_programa LIKE '%modules/tescxp/%'
        ORDER BY m.id_menu
        LIMIT 1;
    END IF;
    IF wwpadre IS NULL THEN
        RAISE EXCEPTION 'No se encontraron los menús de Tesorería (ninguna opción apunta a modules/tescxp/). Corra primero los menús del módulo.';
    END IF;

    -- Código siguiente del grupo (último tramo del id: 4.41.415 → 415)
    SELECT COALESCE(MAX(SUBSTRING(m.id_menu FROM '([0-9]+)$')::INTEGER), 0) + 1 INTO wwcodigo
    FROM tab_menus AS m
    WHERE m.ind_id_padre = wwpadre AND m.id_menu ~ '[0-9]+$';

    PERFORM fun_insert_menu(wwcodigo::VARCHAR, 'Comprobantes Contables'::VARCHAR, wwpadre::VARCHAR,
                            COALESCE(wwprograma, 'modules/tescxp/comprobantes_tescxp.php')::VARCHAR);
    RAISE NOTICE 'Menú creado: %.% → %', wwpadre, wwcodigo, COALESCE(wwprograma, 'modules/tescxp/comprobantes_tescxp.php');
END;
$$;

-- Asignarlo a quienes tienen «Historial de pagos» (fun_insert_menu_usuario asigna también los padres)
SELECT fun_insert_menu_usuario(mu.id_usuario, nuevo.id_menu)
  FROM tab_menu_usuarios AS mu
  JOIN tab_menus AS pag ON pag.id_menu = mu.id_menu AND pag.nom_programa LIKE '%tescxp/pagos_tescxp.php'
  JOIN tab_usuarios AS u ON u.id_usuario = mu.id_usuario AND u.ind_borrado = FALSE
 CROSS JOIN (SELECT m.id_menu FROM tab_menus AS m WHERE m.nom_programa LIKE '%tescxp/comprobantes_tescxp.php' LIMIT 1) AS nuevo
 WHERE NOT EXISTS (SELECT 1 FROM tab_menu_usuarios AS ya WHERE ya.id_usuario = mu.id_usuario AND ya.id_menu = nuevo.id_menu);

-- Verificación: el menú y quién lo tiene
SELECT m.id_menu, m.nom_menu, m.nom_programa,
       (SELECT STRING_AGG(mu.id_usuario, ', ' ORDER BY mu.id_usuario)
          FROM tab_menu_usuarios AS mu WHERE mu.id_menu = m.id_menu) AS usuarios
  FROM tab_menus AS m
 WHERE m.nom_programa LIKE '%tescxp/comprobantes_tescxp.php';
