-- Reparación de la migración semanal registrada parcialmente (issue #46).
-- Ejecutar exclusivamente con una copia de seguridad y el procedimiento aprobado.
BEGIN;
LOCK TABLE public.weekly_menus, public.menu_items, public.user_profiles IN ACCESS EXCLUSIVE MODE;

-- Se acepta únicamente el esquema incompleto observado o uno ya actualizado.
DO $check$
DECLARE legacy boolean; modern boolean;
BEGIN
  SELECT NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='user_profiles' AND column_name='planner_ref')
    AND to_regprocedure('public.save_weekly_menu(date,jsonb,uuid)') IS NULL
    AND to_regprocedure('public.empty_weekly_menu(date,uuid)') IS NULL INTO legacy;
  SELECT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='user_profiles' AND column_name='planner_ref' AND data_type='uuid' AND is_nullable='NO')
    AND to_regprocedure('public.save_weekly_menu(date,jsonb,uuid)') IS NOT NULL
    AND to_regprocedure('public.empty_weekly_menu(date,uuid)') IS NOT NULL
    AND EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.weekly_menus'::regclass AND conname='weekly_menus_user_start_date_key')
    AND EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.menu_items'::regclass AND conname='menu_items_slot_check') INTO modern;
  IF NOT (legacy OR modern) THEN RAISE EXCEPTION 'WM_REPAIR_UNEXPECTED_SCHEMA'; END IF;
  IF to_regprocedure('public.weekly_menu_actor_is_authorized()') IS NULL
    OR to_regprocedure('private.weekly_menu_profile_is_authorized(uuid)') IS NULL
    OR to_regprocedure('public.resolve_weekly_menu_target(uuid)') IS NULL THEN
    RAISE EXCEPTION 'WM_REPAIR_MISSING_AUTHORIZATION';
  END IF;
  -- Rechazar definiciones diferentes a las aprobadas: no se sustituyen a ciegas.
  IF EXISTS (
    SELECT 1 FROM (VALUES
      ('private.weekly_menu_profile_is_authorized(uuid)', '1ac0cd5ba261110f6da83cab6ae527d2'),
      ('public.weekly_menu_actor_is_authorized()', 'c074ee221436ed1efd4ad8af6e5dd4a0'),
      ('public.resolve_weekly_menu_target(uuid)', '4af6aa0a4ad71d0081f4812dd919823e'),
      ('public.current_user_is_admin()', '371f2bbd9aa89ceae4961f4586a1e1ef'),
      ('public.get_weekly_menu_snapshot(date,uuid)', '3f6d1516b492236b3522194868566ff3'),
      ('public.get_weekly_menu_sources(uuid)', 'fee618dca90cf006cc46ad0b43a2d343'),
      ('public.get_weekly_menu_admin_targets()', 'ef6d4910faf7555f821364d93dd4ba20')
    ) AS expected(signature, body_hash)
    LEFT JOIN pg_proc p ON p.oid=to_regprocedure(expected.signature)
    WHERE p.oid IS NULL OR md5(p.prosrc)<>expected.body_hash OR NOT p.prosecdef
       OR NOT coalesce(p.proconfig @> ARRAY['search_path=""'], false)
  ) THEN RAISE EXCEPTION 'WM_REPAIR_UNEXPECTED_AUTHORIZATION'; END IF;
  IF EXISTS (
    SELECT 1 FROM (VALUES
      ('public.protect_planner_ref()', '1350fa526366386c9fd7a60cc8f93ee8', false),
      ('public.madrid_current_week_start()', 'ec6a942f6a4231d86287dccb38952ce9', true),
      ('public.save_weekly_menu(date,jsonb,uuid)', 'de6bc4113fea1920f17bb897bb16ef1d', true),
      ('public.empty_weekly_menu(date,uuid)', '3b396c05ac150b734480c5a7cd9f323c', true)
    ) AS expected(signature, body_hash, is_definer)
    JOIN pg_proc p ON p.oid=to_regprocedure(expected.signature)
    WHERE md5(p.prosrc)<>expected.body_hash OR p.prosecdef<>expected.is_definer
       OR NOT coalesce(p.proconfig @> ARRAY['search_path=""'], false)
  ) THEN RAISE EXCEPTION 'WM_REPAIR_UNEXPECTED_FUNCTION'; END IF;
  IF EXISTS (
    SELECT 1 FROM (VALUES
      ('public.user_profiles', 'user_profiles_planner_ref_key', 'UNIQUE (planner_ref)'),
      ('public.weekly_menus', 'weekly_menus_user_start_date_key', 'UNIQUE (user_id, start_date)'),
      ('public.weekly_menus', 'weekly_menus_start_date_monday_check', 'CHECK ((EXTRACT(isodow FROM start_date) = (1)::numeric))'),
      ('public.weekly_menus', 'weekly_menus_end_date_check', 'CHECK ((end_date = (start_date + 6)))'),
      ('public.menu_items', 'menu_items_slot_check', 'CHECK ((((day_of_week >= 0) AND (day_of_week <= 6)) AND ((((meal_type)::text = ''comida''::text) AND (dish_order = ANY (ARRAY[1, 2]))) OR (((meal_type)::text = ''cena''::text) AND (dish_order = 1)))))')
    ) AS expected(table_name, constraint_name, definition)
    JOIN pg_constraint c ON c.conrelid=to_regclass(expected.table_name) AND c.conname=expected.constraint_name
    WHERE pg_get_constraintdef(c.oid)<>expected.definition OR NOT c.convalidated
  ) THEN RAISE EXCEPTION 'WM_REPAIR_UNEXPECTED_CONSTRAINT'; END IF;
  IF modern AND NOT EXISTS (
    SELECT 1 FROM pg_attribute a JOIN pg_attrdef d ON d.adrelid=a.attrelid AND d.adnum=a.attnum
    WHERE a.attrelid='public.user_profiles'::regclass AND a.attname='planner_ref'
      AND pg_get_expr(d.adbin,d.adrelid)='gen_random_uuid()'
  ) THEN RAISE EXCEPTION 'WM_REPAIR_UNEXPECTED_PLANNER_DEFAULT'; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.menu_items'::regclass AND conname='menu_items_recipe_id_fkey' AND contype='f' AND confrelid='public.recipes'::regclass AND confdeltype='a')
    OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.menu_items'::regclass AND conname='menu_items_weekly_menu_id_fkey' AND contype='f' AND confrelid='public.weekly_menus'::regclass AND confdeltype='c') THEN
    RAISE EXCEPTION 'WM_REPAIR_UNEXPECTED_FOREIGN_KEYS';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_constraint WHERE contype='f' AND confrelid='public.weekly_menus'::regclass AND conrelid<>'public.menu_items'::regclass)
    OR EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid IN ('public.weekly_menus'::regclass, 'public.menu_items'::regclass) AND NOT tgisinternal AND tgenabled <> 'D') THEN
    RAISE EXCEPTION 'WM_REPAIR_UNEXPECTED_DEPENDENCIES';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid='public.user_profiles'::regclass AND tgname='protect_planner_ref_before_write' AND NOT tgisinternal
    AND (tgfoid IS DISTINCT FROM to_regprocedure('public.protect_planner_ref()') OR tgtype<>23 OR tgenabled<>'O'
      OR position('UPDATE OF planner_ref' IN pg_get_triggerdef(oid))=0)) THEN
    RAISE EXCEPTION 'WM_REPAIR_UNEXPECTED_TRIGGER';
  END IF;
  IF to_regclass('private.weekly_menu_repair_backup') IS NOT NULL AND (
    NOT EXISTS (SELECT 1 FROM pg_class c JOIN pg_roles r ON r.oid=c.relowner WHERE c.oid=to_regclass('private.weekly_menu_repair_backup') AND c.relkind='r' AND r.rolname='postgres')
    OR (SELECT count(*) FROM information_schema.columns WHERE table_schema='private' AND table_name='weekly_menu_repair_backup')<>3
    OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid=to_regclass('private.weekly_menu_repair_backup') AND contype='p' AND pg_get_constraintdef(oid)='PRIMARY KEY (original_id)')
    OR EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid=to_regclass('private.weekly_menu_repair_backup') AND NOT tgisinternal)
  ) THEN RAISE EXCEPTION 'WM_REPAIR_UNEXPECTED_BACKUP'; END IF;
  IF EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename IN ('weekly_menus','menu_items') AND policyname NOT IN (
    'simple_policy_for_authenticated','weekly menus select managed','menu items select managed',
    'Authenticated users can view menu_items','Authenticated users can insert menu_items',
    'Authenticated users can update menu_items','Authenticated users can delete menu_items'
  )) THEN RAISE EXCEPTION 'WM_REPAIR_UNKNOWN_POLICY'; END IF;
  IF EXISTS (SELECT 1 FROM public.weekly_menus WHERE user_id IS NULL OR (extract(isodow FROM start_date) NOT IN (1,7)) OR end_date<>start_date+6)
    OR EXISTS (SELECT 1 FROM public.menu_items WHERE weekly_menu_id IS NULL OR recipe_id IS NULL OR day_of_week NOT BETWEEN 0 AND 6 OR meal_type NOT IN ('comida','cena') OR dish_order NOT IN (0,1,2) OR (meal_type='cena' AND dish_order=2))
    OR EXISTS (SELECT 1 FROM public.weekly_menus m LEFT JOIN auth.users u ON u.id=m.user_id LEFT JOIN public.user_profiles p ON p.id=m.user_id WHERE u.id IS NULL OR p.id IS NULL)
    OR EXISTS (SELECT 1 FROM public.menu_items i LEFT JOIN public.weekly_menus m ON m.id=i.weekly_menu_id LEFT JOIN public.recipes r ON r.id=i.recipe_id WHERE m.id IS NULL OR r.id IS NULL)
    OR EXISTS (SELECT 1 FROM public.weekly_menus GROUP BY user_id,start_date HAVING count(*)>1) THEN
    RAISE EXCEPTION 'WM_REPAIR_INVALID_DATA';
  END IF;
  -- Solo se puede retirar una cabecera dominical si está vacía y existe el lunes.
  IF EXISTS (SELECT 1 FROM public.weekly_menus a JOIN public.weekly_menus b ON b.user_id=a.user_id AND b.start_date=a.start_date+1 WHERE extract(isodow FROM a.start_date)=7 AND EXISTS (SELECT 1 FROM public.menu_items i WHERE i.weekly_menu_id=a.id)) THEN
    RAISE EXCEPTION 'WM_REPAIR_COLLIDING_MENU';
  END IF;
  IF EXISTS (SELECT 1 FROM public.menu_items a JOIN public.menu_items b ON b.weekly_menu_id=a.weekly_menu_id AND b.day_of_week=a.day_of_week AND b.meal_type=a.meal_type AND b.dish_order=1 WHERE a.dish_order=0 AND (a.meal_type='cena' OR EXISTS (SELECT 1 FROM public.menu_items c WHERE c.weekly_menu_id=a.weekly_menu_id AND c.day_of_week=a.day_of_week AND c.meal_type=a.meal_type AND c.dish_order=2))) THEN
    RAISE EXCEPTION 'WM_REPAIR_COLLIDING_SLOT';
  END IF;
