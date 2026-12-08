# condotrack_Backend

Backend del proyecto CondoTrack (tareas 0 a 3). API en **Ruby on Rails 8.1** (modo API)
con **PostgreSQL**.

## Problema que resuelve

En condominios y edificios, los residentes reportan fallas (ascensores, filtraciones,
luminarias, ruidos molestos, áreas comunes dañadas) por canales informales — WhatsApp,
conversaciones con el conserje, un cuaderno físico — sin trazabilidad ni métricas. Este
backend expone la API REST que permite a los residentes reportar incidencias y a
conserjería/administración gestionarlas desde un panel centralizado. En esta etapa
(Tarea 1) no hay roles diferenciados: cualquier usuario autenticado puede operar los
3 recursos.

## Arquitectura

```
┌─────────────────────┐
│   Web Frontend       │
│   React (Vite)        │
└──────────┬───────────┘
           │ REST / JSON (JWT en header Authorization)
           ▼
┌─────────────────────┐
│   Backend             │
│   Ruby on Rails 8.1    │  (API-only, sin vistas)
└──────────┬───────────┘
           ▼
┌─────────────────────┐
│   PostgreSQL           │
└─────────────────────┘
```

El backend no mantiene sesión de servidor: autentica cada request vía JWT firmado con
`Rails.application.secret_key_base` (`app/lib/json_web_token.rb`), decodificado en
`ApplicationController#authenticate_request`.

## Modelo de datos

```
User (residentes y administración)
 │ email:string único · password_digest:string · nombre:string
 │ rol:string (residente | administrador, por defecto residente)
 │
 │ 1:N
 ▼
Reporte
 │ titulo:string · descripcion:text
 │ estado:string (pendiente | en_progreso | resuelto)
 │ torre_unidad:string
 │ categoria_id (FK) · usuario_id (FK)
 │
 ├── N:1 → Categoria (nombre:string único · descripcion:text)
 │
 │ 1:N
 ▼
Comentario
  contenido:text · reporte_id (FK) · usuario_id (FK)
```

## Requisitos

- Ruby 3.3.14 (ver `.ruby-version`)
- PostgreSQL corriendo localmente (o `DATABASE_URL` apuntando a uno)
- Bundler

## Correr en local

```bash
bundle install
bin/rails db:create db:migrate
bin/rails server
```

La app queda en `http://localhost:3000`.

Endpoints base:

- `GET /health` -> `200 {"status":"ok","service":"condotrack-backend","time":"..."}` (usado por el pipeline)
- `GET /up` -> health check por defecto de Rails

## Endpoints de la API

- `POST /signup`, `POST /login`, `GET /me` — autenticación
- `GET/POST /categorias`, `PATCH/DELETE /categorias/:id`
- `GET/POST /reportes`, `GET/PATCH/DELETE /reportes/:id`
- `GET/POST /reportes/:reporte_id/comentarios`, `PATCH/DELETE /reportes/:reporte_id/comentarios/:id`

### Filtros de `GET /reportes`

Todos son opcionales y se pueden combinar; un filtro vacío se ignora. Sin filtros devuelve todos los reportes.

| Parámetro | Qué hace |
|---|---|
| `q` | Texto en el título o la descripción (sin distinguir mayúsculas) |
| `estado` | `pendiente`, `en_progreso` o `resuelto` |
| `categoria_id` | Id de la categoría |
| `torre` | Texto en la torre/unidad (sin distinguir mayúsculas, coincidencia parcial) |
| `desde`, `hasta` | Fecha de creación, `AAAA-MM-DD`, ambos días inclusive |
| `page`, `per_page` | Paginación (máx. 100); el total filtrado va en `X-Total-Count` |

Ejemplo: `GET /reportes?q=ascensor&estado=pendiente&torre=torre%20a&desde=2026-11-01&per_page=20`.
Un valor inválido (estado desconocido, fecha mal formada, `desde` posterior a `hasta`) responde `422` con el motivo en `errors`.
La consulta vive en `app/queries/reportes_query.rb`.

Reglas de la API:

- Todo (salvo `/signup`, `/login`, `/health` y `/up`) requiere `Authorization: Bearer <token>`; sin token → `401`.
- Cada usuario tiene un **rol** (`residente` o `administrador`) guardado en `users.rol`. `/login`, `/signup` y `/me`
  devuelven `rol` dentro de `user`. El signup **ignora** cualquier `rol` enviado: todo usuario nuevo es `residente`.
- Solo el **autor** puede editar o eliminar un reporte o un comentario; otro usuario → `403`.
- Crear, editar y eliminar **categorías** es solo para el rol `administrador`; un residente recibe `403`
  (listar sigue abierto a cualquier usuario autenticado).
