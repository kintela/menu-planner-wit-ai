DO $test$
BEGIN
  IF (SELECT count(*) FROM public.weekly_menus) <> 3
     OR (SELECT count(*) FROM public.menu_items) <> 6
     OR (SELECT count(*) FROM public.weekly_menus WHERE extract(isodow FROM start_date)=7) <> 2
     OR (SELECT count(*) FROM private.weekly_menu_repair_backup) <> 1
     OR EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='user_profiles' AND column_name='planner_ref') THEN
    RAISE EXCEPTION 'un fallo en el respaldo dejó cambios parciales';
  END IF;
END;
$test$;