END $check$;

CREATE SCHEMA IF NOT EXISTS private AUTHORIZATION postgres;
CREATE TABLE IF NOT EXISTS private.weekly_menu_repair_backup (
  original_id integer PRIMARY KEY, original_row jsonb NOT NULL, backed_up_at timestamptz NOT NULL DEFAULT statement_timestamp()
);
REVOKE ALL ON TABLE private.weekly_menu_repair_backup FROM PUBLIC, anon, authenticated;

WITH archived AS (
  DELETE FROM public.weekly_menus a
  USING public.weekly_menus b
  WHERE b.user_id=a.user_id AND b.start_date=a.start_date+1 AND extract(isodow FROM a.start_date)=7
    AND NOT EXISTS (SELECT 1 FROM public.menu_items i WHERE i.weekly_menu_id=a.id)
  RETURNING a.*
)
INSERT INTO private.weekly_menu_repair_backup (original_id, original_row)
SELECT id, to_jsonb(archived) FROM archived;

UPDATE public.weekly_menus SET start_date=start_date+1, end_date=start_date+7 WHERE extract(isodow FROM start_date)=7;
UPDATE public.menu_items a SET dish_order=CASE WHEN a.meal_type='comida' AND EXISTS
  (SELECT 1 FROM public.menu_items b WHERE b.weekly_menu_id=a.weekly_menu_id AND b.day_of_week=a.day_of_week AND b.meal_type=a.meal_type AND b.dish_order=1) THEN 2 ELSE 1 END