- Un `administrador` puede cambiar el **estado** de cualquier reporte (`PATCH` solo con `estado`). Si el `PATCH`
  de un reporte ajeno trae `titulo`, `descripcion`, `torre_unidad` o `categoria_id` → `403`. Tampoco puede
  eliminarlo ni tocar comentarios ajenos.
- `DELETE /categorias/:id` con reportes asociados → `409` (no se borra).
- Errores en JSON: `404` (recurso o ruta inexistente), `400` (JSON mal formado), `422` (validación, con `errors`).
- Los listados (`/reportes`, `/categorias`, comentarios) aceptan paginación opcional con
  `?page=1&per_page=20` (máx. 100) y devuelven el total en el header `X-Total-Count`.
  Sin esos parámetros devuelven todo, ordenado.
- Los comentarios incluyen `usuario_nombre` (nombre del autor).

## Permisos por rol

| Acción | Sin sesión | Residente | Administrador |
|---|---|---|---|
| Registrarse / iniciar sesión | Sí | — | — |
| Ver reportes, categorías y comentarios | `401` | Sí | Sí |
| Crear reporte y comentario | `401` | Sí | Sí |
| Editar o eliminar **su** reporte / comentario | `401` | Sí | Sí |
| Editar o eliminar reporte / comentario **ajeno** | `401` | `403` | `403` |
| Cambiar el **estado** de un reporte ajeno | `401` | `403` | Sí |
| Crear, editar o eliminar categorías | `401` | `403` | Sí |

`401` = sin token válido. `403` = autenticado, pero sin permiso para esa acción.

Esta tabla está cubierta por tests: `test/integration/cobertura_401_403_test.rb` recorre **todas las rutas** de
`config/routes.rb` contra una tabla de permisos y comprueba, endpoint por endpoint, el `401` sin token (o con un token
inválido) y el `403` para quien no tiene permiso, sin dejar cambios en la base. Si se agrega una ruta nueva sin
declararla en esa tabla (o en la lista de rutas públicas), el test falla; así no queda ningún endpoint sin proteger por olvido.

Las reglas de quién puede editar o eliminar un reporte viven en `app/policies/reporte_policy.rb` (el controlador solo
pregunta y responde `403`), con sus propios tests en `test/policies/`. La decisión y las alternativas descartadas están
en [`docs/arquitectura/mejora.md`](docs/arquitectura/mejora.md).

## Variables de entorno

| Variable | Para qué | Por defecto |
|---|---|---|
| `DATABASE_URL` | PostgreSQL en producción (credencial de Jenkins) | — |
| `RAILS_MASTER_KEY` | Desencripta `credentials.yml.enc` (de ahí sale `secret_key_base`, con el que se firma el JWT) | — |
| `CORS_ORIGINS` | Orígenes permitidos, separados por coma | Vercel, `condotrack.frubilarz.cl` y `localhost:5173` |
| `CONDOTRACK_DB_USERNAME` / `_PASSWORD` / `_HOST` | Conexión PostgreSQL en desarrollo | `condotrack_backend` / `condotrack_dev_pw` / `localhost` |
| `CONDOTRACK_DISABLE_BOOTSNAP` | Desactiva bootsnap en Windows con rutas con tilde o ñ | — |
| `SEED_PASSWORD` | Clave de los 3 usuarios de prueba de `bin/rails db:seed` (solo desarrollo y test) | Al azar (se muestra una vez) |
| `SEED_ADMIN_PASSWORD` / `SEED_ADMIN_EMAIL` | Clave (obligatoria) y email del administrador que crean los seeds **en producción** | — / `admin@condotrack.cl` |

`.env.example` lista todas las variables sin valores secretos. La app **no carga archivos `.env` sola**: cópielo a `.env` (está en `.gitignore`) y expórtelo en su terminal, por ejemplo `set -a; source .env; set +a` en bash. En producción las claves viven en las credenciales de Jenkins, nunca en el repositorio.

## Datos de ejemplo (seeds)

`bin/rails db:seed` crea (de forma idempotente) 3 usuarios, 5 categorías, 3 reportes y 2 comentarios.

| Rol | Email |
|---|---|
| `administrador` | `admin@condotrack.cl` |
| `residente` | `demo@condotrack.cl` |
| `residente` | `vecino@condotrack.cl` |

Los tres usuarios comparten una clave que **no está en el repositorio**. Hay dos formas de definirla:

```bash
SEED_PASSWORD='elija-una-clave' bin/rails db:seed   # usa esa clave
bin/rails db:seed                                   # genera una al azar y la muestra una sola vez
```

