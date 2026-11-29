-- Se ejecuta únicamente en una base desechable con los fixtures sintéticos de #46.
-- Cualquier discrepancia aborta el ensayo antes de comunicar éxito.
DO $test$
BEGIN
  IF EXISTS (SELECT 1 FROM public.weekly_menus WHERE extract(isodow FROM start_date) <> 1 OR end_date <> start_date + 6) THEN
    RAISE EXCEPTION 'quedan semanas fuera de lunes a domingo';
  END IF;
  IF EXISTS (SELECT 1 FROM public.menu_items WHERE day_of_week NOT BETWEEN 0 AND 6 OR NOT ((meal_type = 'comida' AND dish_order IN (1, 2)) OR (meal_type = 'cena' AND dish_order = 1))) THEN
    RAISE EXCEPTION 'quedan huecos incompatibles';
  END IF;
  IF (SELECT count(*) FROM public.menu_items) <> 6 THEN
    RAISE EXCEPTION 'la adaptación perdió o duplicó platos';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.menu_items WHERE recipe_id = 2 AND dish_order = 2) THEN
    RAISE EXCEPTION 'no se conservó el plato con primer hueco ocupado';
  END IF;
  IF (SELECT count(*) FROM private.weekly_menu_repair_backup) <> 1 THEN
    RAISE EXCEPTION 'no se conservó la cabecera histórica coincidente';
  END IF;
  IF has_table_privilege('anon', 'public.menu_items', 'SELECT')
     OR has_function_privilege('anon', 'public.save_weekly_menu(date,jsonb,uuid)', 'EXECUTE')
     OR has_table_privilege('authenticated', 'public.menu_items', 'INSERT')
     OR has_table_privilege('authenticated', 'public.menu_items', 'UPDATE')
     OR has_table_privilege('authenticated', 'public.menu_items', 'DELETE')
     OR has_table_privilege('authenticated', 'public.menu_items', 'TRUNCATE') THEN
    RAISE EXCEPTION 'los permisos directos son excesivos';
  END IF;
  IF to_regprocedure('public.save_weekly_menu(date,jsonb,uuid)') IS NULL
     OR to_regprocedure('public.empty_weekly_menu(date,uuid)') IS NULL THEN
    RAISE EXCEPTION 'faltan las operaciones semanales';
  END IF;
END;
$test$;

BEGIN;
SELECT set_config('test.owner_ref', (SELECT planner_ref::text FROM public.user_profiles WHERE id='00000000-0000-4000-8000-000000000001'), true);
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
SELECT set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-000000000002', true);
DO $test$
BEGIN
  IF (SELECT count(*) FROM public.menu_items) <> 0 THEN
    RAISE EXCEPTION 'otro usuario puede ver elementos ajenos';
  END IF;
  IF (SELECT count(*) FROM public.weekly_menus) <> 0 THEN
    RAISE EXCEPTION 'otro usuario puede ver menús ajenos';
  END IF;
  BEGIN
    INSERT INTO public.menu_items (weekly_menu_id, recipe_id, day_of_week, meal_type, dish_order) VALUES (2, 1, 3, 'comida', 1);
    RAISE EXCEPTION 'otro usuario puede escribir directamente';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    PERFORM public.get_weekly_menu_snapshot('2026-01-05', current_setting('test.owner_ref')::uuid);
    RAISE EXCEPTION 'un usuario no administrador puede consultar un objetivo ajeno';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  PERFORM public.save_weekly_menu((date_trunc('week', CURRENT_DATE)::date + 21),
    '[{"day_of_week":0,"meal_type":"cena","dish_order":1,"recipe_id":2,"sacado_del_congelador":false}]'::jsonb, NULL);
  IF (SELECT count(*) FROM public.get_weekly_menu_snapshot((date_trunc('week', CURRENT_DATE)::date + 21), NULL) WHERE recipe_id = 2) <> 1 THEN
    RAISE EXCEPTION 'el usuario no administrador no puede gestionar su menú';
  END IF;
END;
$test$;
ROLLBACK;

BEGIN;
SELECT set_config('test.other_ref', (SELECT planner_ref::text FROM public.user_profiles WHERE id='00000000-0000-4000-8000-000000000002'), true);
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-000000000001","role":"authenticated"}', true);
SELECT set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-000000000001', true);
DO $test$
BEGIN
  IF (SELECT count(*) FROM public.menu_items) <> 6 THEN
    RAISE EXCEPTION 'el propietario no puede consultar sus platos';
  END IF;
  IF (SELECT count(*) FROM public.get_weekly_menu_snapshot('2026-01-05', NULL)) <> 3 THEN
    RAISE EXCEPTION 'no se puede leer el menú histórico adaptado';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.get_weekly_menu_admin_targets() WHERE target_ref=current_setting('test.other_ref')::uuid) THEN
    RAISE EXCEPTION 'el administrador no puede seleccionar el objetivo permitido';
  END IF;
  PERFORM public.save_weekly_menu((date_trunc('week', CURRENT_DATE)::date + 28),
    '[{"day_of_week":0,"meal_type":"cena","dish_order":1,"recipe_id":2,"sacado_del_congelador":false}]'::jsonb, current_setting('test.other_ref')::uuid);
  IF (SELECT count(*) FROM public.get_weekly_menu_snapshot((date_trunc('week', CURRENT_DATE)::date + 28), current_setting('test.other_ref')::uuid) WHERE recipe_id=2) <> 1 THEN
    RAISE EXCEPTION 'el administrador no puede gestionar el menú del objetivo';
  END IF;
  PERFORM public.save_weekly_menu((date_trunc('week', CURRENT_DATE)::date + 14),
    '[{"day_of_week":0,"meal_type":"comida","dish_order":1,"recipe_id":1,"sacado_del_congelador":true}]'::jsonb, NULL);
  IF (SELECT count(*) FROM public.get_weekly_menu_snapshot((date_trunc('week', CURRENT_DATE)::date + 14), NULL) WHERE recipe_id = 1 AND sacado_del_congelador) <> 1 THEN
    RAISE EXCEPTION 'el guardado no conservó el plato y la marca';
  END IF;
  IF NOT public.empty_weekly_menu((date_trunc('week', CURRENT_DATE)::date + 14), NULL) THEN
    RAISE EXCEPTION 'no se pudo vaciar el menú';
  END IF;
  IF (SELECT menu_exists FROM public.get_weekly_menu_snapshot((date_trunc('week', CURRENT_DATE)::date + 14), NULL) LIMIT 1) THEN
    RAISE EXCEPTION 'el menú sigue presente tras vaciarlo';
  END IF;
END;
$test$;
ROLLBACK;

BEGIN;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-000000000003', true);
DO $test$
BEGIN
  PERFORM public.save_weekly_menu((date_trunc('week', CURRENT_DATE)::date + 35),
    '[{"day_of_week":0,"meal_type":"cena","dish_order":1,"recipe_id":3,"sacado_del_congelador":false}]'::jsonb, NULL);
  IF (SELECT count(*) FROM public.get_weekly_menu_snapshot((date_trunc('week', CURRENT_DATE)::date + 35), NULL) WHERE recipe_id=3) <> 1 THEN
    RAISE EXCEPTION 'el usuario restringido no puede gestionar su menú';
  END IF;
END;
$test$;
ROLLBACK;
