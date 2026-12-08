# Changelog

## Tarea 3 — búsqueda y filtrado de reportes (backend)

Rama: `feature/reportes-query-filtros` · Issue #53 (Jira SCRUM-224).

### Agregado (feature)

| # | Cambio | Dónde |
|---|---|---|
| 1 | `GET /reportes` acepta filtros combinables: `q` (título y descripción), `estado`, `categoria_id`, `torre`, `desde` y `hasta`, además de la paginación existente. | `reportes_controller.rb` |
| 2 | **`ReportesQuery`**: objeto de consulta que arma la búsqueda, en vez de condicionales en el controlador. `%` y `_` en `q` y `torre` se tratan como texto, no como comodines. | `app/queries/reportes_query.rb` |
| 3 | Un valor inválido (estado desconocido, categoría no numérica, fecha mal formada, `desde` posterior a `hasta`) responde `422` con el motivo. | `reportes_controller.rb` |

### Tests

20 tests nuevos en `test/integration/reportes_filtros_test.rb` (80 en total): cada filtro, sus combinaciones, la paginación con filtros, los valores inválidos y el `401` sin token. Incluye la **torre/unidad**: se lista, se crea, el autor la edita y el cambio queda filtrable, y un administrador no puede editarla en un reporte ajeno (`403`).

## Tarea 2 — roles de usuario (backend)

Rama: `feature/roles-migracion` · Primer paso de la sección 7 del enunciado (roles y autorización). Las reglas de autorización por rol van en una rama aparte.

### Agregado (feature)

| # | Cambio | Dónde |
|---|---|---|
| 1 | Columna `users.rol` (`residente` por defecto, `administrador`) creada por migración, con **check constraint** en PostgreSQL. Los usuarios existentes quedan como `residente`. | migración `20261031000001`, `schema.rb`, `user.rb` |
| 2 | `/login`, `/signup` y `/me` devuelven `rol` en el objeto `user`. | `auth_controller.rb` |
| 3 | `User#administrador?` y la constante `User::ROLES`. | `user.rb` |

### Autorización por rol (rama `feature/autorizacion-por-rol`)

| # | Regla | Dónde |
|---|---|---|
| 4 | Crear, editar y eliminar **categorías** es solo para `administrador`; un residente recibe `403`. Listar sigue abierto. | `categorias_controller.rb` |
| 5 | Un `administrador` puede cambiar el **estado** de cualquier reporte. Si envía campos de contenido de un reporte ajeno (`titulo`, `descripcion`, `torre_unidad`, `categoria_id`) recibe `403`. | `reportes_controller.rb` |
| 6 | Helpers `authorize_admin!` y `render_forbidden`. | `application_controller.rb` |

La restricción por dueño (Tarea 1) se mantiene: el administrador **no** edita ni borra contenido ajeno, solo gestiona el estado. Matriz completa en el README.
Tests: 12 nuevos en `autorizacion_test.rb` (55 en total, 140 aserciones). Si se quitan los guards, fallan 3 tests (categorías) y 1 (estado).

### Seeds por rol (rama `feature/seeds-por-rol`)

| # | Cambio | Dónde |
|---|---|---|
| 7 | Los seeds crean un **administrador** (`admin@condotrack.cl`) además de los dos residentes. Vuelven a fijar el rol en cada ejecución, así que son idempotentes y corrigen un rol cambiado a mano. | `db/seeds.rb` |
| 8 | En **producción** los seeds no cargan datos de ejemplo ni claves conocidas: solo crean el administrador con `SEED_ADMIN_PASSWORD` (obligatoria; aborta si falta). | `db/seeds.rb` |

Tests: 5 nuevos en `test/seeds_test.rb` (60 en total, 160 aserciones).

### Seguridad

- El signup **no permite `rol`** en los parámetros: todo usuario nuevo es `residente`. Si se aceptara, cualquiera podría registrarse como administrador. Hay un test que lo verifica y falla si se agrega `:rol` a los params permitidos.

### Tests

6 tests nuevos (43 en total, 109 aserciones): rol en `/signup`, `/login` y `/me`, el signup que ignora el rol, el modelo y el check constraint de la base.

### Qué no hace todavía

- No hay seeds por rol ni usuario administrador: va en `feature/seeds-por-rol`. Hasta entonces no existe ningún administrador.
- Al desplegar, la migración se aplica sola al arrancar el contenedor.