Si se genera al azar, anótela al verla: no se guarda en ningún lado y no se vuelve a mostrar. La clave solo se
fija cuando el usuario se crea; para cambiarla después, borre el usuario o use `bin/rails console`.
Volver a correr los seeds no duplica nada y deja el rol de cada usuario como en la tabla.
En **producción** los seeds no crean claves conocidas ni datos de ejemplo: solo el administrador, con
`SEED_ADMIN_PASSWORD` (obligatoria) y `SEED_ADMIN_EMAIL` (opcional, por defecto `admin@condotrack.cl`).

## Datos de prueba para medir rendimiento

Para medir `GET /reportes` con volúmenes realistas hay una tarea rake que genera reportes, usuarios y categorías:

```bash
CANTIDAD=5000 USUARIOS=50 SEMILLA=2026 bin/rails datos_prueba:generar   # los valores por defecto
bin/rails datos_prueba:limpiar                                          # borra solo lo generado
```

- **Repetible:** con la misma `SEMILLA` salen siempre los mismos reportes, y volver a ejecutarla reemplaza los anteriores en vez de duplicarlos.
- **No toca datos reales:** solo crea y borra reportes cuyo título empieza con `PERF-T3-` y usuarios `perf-t3-NNN@condotrack.test`. Las categorías que ya existen se reutilizan.
- **No corre en producción:** se niega a ejecutarse con `RAILS_ENV=production`.
- Los usuarios de prueba reciben una clave aleatoria que no se guarda: solo son autores de los reportes.

El diagnóstico hecho con estos datos está en [`docs/performance/diagnostico.md`](docs/performance/diagnostico.md) (se repite con `bin/rails runner script/diagnostico_reportes.rb`).

### Performance de `GET /reportes` (Problema → Análisis → Solución → Resultado)

| Etapa | Documento |
|---|---|
| Problema y análisis (`EXPLAIN ANALYZE`, sin N+1, índices faltantes) | [`docs/performance/diagnostico.md`](docs/performance/diagnostico.md) |
| Medición ANTES (Postman Runner, 30 iteraciones por escenario) | [`docs/performance/antes.md`](docs/performance/antes.md) |
| Solución (5 índices, PR #75) | [`docs/performance/correccion.md`](docs/performance/correccion.md) |
| Resultado DESPUÉS | [`docs/performance/despues.md`](docs/performance/despues.md) |
| Colección de Postman | [`docs/postman/CondoTrack_T3_collection.json`](docs/postman/CondoTrack_T3_collection.json) |

## Tests, lint y seguridad

```bash
bin/rails test
bin/rubocop
bin/brakeman --no-pager
bin/bundler-audit
```

Con PostgreSQL en Docker (sin instalarlo localmente):

```bash
docker run -d --name condotrack-db -p 5433:5432 -e POSTGRES_PASSWORD=postgres postgres:16-alpine
DATABASE_URL=postgres://postgres:postgres@localhost:5433 bin/rails db:test:prepare test
```

## Docker

```bash
docker build -t condotrack-backend .
docker run -d --name condotrack-backend -p 3000:80 \
  -e RAILS_MASTER_KEY=<contenido de config/master.key> \
  -e DATABASE_URL=postgres://user:pass@host:5432/condotrack_backend_production \
  condotrack-backend
```

El contenedor escucha en el puerto **80** (Thruster delante de Puma).

## CI/CD (GitHub Actions y Jenkins)

**GitHub Actions** (`.github/workflows/ci.yml` y `gitleaks.yml`) corre en cada push y Pull Request con cuatro jobs: **Lint (RuboCop)**, **Seguridad (Brakeman y bundler-audit)**, **Tests (Rails y PostgreSQL)** y **Build (imagen Docker)**, más **Gitleaks** sobre el historial. La rama `main` está protegida: exige PR, 1 aprobación y esos cuatro checks en verde.

**Jenkins** corre el mismo flujo en cada rama y además **despliega** la rama `production` (despliegue automático). Para que el estado de
cada build aparezca como *check* en los PRs de GitHub, el job Multibranch necesita una
credencial de GitHub (usuario + token) en **Branch Sources -> GitHub -> Credentials**;
sin ella Jenkins usa la API anonima, no puede publicar estados y choca con el rate limit.

Job: <https://jenkins.frubilarz.cl/job/condotrack-backend/> (Multibranch Pipeline sobre
este repo; cada rama y PR obtiene su propio pipeline a partir del `Jenkinsfile`).

Etapas que corren en **todas las ramas**:

