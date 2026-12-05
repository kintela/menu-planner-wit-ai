# Guía del repositorio

Reglas para agentes de IA que trabajan sobre este proyecto. Contiene lo que rompe producción si se ignora y lo que no se puede deducir leyendo el código. Todo lo demás vive en los documentos y skills que se enlazan abajo.

## Qué es esto

Aplicación web multiusuario (Next.js 16, React 19, TypeScript, Supabase, Vercel) para gestión doméstica de recetas, menús semanales e inventario de congeladores, con alertas automáticas y generación de menús mediante OpenAI.

El objetivo es centralizar esa gestión en una sola herramienta. Las nuevas funcionalidades se integran en el modelo existente, sin crear arquitecturas paralelas.

## Antes de tocar nada: dónde está el contexto

Lee primero `MEMORY.md`: estado actual, decisiones vigentes, problemas conocidos y decisiones pendientes. Actualízalo solo cuando cambie la funcionalidad disponible, una decisión de arquitectura, un problema conocido, una decisión pendiente o una integración crítica. No lo uses como historial de commits.

| Si vas a tocar… | Lee antes |
|---|---|
| Specs, planes o tareas de `specs/` | skill `sdd` |
| Esquema, RLS, migraciones, service-role, CLI de Supabase | skill `supabase-db` y `docs/DATABASE.md` |
| Sesiones, cookies, roles, permisos, `lib/auth*`, `lib/supabase/*` | skill `auth` y `docs/AUTH.md` |
| Congeladores, cajones, elementos y sus APIs o UI | skill `congeladores` y `specs/005-*` |
| OpenAI, cron de alertas, `vercel.json`, correo | skill `openai-cron` |
| Arquitectura general y flujos | `docs/ARCHITECTURE.md` |

Las specs SDD viven en `specs/NNN-*/` (`spec.md`, `plan.md`, `tasks.md`) y el estado detallado de cada tarea está en su `tasks.md`.

## Lo que puede causar daño real

- **`/api/cron/freezer-alerts` envía correos de verdad.** Vercel la ejecuta a diario. No la ejecutes, modifiques ni pruebes sin revisar antes sus efectos secundarios.
- **`SUPABASE_SERVICE_ROLE_KEY` y `OPENAI_API_KEY` son exclusivamente de servidor.** Nunca en cliente, en `NEXT_PUBLIC_*`, en respuestas de API ni en logs. No uses el service-role como atajo para esquivar RLS.
- **Nunca asumas que un script de `scripts/*.sql` se ha ejecutado**, ni que coincide con el estado real de producción.
- **No ejecutes operaciones SQL destructivas** (`DROP`, `TRUNCATE`, `DELETE` masivos) ni scripts contra producción sin autorización explícita. No borres datos de Supabase para hacer pruebas.
- **No despliegues a producción** ni modifiques su configuración en Vercel sin autorización explícita. No uses producción como entorno de pruebas.
- **No elimines archivos, rutas, funcionalidades, tablas o columnas** sin autorización explícita.
- Nunca muestres, codifiques, registres ni subas a Git secretos de ningún tipo. Trata `.env.local` como archivo sensible y no lo modifiques salvo petición explícita.

## Secretos

Si una funcionalidad necesita una variable de entorno nueva: indica el nombre propuesto, su finalidad, si es de cliente o de servidor y dónde debe configurarse. No inventes un valor secreto real ni lo incluyas en ejemplos.

Variables requeridas en `.env.local`: `NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`, `OPENAI_API_KEY`.

## Comandos y verificación

- `npm` y `package-lock.json`. `npm run dev`, `npm run build`, `npm start`.
- **`npm run lint` usa `scripts/run-eslint.cjs`, no `next lint`.** El wrapper analiza siempre `.` y **no reenvía argumentos de archivo**. Para un archivo concreto: `npx eslint path/to/file.tsx`.
- **`next.config.mjs` desactiva los errores de TypeScript en build: que `npm run build` termine bien NO significa que el proyecto sea type-safe.** Ejecuta `npx tsc --noEmit` aparte. Arrastra deuda preexistente ajena a tu cambio.
- **El gate real de tests es `node --test`.** No existe script `npm test`.
- **Jest está roto y no debe considerarse fiable:** falta `jest-environment-jsdom`, la configuración usa `moduleNameMapping` en vez de `moduleNameMapper` y `tests/run-tests.ts` referencia scripts inexistentes. Jest solo descubre `tests/**/*.test.{js,jsx,ts,tsx}`, y `e2e` forma parte de esa suite sin runner de navegador propio.

Tras cambios relevantes ejecuta al menos `npx tsc --noEmit` y `npm run lint`; añade `npm run build` si afectan a compilación, routing, componentes, APIs, configuración, dependencias o despliegue.

