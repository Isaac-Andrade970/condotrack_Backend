# CondoTrack — Medición DESPUÉS de rendimiento (`SCRUM-236`)

Compara `GET /reportes` **sin** y **con** los índices de `SCRUM-235` ([`correccion.md`](correccion.md)), con los mismos cuatro escenarios de [`antes.md`](antes.md).

Hay dos mediciones. La **principal es con Postman Collection Runner** (sección siguiente); la segunda, con un script, es complementaria y confirma el mismo orden de magnitud.

## Medición principal: Postman Collection Runner (8 de diciembre de 2026, 12:2x–12:3x)

- **Colección:** [`docs/postman/CondoTrack_T3_collection.json`](../postman/CondoTrack_T3_collection.json), carpeta *Medición* (escenarios A, B, C y D), con la solicitud 01 de inicio de sesión ejecutada una vez.
- **Runner:** modo Functional, **30 iteraciones**, **retraso de 100 ms**, 120 solicitudes por ejecución. Entorno de Postman con `baseUrl=http://localhost:3000`.
- **Mismos datos y misma máquina en ambas ejecuciones:** 5.003 reportes (3 de `db:seed` y 5.000 de `bin/rails datos_prueba:generar`, semilla 2026), PostgreSQL 16 en Docker, Rails en `development`, código de `main` (`b4362b6`).
- **ANTES:** la misma base sin los índices de la migración `20261208000001` (2 índices en `reportes`: `categoria_id` y `usuario_id`). **DESPUÉS:** con la migración aplicada (7 índices). En cada fase se hizo `ANALYZE reportes` y se reinició el servidor.
- **Resultado de ambas ejecuciones:** 30 iteraciones, 360 pruebas aprobadas, 0 fallidas, todas las respuestas HTTP 200 con el `X-Total-Count` esperado (5.003 / 2.482 / 419 / 199).
- **Capturas del Runner:** ANTES [`evidencia/postman_antes_runner.jpg`](evidencia/postman_antes_runner.jpg) (promedio de respuesta del Runner **17 ms**) y DESPUÉS [`evidencia/postman_despues_runner.jpg`](evidencia/postman_despues_runner.jpg) (**15 ms**).
- **Tiempos por solicitud** (extraídos del `console.log` de la colección, que registra `ms` de cada solicitud): [`postman_tiempos.csv`](postman_tiempos.csv). Postman no permite exportar los resultados del Runner en el plan gratuito, por eso se tomaron del log.

| Escenario | Media ANTES (ms) | Media DESPUÉS (ms) | Mediana ANTES → DESPUÉS | P95 ANTES → DESPUÉS | Diferencia de la media |
|---|---:|---:|---:|---:|---:|
| A - Listado paginado | 11,67 | 14,40 (10,59 sin la 1.ª solicitud) | 11 → 10 | 13 → 13 | −23,4 % (4,4 % sin la 1.ª) |
| B - Filtro por estado | 11,63 | 11,53 | 11 → 11 | 14 → 13 | 0,9 % |
| C - Búsqueda por texto | 24,20 | 18,90 | 24 → 18 | 26 → 21 | 21,9 % |
| D - Filtros combinados | 19,47 | 15,93 | 18 → 16 | 21 → 19 | 18,2 % |
| **Global (120 solicitudes)** | **16,74** | **15,19** (14,23 sin las 1.ªs) | 17 → 14 | 26 → 20 | **9,3 %** (13,3 % sin las 1.ªs) |

### Cómo leer la tabla de Postman
- **La búsqueda de texto es lo que mejora:** C baja ≈ 5,3 ms (22 %) y D ≈ 3,5 ms (18 %): `ILIKE '%ascensor%'` pasa de recorrer toda la tabla a usar el índice `pg_trgm`.
- **B no cambia** (11,63 vs 11,53 ms): `estado = pendiente` devuelve la mitad de la tabla (2.482 de 5.003) y el índice casi no ayuda.
- **El máximo de A en DESPUÉS (125 ms) es la primera solicitud tras reiniciar el servidor** (carga de código en `development`), no un efecto del índice. Por eso la media de A parece empeorar (−23 %); sin esa solicitud, A mejora ≈ 4 % y la mediana pasa de 11 a 10 ms. En ANTES esa primera solicitud no fue tan lenta (29 ms) porque el servidor ya estaba tibio.
- **Con 5.003 reportes la mejora en tiempo absoluto es pequeña** (≈ 1,5 ms de media global, ≈ 2,5 ms sin las primeras solicitudes). Es latencia secuencial en una sola máquina, `development`, con 30 muestras por escenario: no es una prueba de concurrencia ni un pronóstico de producción. En el `EXPLAIN` de [`correccion.md`](correccion.md) la consulta de la página de C baja de 6,2 a 0,7 ms con 5.000 reportes y de 56 a 0,3 ms con 50.000.
- **Relación con `antes.md`:** la medición ANTES de Javier (`antes.md`, Postman, mismo método) se hizo sobre otro respaldo de datos y otra ejecución; los números de esta página no se comparan con los suyos, sino ANTES contra DESPUÉS dentro de esta misma sesión.