WHERE a.dish_order=0;

ALTER TABLE public.user_profiles ADD COLUMN IF NOT EXISTS planner_ref uuid NOT NULL DEFAULT gen_random_uuid();
DO $constraints$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.user_profiles'::regclass AND conname='user_profiles_planner_ref_key') THEN
    ALTER TABLE public.user_profiles ADD CONSTRAINT user_profiles_planner_ref_key UNIQUE (planner_ref);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.weekly_menus'::regclass AND conname='weekly_menus_user_start_date_key') THEN
    ALTER TABLE public.weekly_menus ADD CONSTRAINT weekly_menus_user_start_date_key UNIQUE (user_id,start_date);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.weekly_menus'::regclass AND conname='weekly_menus_start_date_monday_check') THEN
    ALTER TABLE public.weekly_menus ADD CONSTRAINT weekly_menus_start_date_monday_check CHECK (extract(isodow FROM start_date)=1);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.weekly_menus'::regclass AND conname='weekly_menus_end_date_check') THEN
    ALTER TABLE public.weekly_menus ADD CONSTRAINT weekly_menus_end_date_check CHECK (end_date=start_date+6);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.menu_items'::regclass AND conname='menu_items_slot_check') THEN
    ALTER TABLE public.menu_items ADD CONSTRAINT menu_items_slot_check CHECK (day_of_week BETWEEN 0 AND 6 AND ((meal_type='comida' AND dish_order IN (1,2)) OR (meal_type='cena' AND dish_order=1)));
  END IF;