**Nunca afirmes que una verificación se ha hecho si no has ejecutado el comando, ni que los tests pasan si no se han ejecutado realmente.** Si una comprobación falla, di qué comando ejecutaste, cuál fue el error, si lo causó tu cambio o ya existía, y si impide dar la tarea por verificada.

## Contratos que no se rompen

- **`menu_items -> menu_ids`**: `app/recipes/page.tsx` transforma los datos antes de pasarlos a `components/recipes-page-client.tsx`. No cambies ese contrato sin revisar todos sus consumidores.
- Los nombres de tablas y columnas de congeladores están **en castellano** (`congeladores`, `cajones_congelador`, `elementos_cajon`). No renombrar sin migración aprobada.
- Preserva los contratos existentes entre Server y Client Components, entre APIs y consumidores, y entre Supabase y la aplicación. No cambies nombres de propiedades ni formatos de respuesta sin revisar antes quién los consume.
- No elimines código aparentemente no usado sin comprobar si lo importa algo dinámicamente, una API, un cron o un script, o si da compatibilidad con funcionalidad antigua. Ten especial cuidado con el fallback de propietarios históricos de congeladores.

## Autorización

Las comprobaciones de permisos se hacen **en servidor**. Ocultar una funcionalidad en la interfaz no la protege, y `middleware.ts` refresca cookies pero no es una barrera de autorización. No elimines ni debilites comprobaciones de autenticación, autorización, propiedad, roles o permisos.

Las APIs no devuelven al navegador stack traces, secretos, credenciales, información interna ni detalles SQL innecesarios. Antes de modificar una API protegida, comprueba autenticación, autorización, validación de entrada, acceso a datos, efectos secundarios y qué información sensible podría devolver.

## Alcance del trabajo

Antes de modificar código, inspecciona los archivos implicados y entiende cómo funciona hoy. Modifica solo lo necesario para la tarea: no reformatees archivos ajenos, no renombres sin motivo, no reorganices carpetas ni actualices dependencias de paso. Si detectas otro problema, **infórmalo pero no lo corrijas** salvo que sea necesario para completar la tarea.

No añadas dependencias npm sin explicar antes por qué son necesarias y si puede resolverse con lo ya instalado o con APIs nativas. No actualices Next.js, React, Supabase, el SDK de OpenAI, ESLint, Jest, TypeScript ni otras librerías principales por iniciativa propia, ni ejecutes `npm update` o equivalentes.

Para cambios no triviales, antes de editar: explica la implementación actual, qué archivos tocarás, el enfoque propuesto, los efectos secundarios y si afecta a Supabase, base de datos, autenticación, autorización, variables de entorno, servicios externos, APIs, OpenAI, Vercel o procesos cron. Cuando haya varias soluciones, elige la que requiera menos cambios y respete mejor la arquitectura actual.

**Si el usuario pide primero un análisis o un plan, no modifiques ningún archivo hasta tener autorización para implementar.**

## Git

Mantén los cambios limitados a la tarea y sigue el flujo por petición descrito abajo. No hagas `force push` ni rebase salvo petición explícita o necesidad real. No elimines ni sobrescribas cambios del usuario. Nunca subas `.env.local`, credenciales, tokens, claves privadas ni secretos.

## Flujo de trabajo por petición

Aplicar siempre, sin que el usuario tenga que recordarlo, a toda petición que implique cambiar el repositorio (código, configuración o documentación). No aplica a consultas, explicaciones o diagnósticos que no cambian archivos. Si falta una decisión que afecta a datos, acceso o compatibilidad, preguntar antes de crear el issue o de implementar.

1. **Issue.** Crear un issue en GitHub (`gh issue create`) con objetivo o problema, alcance, cambios previstos y criterios de aceptación, con la etiqueta `bug`, `enhancement` o `documentation`.

2. **Rama.** Desde `dev` actualizada, crear la rama vinculada al issue y cambiar a ella: `gh issue develop <n> --base dev --name <tipo>/<descripcion-corta> --checkout`, con el tipo `feature`, `fix` o `docs`. Comprobar antes `git status` y no arrastrar cambios ajenos.

   - **Cambios grandes**: requieren spec los cambios de comportamiento visible para el usuario, incluidos textos funcionales, límites y validaciones; contratos con sistemas externos; autenticación, autorización o datos personales; persistencia o modelo de datos; dependencias; arquitectura o infraestructura. Seguir la skill `sdd`: en la rama, crear o actualizar primero la spec y obtener la aprobación explícita del usuario; después el plan, y su aprobación; y solo entonces implementar.
   - **Cambios pequeños**: no requieren spec las correcciones de errores que restauran el comportamiento especificado o claramente esperado, los cambios de documentación, los cambios de estilo sin impacto funcional y las actualizaciones de dependencias de parche. Implementar directamente y, si afectan a una spec, actualizarla al final (paso 4).
   - Si no está claro en qué grupo cae, preguntar al usuario antes de implementar.