## Correcciones del feedback de la Tarea 1 — backend

Rama: `fix/backend-feedback-tarea1` · Responde a los puntos de la sección B del feedback del docente.

### Corregido (fix)

| # | Cambio | Dónde |
|---|---|---|
| 1 | `DELETE /categorias/:id` respondía `204` aunque `restrict_with_error` impidiera borrar. Ahora responde `409` con el motivo y la categoría no se borra. | `categorias_controller.rb` |
| 2 | **Autorización por dueño:** solo el autor puede editar o eliminar un reporte o un comentario. Otro usuario autenticado recibe `403`. | `application_controller.rb` (`authorize_owner!`), `reportes_controller.rb`, `comentarios_controller.rb` |
| 3 | **Manejo centralizado de errores:** `rescue_from` para `RecordNotFound` (404) y JSON mal formado (400). Se eliminaron los `rescue` repetidos en cada controller. | `application_controller.rb` |
| 4 | Rutas inexistentes responden `404` con cuerpo JSON (antes: cuerpo vacío), sin requerir token. | `errors_controller.rb`, `routes.rb` |
| 5 | `User` declara `has_many :comentarios, dependent: :destroy`: borrar un usuario con comentarios ya no rompe por la clave foránea. | `user.rb` |
| 6 | `estado` de `reportes` tiene un **check constraint** en PostgreSQL (`pendiente`, `en_progreso`, `resuelto`), además de la validación del modelo. | migración `20261019000001`, `schema.rb` |
| 7 | **CORS restringido** (antes `origins "*"`) a Vercel, `condotrack.frubilarz.cl` y `localhost:5173`; configurable con `CORS_ORIGINS`. Se eliminó el comentario con el ejemplo `reportaya.vercel.app`. | `cors.rb` |

### Agregado (feature)

| # | Cambio | Dónde |
|---|---|---|
| 8 | Los comentarios incluyen `usuario_nombre`, cargado con `includes(:usuario)` (sin N+1). Nunca se expone email ni `password_digest`. | `comentarios_controller.rb`, `comentario.rb` |
| 9 | Listados con orden determinista y **paginación opcional** (`?page`, `?per_page`, header `X-Total-Count`). Sin parámetros devuelven todo, así que el frontend actual sigue funcionando. | `application_controller.rb` (`paginate`) |
| 10 | **Seeds útiles** e idempotentes: 2 usuarios demo, 5 categorías, 3 reportes, 2 comentarios. | `db/seeds.rb` |

### Tests (test)

37 tests propios con 95 aserciones (antes solo existía el test de health, del docente):

- `test/models/modelos_test.rb`: validaciones, hash de contraseña, check constraint, `restrict_with_error`, borrado en cascada.
- `test/integration/auth_test.rb`: signup, login válido e inválido, `/me`, token expirado o manipulado, `401`.
- `test/integration/recursos_test.rb`: `403`/`409`/`422`/`404`, paginación, `usuario_nombre` y N+1.
- `test/integration/errores_test.rb`: `404` JSON, JSON mal formado, health.

Verificación de que los tests detectan los errores: con los 3 controllers originales fallan 7 tests; con el código nuevo pasan los 37.
Comandos: `bin/rails test`, `bin/rubocop` (0 offenses) y `bin/brakeman` (0 warnings).

### Documentación (docs)

- README: reglas de la API, sección de variables de entorno, seeds y endpoint `PATCH` de comentarios (faltaba).

### Notas y límites

- **`ParameterMissing`:** los controllers usan `params.permit` (no `params.require`), así que esa excepción no se produce; lo que sí se producía era JSON mal formado, y ese caso ya se maneja.
- **Estados de reporte:** como ahora solo edita el autor, "cambiar el estado" queda para el dueño hasta que existan roles (Tarea 2).
- **Seeds en producción:** el deploy hace `db:prepare`, que no ejecuta seeds en una base ya creada. Habría que correr `bin/rails db:seed` a mano en producción si se quieren los usuarios demo.
- **CORS:** si el frontend cambia de dominio, hay que agregarlo en `CORS_ORIGINS` o `cors.rb`.
- **Migración nueva:** al desplegar, `db:prepare` agrega el check constraint (los datos existentes ya cumplen los 3 estados).

### Pendiente (no incluido en esta rama)