END $constraints$;
ALTER TABLE public.weekly_menus ALTER COLUMN user_id SET NOT NULL;
ALTER TABLE public.menu_items ALTER COLUMN weekly_menu_id SET NOT NULL, ALTER COLUMN recipe_id SET NOT NULL;

DO $install$ BEGIN IF to_regprocedure('public.protect_planner_ref()') IS NULL THEN EXECUTE $ddl$CREATE OR REPLACE FUNCTION public.protect_planner_ref()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $function$
BEGIN
  IF TG_OP = 'INSERT' THEN
    NEW.planner_ref := pg_catalog.gen_random_uuid();
  ELSIF NEW.planner_ref IS DISTINCT FROM OLD.planner_ref THEN
    RAISE EXCEPTION 'WM_PLANNER_REF_IMMUTABLE'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  RETURN NEW;
END;
$function$;$ddl$; END IF; END $install$;

DO $install$ BEGIN IF to_regprocedure('public.madrid_current_week_start()') IS NULL THEN EXECUTE $ddl$CREATE OR REPLACE FUNCTION public.madrid_current_week_start()
RETURNS date
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT madrid_today - (extract(isodow FROM madrid_today)::integer - 1)
  FROM (
    SELECT pg_catalog.timezone('Europe/Madrid', statement_timestamp())::date AS madrid_today
  ) AS clock;
$function$;$ddl$; END IF; END $install$;