3. **Implementación y validación.** Implementar en la rama y validar según «Comandos y verificación». Presentar al usuario los cambios, las validaciones hechas y las pruebas manuales que debe hacer. No hacer commit, push ni merge hasta que el usuario dé la implementación por validada.

4. **Documentación.** Antes de cerrar, actualizar la documentación afectada (en los cambios grandes, la spec ya está aprobada: aquí se completan la trazabilidad, las tareas y lo que haya cambiado durante la implementación):

   - las specs de `specs/NNN-*/`: requisitos nuevos o modificados en EARS con la fecha y el issue de origen, casos límite, trazabilidad en `plan.md` y una tarea marcada como hecha en `tasks.md` con la validación realizada;
   - `MEMORY.md`, si cambia el estado funcional o técnico actual (describe el estado actual, no un historial).

   Si el cambio no altera ningún comportamiento documentado, indicarlo en lugar de forzar una actualización.

5. **Cierre al validar.** Cuando el usuario dé por validada la implementación, sin necesidad de que lo pida otra vez, el cierre termina en `dev`; `main` no se toca salvo que el usuario lo pida (paso 7):

   1. Commit en la rama, separando código y documentación si conviene. El commit principal termina con `Fixes #<n>` para que el issue se cierre al llegar a `main` (hasta la publicación seguirá abierto); los demás usan `Refs #<n>`.
   2. Push de la rama.
   3. `git checkout dev`, actualizarla con `origin/dev` (solo fast-forward), `git merge --no-ff <rama>` y push de `dev`.
   4. Confirmar que no quedan cambios pendientes y que se está en `dev`.

   Si el usuario añade «y a main» al validar, ese mensaje cuenta como autorización explícita y se encadena el paso 7.

6. **Fallos de GitHub.** Si `gh` devuelve errores 5xx, no encadenar más pasos a ciegas: comprobar el estado real (issues creados, ramas, commits y pushes) antes de reintentar, para no duplicar issues ni dejar merges a medias. Si se crea un issue duplicado, cerrarlo como `not planned` con referencia al bueno.

7. **Publicación a `main`.** `main` es producción: el push a `main` puede desplegar en Vercel, así que solo se hace cuando el usuario lo pide de forma explícita («publica», «a producción», «a main»); esa petición es la autorización del despliegue. No publicar por iniciativa propia, porque `dev` puede contener partes de una funcionalidad aún a medias.

   1. Antes, listar al usuario los commits de `dev` que aún no están en `main` (`git log origin/main..dev --oneline`) y avisar si alguno parece incompleto o no debe ser visible todavía.
   2. `git checkout main`, actualizarla con `origin/main` (solo fast-forward), `git merge --no-ff dev` y push de `main`.
   3. Volver a `dev`, confirmar que no quedan cambios pendientes y que los issues con `Fixes #<n>` están cerrados (puede tardar unos segundos).
   4. **Comprobar el despliegue en Vercel e informar siempre del resultado**, para que el usuario sepa que ha ido bien:
      - Estado del commit de `main`: `gh api repos/<owner>/<repo>/commits/<sha>/status --jq '{state,statuses:[.statuses[]|{context,state,target_url}]}'` (contexto `Vercel`).
      - Detalle del despliegue: `vercel ls` y comprobar que el más reciente es `Production` y su estado es `Ready` (no `Building`, `Queued` ni `Error`).
      - Si aún está en curso, esperar y repetir (con `Monitor` o un bucle de espera, nunca polling en bucle corto) hasta `Ready` o `Error`.
      - Dar al usuario el resultado explícito: commit publicado, estado final, entorno, duración y URL. Si falla, decir cuál es el error y no darlo por publicado con éxito. Si no se puede consultar, decirlo en lugar de suponer que fue bien.

## Al terminar una tarea relevante

Resume qué has cambiado, qué archivos y por qué, qué verificaciones has ejecutado con su resultado, qué errores o advertencias quedan y si hace falta algún paso manual en Supabase, Vercel o configuración de entorno.

No des por terminada una tarea solo porque el código esté escrito, y no afirmes que está completamente verificada si alguna comprobación necesaria no pudo hacerse.

## Si algo contradice estas reglas

Si una petición entra en conflicto con este documento, o si encuentras una implementación que parece insegura, incorrecta o frágil, explica el conflicto antes de continuar. Pide aclaración cuando una decisión afecte de forma significativa a arquitectura, seguridad, autenticación, autorización, estructura de datos, contratos de API, experiencia de usuario, despliegue, servicios externos o costes. Para decisiones menores de implementación interna, elige la opción más simple y coherente con el código existente.
