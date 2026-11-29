# Reparación del planificador — issue #46

La migración `20261128000000_repair_weekly_menus.sql` corrige una discrepancia detectada en producción: la versión `20261025050000` figura en el historial, pero faltan parte de sus objetos y permanecen grants y políticas antiguas. No se debe volver a ejecutar la migración histórica ni modificar su registro.

## Antes de aplicar en remoto

La aplicación corresponde al usuario y requiere autorización independiente. No ejecutar hasta haber validado la migración y completado estas comprobaciones:

1. Confirmar el proyecto y la rama de base de datos de destino. Revisar las migraciones pendientes y no aplicar otras de forma accidental.
2. Obtener una copia de seguridad completa y verificable de la base, incluidos datos, esquema y registro de migraciones; confirmar el procedimiento de recuperación y su impacto sobre los cambios posteriores. El respaldo de una cabecera que crea esta migración no sustituye esa copia completa.
3. Reservar una ventana de mantenimiento y evitar escrituras durante la aplicación. La migración bloquea las tablas de menús, elementos y perfiles hasta el final de su transacción; podría esperar a operaciones en curso y bloquear temporalmente solicitudes de la aplicación.
4. Verificar que las condiciones aún son las esperadas. La migración comprueba definiciones de funciones y restricciones, políticas desconocidas, referencias, triggers, datos históricos y colisiones bajo bloqueo. Si detecta una diferencia o falta de espacio para un plato, aborta: guardar el error y revisar antes de reintentar, sin eliminar ni modificar datos manualmente para forzarla.

## Aplicación y verificación

Aplicar **solo** la nueva migración mediante el procedimiento de migraciones del proyecto, ejecutado manualmente por el usuario. Asegurarse de que la versión `20261128000000` queda registrada una sola vez después de su ejecución íntegra. Si se utiliza el editor SQL, la ejecución del archivo y el registro de la versión son operaciones distintas: no registrar la versión como aplicada hasta confirmar que la transacción terminó con `COMMIT` y que sus comprobaciones posteriores han pasado. No marcar como aplicadas las migraciones antiguas ni alterar su historial para ocultar discrepancias.

Tras la ejecución, comprobar:

- El planificador abre la semana actual y una semana histórica adaptada; el menú histórico y sus recetas siguen visibles.
- Comprobar con cuentas y operaciones reales autorizadas que el planificador funciona y que el administrador puede seleccionar el objetivo permitido. Las pruebas de guardado, vaciado y acceso ajeno se realizan en el entorno aislado, sin crear datos de prueba en producción.
- El acceso directo de `anon` y la escritura directa de `authenticated` sobre `weekly_menus` y `menu_items` están revocados, incluidas operaciones `TRUNCATE`; las políticas de lectura comprueban propietario o administración y rol autorizado.
- El menú vacío coincidente se ha conservado como una fila JSON en `private.weekly_menu_repair_backup`. La tabla queda sin privilegios para `PUBLIC`, `anon` ni `authenticated` y no debe exponerse en la API. La fila conserva los campos originales de la cabecera y su identificador.
- El registro de migraciones y el esquema real concuerdan. Revisar los registros de errores y actualizar `MEMORY.md` solo cuando el resultado esté confirmado.

Si algo falla, no repetir a ciegas: comprobar si la transacción terminó o revirtió, el estado de los menús, del respaldo y del registro de migraciones. La recuperación completa debe seguir el procedimiento de la copia de seguridad verificada; restaurar una copia puede afectar a cambios posteriores. El JSON privado permite examinar la cabecera retirada, pero reinsertarla directamente mientras exista la misma semana entraría en conflicto con la unicidad y requiere un plan de recuperación específico.

## Ensayos locales de desarrollo

Usar una instancia PostgreSQL desechable y sin red basada en la misma imagen de Supabase, nunca la base de producción ni un stack con datos existentes. Cargar `tests/integration/weekly-menu-repair-fixture.sql`, ejecutar la migración y después `tests/integration/weekly-menu-repair-assertions.sql` con `psql -v ON_ERROR_STOP=1`. Los otros archivos `weekly-menu-repair-*` reproducen colisiones y comprueban rollback; cada caso requiere una base sintética limpia. La prueba completa debe incluir una base que ya tenga el contrato correcto, acceso entre roles y guardados concurrentes.
