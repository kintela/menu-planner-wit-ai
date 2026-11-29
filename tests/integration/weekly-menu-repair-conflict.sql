-- Datos sintéticos: una cena con dos platos no cabe en el modelo actual.
INSERT INTO public.menu_items (weekly_menu_id, recipe_id, day_of_week, meal_type, dish_order)
VALUES (2, 1, 1, 'cena', 1);