1. **Checkout**
2. **Test DB** - levanta un PostgreSQL efimero (`postgres:16-alpine`) en la red `course-net`
3. **Install deps** - `bundle install` dentro de `ruby:3.3.14-slim` (gems cacheadas en el volumen `condotrack-backend-bundle`)
4. **Lint** - `bin/rubocop`
5. **Security** - `bin/brakeman` + `bin/bundler-audit`
6. **Test** - `bin/rails db:test:prepare test`
7. **Build image** - `docker build`

Solo en la rama **`production`**:

8. **Deploy** - reemplaza el contenedor `condotrack-backend`, publicado en `127.0.0.1:4100`.
   Las migraciones las corre `bin/docker-entrypoint` (`rails db:prepare`) al arrancar; no hay
   un stage Migrate aparte porque dos boots de Rails en paralelo agotan la memoria del droplet.
9. **Health Check** - `docker exec condotrack-backend curl -f http://127.0.0.1:80/health` (Jenkins corre en un
   contenedor y no alcanza el puerto publicado en el host), esperando hasta 240 s (un arranque
   en frio puede pasar de 2 min) y cortando de inmediato si el contenedor muere.

El PostgreSQL de test se destruye siempre al terminar el build (`post { always }`).

### Credenciales requeridas en Jenkins (solo para deploy)

| ID | Tipo | Valor |
|---|---|---|
| `condotrack-backend-rails-master-key` | Secret text | contenido de `config/master.key` (32 caracteres hex, sin salto de linea) |
| `condotrack-backend-database-url` | Secret text | `postgres://user:pass@host:5432` (el nombre de base al final es opcional y se ignora, ver abajo) |

Sin ellas el stage **Deploy** falla; las demas etapas no las necesitan.

#### Base de datos de produccion

En produccion la app usa **cuatro bases** en el mismo PostgreSQL (Solid Cache / Queue / Cable):
`condotrack_backend_production`, `condotrack_backend_production_cache`,
`condotrack_backend_production_queue` y `condotrack_backend_production_cable`.
`config/database.yml` toma host, puerto, usuario y password de `DATABASE_URL` para las cuatro
y descarta el nombre de base que traiga la URL. El contenedor las crea al arrancar
(`bin/rails db:prepare`), asi que el usuario de la URL necesita permiso `CREATEDB` (o hay que
crearlas a mano antes del primer deploy). El PostgreSQL debe ser alcanzable desde la red
Docker `course-net`, por ejemplo un contenedor `postgres:16-alpine` conectado a esa red:

```bash
docker run -d --name condotrack-prod-db --network course-net --restart unless-stopped \
  -e POSTGRES_USER=condotrack -e POSTGRES_PASSWORD=<password> \
  -v condotrack-prod-db:/var/lib/postgresql/data postgres:16-alpine
# credencial: postgres://condotrack:<password>@condotrack-prod-db:5432
```

## Producción

URL: <https://apicondotrack.frubilarz.cl> · Health check: <https://apicondotrack.frubilarz.cl/health>

## Credenciales de prueba

En producción no hay usuarios precargados (las seeds no se ejecutan solas en el deploy) — la API
permite registro abierto y todo registro nuevo es `residente`. En desarrollo, `bin/rails db:seed` crea un
usuario por rol (ver arriba; la clave la define quien corre los seeds). El administrador de producción se crea una sola vez, con una clave que se elige
en ese momento:

```bash
docker exec -e SEED_ADMIN_PASSWORD=<clave> condotrack-backend bin/rails db:seed
```

### Usuarios de prueba en producción (uno por rol)

Para la demo hay un usuario por rol en `https://condotrack.frubilarz.cl` y `https://apicondotrack.frubilarz.cl`. **Las claves no están en el repositorio**: se entregan por mensaje privado.

| Rol | Correo | Cómo se creó |
|---|---|---|
| `administrador` | `admin@condotrack.cl` | `bin/rails db:seed` con `SEED_ADMIN_PASSWORD` (comando de arriba) |
| `residente` | `residente.prueba@condotrack.cl` | Registro desde la web (`/signup`); todo registro nuevo es `residente` |

Para comprobarlos: iniciar sesión en la web con cada correo; el administrador ve el panel de métricas (`/dashboard`) y puede cambiar el estado de reportes ajenos, el residente no.

Para probar la API en producción como residente:

```bash
curl -X POST https://apicondotrack.frubilarz.cl/signup \
  -H "Content-Type: application/json" \
  -d '{"email":"tuemail@ejemplo.cl","password":"<su-clave>","nombre":"Tu Nombre"}'
```

Devuelve `{ token, user }`; usa ese `token` como `Authorization: Bearer <token>` en el
resto de los endpoints.