DO $install$ BEGIN IF to_regprocedure('public.save_weekly_menu(date,jsonb,uuid)') IS NULL THEN EXECUTE $ddl$CREATE OR REPLACE FUNCTION public.save_weekly_menu(
  p_start_date date,
  p_slots jsonb,
  p_target_ref uuid DEFAULT NULL
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_owner_id uuid;
  v_menu_id integer;
  v_slot jsonb;
BEGIN
  v_owner_id := public.resolve_weekly_menu_target(p_target_ref);

  IF p_start_date IS NULL
     OR extract(isodow FROM p_start_date) <> 1 THEN
    RAISE EXCEPTION 'WM_INVALID_WEEK'
      USING ERRCODE = 'invalid_parameter_value';
  END IF;

  IF p_start_date < public.madrid_current_week_start() THEN
    RAISE EXCEPTION 'WM_PAST_WEEK'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF p_slots IS NULL OR jsonb_typeof(p_slots) <> 'array' THEN
    RAISE EXCEPTION 'WM_INVALID_SLOTS'
      USING ERRCODE = 'invalid_parameter_value';
  END IF;

  IF jsonb_array_length(p_slots) > 21 THEN
    RAISE EXCEPTION 'WM_INVALID_SLOTS'
      USING ERRCODE = 'invalid_parameter_value';
  END IF;

  FOR v_slot IN SELECT value FROM jsonb_array_elements(p_slots)
  LOOP
    IF jsonb_typeof(v_slot) <> 'object'
       OR NOT (v_slot ?& ARRAY[
         'day_of_week', 'meal_type', 'dish_order', 'recipe_id', 'sacado_del_congelador'
       ])
       OR (v_slot - ARRAY[
         'day_of_week', 'meal_type', 'dish_order', 'recipe_id', 'sacado_del_congelador'
       ]) <> '{}'::jsonb
       OR jsonb_typeof(v_slot->'day_of_week') <> 'number'
       OR jsonb_typeof(v_slot->'meal_type') <> 'string'
       OR jsonb_typeof(v_slot->'dish_order') <> 'number'
       OR jsonb_typeof(v_slot->'recipe_id') <> 'number'
       OR jsonb_typeof(v_slot->'sacado_del_congelador') <> 'boolean'
       OR (v_slot->>'day_of_week') !~ '^[0-6]$'
       OR (v_slot->>'dish_order') !~ '^[12]$'
       OR (v_slot->>'recipe_id') !~ '^[1-9][0-9]*$'
       OR (v_slot->>'recipe_id')::numeric > 2147483647
       OR NOT (
         ((v_slot->>'meal_type') = 'comida' AND (v_slot->>'dish_order') IN ('1', '2'))
         OR ((v_slot->>'meal_type') = 'cena' AND (v_slot->>'dish_order') = '1')
       ) THEN
      RAISE EXCEPTION 'WM_INVALID_SLOTS'
        USING ERRCODE = 'invalid_parameter_value';
    END IF;
  END LOOP;

  IF (
    SELECT count(*) <> count(DISTINCT (
      slot->>'day_of_week', slot->>'meal_type', slot->>'dish_order'
    ))
    FROM jsonb_array_elements(p_slots) AS slots(slot)
  ) THEN
    RAISE EXCEPTION 'WM_DUPLICATE_SLOT'
      USING ERRCODE = 'invalid_parameter_value';
  END IF;

  PERFORM recipe.id
  FROM public.recipes AS recipe
  WHERE recipe.id IN (
    SELECT (slot->>'recipe_id')::integer
    FROM jsonb_array_elements(p_slots) AS slots(slot)
  )
  ORDER BY recipe.id
  FOR KEY SHARE;

  IF EXISTS (
    SELECT 1
    FROM jsonb_array_elements(p_slots) AS slots(slot)
    WHERE NOT EXISTS (
      SELECT 1
      FROM public.recipes AS recipe
      WHERE recipe.id = (slot->>'recipe_id')::integer
    )
  ) THEN
    RAISE EXCEPTION 'WM_RECIPE_UNAVAILABLE'
      USING ERRCODE = 'foreign_key_violation';
  END IF;

  PERFORM pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(v_owner_id::text || ':' || p_start_date::text, 0)
  );

  IF jsonb_array_length(p_slots) = 0 THEN
    DELETE FROM public.weekly_menus
    WHERE user_id = v_owner_id
      AND start_date = p_start_date;
    RETURN NULL;
  END IF;

  INSERT INTO public.weekly_menus (
    start_date, end_date, user_id, is_saved, saved_at
  )
  VALUES (
    p_start_date, p_start_date + 6, v_owner_id, true, statement_timestamp()
  )
  ON CONFLICT (user_id, start_date) DO UPDATE
  SET end_date = EXCLUDED.end_date,
      is_saved = true,
      saved_at = statement_timestamp()
  RETURNING id INTO v_menu_id;

  DELETE FROM public.menu_items
  WHERE weekly_menu_id = v_menu_id;

  INSERT INTO public.menu_items (
    weekly_menu_id,
    recipe_id,
    day_of_week,
    meal_type,
    dish_order,
    sacado_del_congelador
  )
  SELECT
    v_menu_id,
    (slot->>'recipe_id')::integer,
    (slot->>'day_of_week')::integer,
    slot->>'meal_type',
    (slot->>'dish_order')::integer,
    (slot->>'sacado_del_congelador')::boolean
  FROM jsonb_array_elements(p_slots) AS slots(slot);

  RETURN v_menu_id;