- Swagger/OpenAPI y rate limiting en login (extras de la sección B).
- Todos los cambios del frontend (sección C), por ejemplo mostrar `usuario_nombre`, manejar el `401` y manejar el `403`.

## Tarea 3 — sin claves conocidas en el repositorio (backend)

Issue #54 (Jira SCRUM-244).

| # | Cambio | Dónde |
|---|---|---|
| 1 | Los seeds de desarrollo y test ya no usan una clave fija escrita en el código: la clave de los 3 usuarios sale de `SEED_PASSWORD` o, si no se define, se genera al azar y se muestra una sola vez al crear los usuarios. | `db/seeds.rb` |
| 2 | Se quitó la clave fija de ejemplo del README (tabla de seeds y ejemplo de `/signup`), de los seeds y de los tests, que usan otra clave de prueba. Ya no queda ninguna clave conocida en el repositorio. | `README.md`, `test/` |
| 3 | Nuevo `.env.example` con todas las variables de entorno, sin valores secretos; `.gitignore` deja de ignorarlo. | `.env.example`, `.gitignore` |

Tests: `test/seeds_test.rb` ahora comprueba la clave de `SEED_PASSWORD`, la clave al azar (se muestra una vez y no se repite al volver a correr los seeds) y que producción sigue exigiendo `SEED_ADMIN_PASSWORD`.

## Tarea 3 — datos de prueba y diagnóstico de rendimiento (backend)

Issue #56 (Jira SCRUM-234).

| # | Cambio | Dónde |
|---|---|---|
| 1 | Tarea rake `datos_prueba:generar` / `datos_prueba:limpiar`: genera reportes, usuarios y categorías de forma repetible (misma semilla, mismos datos), solo toca datos marcados `PERF-T3-` y se niega a correr en producción. | `lib/datos_prueba/generador.rb`, `lib/tasks/datos_prueba.rake` |
| 2 | Script de diagnóstico de `GET /reportes`: consultas SQL, tiempos del controlador y `EXPLAIN (ANALYZE, BUFFERS)` por escenario. | `script/diagnostico_reportes.rb` |
| 3 | Documento de diagnóstico con hallazgos y evidencia (5.000 y 50.000 reportes): sin N+1; el listado sin paginar, el orden sin índice y la búsqueda `ILIKE` son los costos reales. | `docs/performance/diagnostico.md`, `docs/performance/evidencia/` |

Tests: `test/lib/datos_prueba_test.rb` (9 tests) comprueba cantidades, repetibilidad, que no toca datos reales, la limpieza y el rechazo en producción.

## Tarea 3 — índices para GET /reportes (backend)

Issue #57 (Jira SCRUM-235).

| # | Cambio | Dónde |
|---|---|---|
| 1 | Índices `(created_at, id)` y `(estado, created_at, id)` para ordenar y paginar sin leer toda la tabla, y GIN `pg_trgm` en `titulo`, `descripcion` y `torre_unidad` para las búsquedas con `ILIKE '%texto%'`. Habilita la extensión `pg_trgm`. Reversible y sin bloquear escrituras (`CONCURRENTLY`). | `db/migrate/20261208000001_add_indices_to_listado_de_reportes.rb`, `db/schema.rb` |
| 2 | Documento con el antes/después de cada consulta (5.000 y 50.000 reportes) y lo que **no** se cambió (listado sin paginar, `COUNT`). | `docs/performance/correccion.md` |

No cambia el código de la API ni sus respuestas. Tests: `test/models/indices_reportes_test.rb` (6 tests).

## Tarea 3 — policy de reportes (backend)

Issue #59 (Jira SCRUM-237).

| # | Cambio | Dónde |
|---|---|---|
| 1 | Las reglas de quién edita o elimina un reporte salen del controlador a `ReportePolicy`; el controlador solo pregunta y responde 403. Mismos códigos y mismos mensajes. | `app/policies/reporte_policy.rb`, `app/controllers/reportes_controller.rb` |
| 2 | Documento de la mejora arquitectónica: problema, decisión, diagramas antes/después y alternativas descartadas (Pundit, CanCanCan, métodos en el modelo, concern). | `docs/arquitectura/mejora.md` |

Tests: los de autorización existentes pasan sin cambios; `test/policies/reporte_policy_test.rb` (9 tests) prueba cada regla sin HTTP.