## Medición complementaria con un script

> Se hizo antes de la medición con Postman para validar el procedimiento. Repite las mismas solicitudes con `Net::HTTP`, en dos rondas ANTES/DESPUÉS, sobre una base recreada con el mismo volumen. No sustituye a la medición con Postman: sirve de contraste.

## Identificación
- **Fecha:** 8 de diciembre de 2026.
- **Código:** `main` en `b4362b6` (incluye los índices del PR #75). Entorno `development`, API en `127.0.0.1:3000`, igual que `antes.md`.
- **Base de datos:** PostgreSQL 16 en Docker, `condotrack_backend_development`, recreada desde `db/schema.rb`.
- **Datos:** **5.003 reportes**: los 3 de `db:seed` más 5.000 de `bin/rails datos_prueba:generar` (semilla 2026). 53 usuarios. 2.482 reportes `pendiente` y 419 que contienen "ascensor".
- **Cómo se pasa de ANTES a DESPUÉS:** con la migración `20261208000001`. ANTES es `db:migrate:down` (2 índices en `reportes`, los de `categoria_id` y `usuario_id`, además de la clave primaria) y DESPUÉS es `db:migrate:up` (7 índices: esos 2 más los 5 nuevos). En ambas fases se hizo `ANALYZE reportes` y se reinició el servidor.
- **Solicitudes:** por iteración, A, B, C y D en ese orden, con 100 ms de espera entre una y otra; 30 iteraciones por escenario; conexión HTTP persistente, JWT de un usuario existente. Se midió con reloj monotónico, en ms con decimales.
- **Rondas:** se hizo **dos veces** (ANTES, DESPUÉS, ANTES, DESPUÉS) para ver cuánto ruido hay. Cada tabla usa las 60 muestras (2 × 30) de cada escenario.
- **Comprobaciones:** las 480 solicitudes dieron HTTP 200, 20 filas en el cuerpo y el `X-Total-Count` esperado (A 5.003, B 2.482, C 419, D 199) en ambas fases, así que los índices no cambian el resultado.
- **Descartado:** un primer intento revirtió la migración sin registrarla y Rails (en `development`) respondió con error de migración pendiente; esas solicitudes no eran 200 y se descartaron por completo. El script ahora aborta si recibe algo distinto de 200.
- **Herramienta:** script Ruby (`Net::HTTP`) que corre fuera del repositorio. Los tiempos por solicitud están en [`despues_tiempos.csv`](despues_tiempos.csv).

## Resultados (60 muestras por escenario y fase)

| Escenario | Endpoint (query) | Fase | Media (ms) | Mediana (ms) | Mín (ms) | Máx (ms) | P95 (ms) |
|---|---|---|---:|---:|---:|---:|---:|
| A - Listado paginado | `page=1&per_page=20` | ANTES | 13,20 | 10,56 | 8,16 | 86,78 | 14,70 |
| | | DESPUÉS | 11,35 | 8,47 | 6,97 | 92,50 | 10,40 |
| B - Filtro por estado | `estado=pendiente&page=1&per_page=20` | ANTES | 9,77 | 9,07 | 7,75 | 26,37 | 11,48 |
| | | DESPUÉS | 9,64 | 9,10 | 7,17 | 26,41 | 11,38 |
| C - Búsqueda por texto | `q=ascensor&page=1&per_page=20` | ANTES | 21,41 | 20,96 | 19,21 | 31,72 | 24,88 |
| | | DESPUÉS | 16,49 | 16,08 | 14,45 | 29,13 | 18,47 |
| D - Filtros combinados | `estado=pendiente&q=ascensor&page=1&per_page=20` | ANTES | 16,72 | 16,03 | 14,03 | 32,45 | 19,24 |
| | | DESPUÉS | 13,52 | 13,22 | 11,20 | 19,74 | 16,08 |
| **Global (240 muestras)** | | ANTES | **15,28** | 14,92 | 7,75 | 86,78 | 23,52 |
| | | DESPUÉS | **12,75** | 11,86 | 6,97 | 92,50 | 17,48 |

## Comparación ANTES / DESPUÉS

Diferencia relativa: `(ANTES − DESPUÉS) / ANTES × 100`; positivo significa que la latencia bajó.

| Escenario | Media ANTES | Media DESPUÉS | Diferencia de la media | Diferencia de la mediana | P95 ANTES → DESPUÉS |
|---|---:|---:|---:|---:|---:|
| A - Listado paginado | 13,20 | 11,35 | 14,0 % | 19,8 % | 14,70 → 10,40 |
| B - Filtro por estado | 9,77 | 9,64 | 1,3 % | −0,3 % | 11,48 → 11,38 |
| C - Búsqueda por texto | 21,41 | 16,49 | 23,0 % | 23,3 % | 24,88 → 18,47 |
| D - Filtros combinados | 16,72 | 13,52 | 19,1 % | 17,5 % | 19,24 → 16,08 |
| **Global** | **15,28** | **12,75** | **16,5 %** | 20,5 % | 23,52 → 17,48 |

Por ronda (media global): ronda 1, 15,41 → 12,95 ms (15,9 %); ronda 2, 15,14 → 12,55 ms (17,1 %). Las dos rondas coinciden en el orden de magnitud.

## Interpretación

- **La mejora es real pero pequeña en tiempo absoluto:** unos 2,5 ms de media global (≈ 16 %) con 5.003 reportes. Donde más se nota es en las búsquedas de texto: C baja ≈ 5 ms (23 %) y D ≈ 3 ms (19 %), porque `ILIKE '%ascensor%'` pasa de recorrer toda la tabla a usar el índice `pg_trgm`.
- **B (filtro por estado) no cambia:** 9,77 vs 9,64 ms está dentro del ruido. El filtro `estado = pendiente` devuelve la mitad de la tabla (2.482 de 5.003), así que el índice casi no ayuda, y el `COUNT(*)` para `X-Total-Count` sigue recorriendo esas filas.
- **El máximo de A (≈ 75–92 ms) es la primera solicitud tras arrancar el servidor** (iteración 1, tanto en ANTES como en DESPUÉS): carga de código en `development`, no un efecto del índice. Pesa en la media de A; por eso la mediana (10,56 → 8,47 ms) describe mejor ese escenario.
- **Lo que no se puede concluir:** no se demuestra una mejora de producción. Es una sola máquina, `development`, un solo cliente y 30 muestras por escenario y ronda. Es latencia secuencial, no una prueba de concurrencia.
- **Con más datos se ve más:** en el `EXPLAIN` con 50.000 reportes de [`correccion.md`](correccion.md) la consulta de la página de C baja de 56 a 0,3 ms. Esta tabla, con 5.003, queda lejos de ese contraste porque la mayor parte de los ≈ 10 ms de una petición es autenticación, serialización y el `COUNT(*)`, que no cambiaron.
- **Sin cambios a propósito:** el listado sin paginar y el `COUNT(*)` (ver "Qué no se cambió" en `correccion.md`).

## Cómo reproducir

1. Levantar PostgreSQL y cargar `db/schema.rb`; `bin/rails db:seed` y `CANTIDAD=5000 bin/rails datos_prueba:generar` (misma semilla 2026).
2. Para ANTES: `bin/rails db:migrate:down VERSION=20261208000001` y volver a registrar la versión en `schema_migrations` (en `development` Rails rechaza las solicitudes si la migración figura pendiente). Para DESPUÉS: quitar ese registro y `bin/rails db:migrate:up VERSION=20261208000001`. En cada fase, `ANALYZE reportes` y reiniciar el servidor.
3. Hacer las 4 solicitudes de la tabla, en ese orden, 30 iteraciones, 100 ms de espera, con el JWT de un usuario existente. Con Postman: colección `docs/postman/CondoTrack_T3_collection.json`.
4. Comprobar que todas den 200 y que `X-Total-Count` sea 5.003 / 2.482 / 419 / 199.

## Seguridad
El CSV solo tiene tiempos, códigos HTTP y URL locales; no incluye tokens ni claves.

## Referencias internas
- Jira: `https://utem-team-web.atlassian.net/browse/SCRUM-236`
- ANTES con Postman: [`antes.md`](antes.md) (`SCRUM-233`)
- Corrección: [`correccion.md`](correccion.md) (`SCRUM-235`), PR #75