END;
$function$;$ddl$; END IF; END $install$;

DO $install$ BEGIN IF to_regprocedure('public.empty_weekly_menu(date,uuid)') IS NULL THEN EXECUTE $ddl$CREATE OR REPLACE FUNCTION public.empty_weekly_menu(
  p_start_date date,
  p_target_ref uuid DEFAULT NULL
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_owner_id uuid;
  v_deleted_count integer;
BEGIN
  v_owner_id := public.resolve_weekly_menu_target(p_target_ref);

  IF p_start_date IS NULL
     OR extract(isodow FROM p_start_date) <> 1 THEN
    RAISE EXCEPTION 'WM_INVALID_WEEK'
      USING ERRCODE = 'invalid_parameter_value';
  END IF;

  IF p_start_date < public.madrid_current_week_start() THEN
    RAISE EXCEPTION 'WM_PAST_WEEK'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  PERFORM pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(v_owner_id::text || ':' || p_start_date::text, 0)
  );

  DELETE FROM public.weekly_menus
  WHERE user_id = v_owner_id
    AND start_date = p_start_date;

  GET DIAGNOSTICS v_deleted_count = ROW_COUNT;
  RETURN v_deleted_count > 0;
END;
$function$;$ddl$; END IF; END $install$;

DO $trigger$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid='public.user_profiles'::regclass AND tgname='protect_planner_ref_before_write' AND NOT tgisinternal) THEN
    CREATE TRIGGER protect_planner_ref_before_write BEFORE INSERT OR UPDATE OF planner_ref ON public.user_profiles FOR EACH ROW EXECUTE FUNCTION public.protect_planner_ref();
  END IF;
END $trigger$;
REVOKE ALL ON FUNCTION public.protect_planner_ref() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.madrid_current_week_start() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.save_weekly_menu(date,jsonb,uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.empty_weekly_menu(date,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.save_weekly_menu(date,jsonb,uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.empty_weekly_menu(date,uuid) TO authenticated;

DROP POLICY IF EXISTS "simple_policy_for_authenticated" ON public.weekly_menus;
DROP POLICY IF EXISTS "Authenticated users can view menu_items" ON public.menu_items;
DROP POLICY IF EXISTS "Authenticated users can insert menu_items" ON public.menu_items;
DROP POLICY IF EXISTS "Authenticated users can update menu_items" ON public.menu_items;
DROP POLICY IF EXISTS "Authenticated users can delete menu_items" ON public.menu_items;
DROP POLICY IF EXISTS "weekly menus select managed" ON public.weekly_menus;
CREATE POLICY "weekly menus select managed" ON public.weekly_menus FOR SELECT TO authenticated
USING (public.weekly_menu_actor_is_authorized() AND private.weekly_menu_profile_is_authorized(user_id) AND (user_id=auth.uid() OR public.current_user_is_admin()));
DROP POLICY IF EXISTS "menu items select managed" ON public.menu_items;
CREATE POLICY "menu items select managed" ON public.menu_items FOR SELECT TO authenticated
USING (public.weekly_menu_actor_is_authorized() AND EXISTS (SELECT 1 FROM public.weekly_menus menu WHERE menu.id=weekly_menu_id AND private.weekly_menu_profile_is_authorized(menu.user_id) AND (menu.user_id=auth.uid() OR public.current_user_is_admin())));
REVOKE ALL PRIVILEGES ON TABLE public.weekly_menus, public.menu_items FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.weekly_menus, public.menu_items TO authenticated;
REVOKE ALL PRIVILEGES ON SEQUENCE public.weekly_menus_id_seq, public.menu_items_id_seq FROM PUBLIC, anon, authenticated;
COMMIT;
