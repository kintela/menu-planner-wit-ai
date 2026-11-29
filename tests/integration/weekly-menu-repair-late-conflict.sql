-- Obliga a fallar la inserción en el respaldo después de iniciar la transacción.
CREATE TABLE private.weekly_menu_repair_backup (
  original_id integer PRIMARY KEY,
  original_row jsonb NOT NULL,
  backed_up_at timestamptz NOT NULL DEFAULT statement_timestamp()
);
INSERT INTO private.weekly_menu_repair_backup (original_id, original_row) VALUES (1, '{}'::jsonb);
