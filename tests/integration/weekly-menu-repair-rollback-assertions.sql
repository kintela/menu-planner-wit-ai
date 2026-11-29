DO $test$
BEGIN
  IF (SELECT count(*) FROM public.menu_items) <> 7
     OR (SELECT count(*) FROM public.weekly_menus WHERE extract(isodow FROM start_date)=7) <> 2
     OR EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='user_profiles' AND column_name='planner_ref')
     OR to_regclass('private.weekly_menu_repair_backup') IS NOT NULL THEN
    RAISE EXCEPTION 'la migración fallida dejó cambios parciales';
  END IF;
END;
$test$;
