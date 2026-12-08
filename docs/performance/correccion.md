# Corrección de rendimiento de `GET /reportes` (SCRUM-235)

Aplica la parte del [diagnóstico](diagnostico.md) que no cambia el comportamiento de la API: **índices**. No se toca el código de la consulta ni la respuesta; solo cambia cómo PostgreSQL busca las filas.

## Qué se cambió

Migración `20261208000001_add_indices_to_listado_de_reportes.rb`:

| Índice | Para qué |
|---|---|
| `(created_at, id)` | La página se ordena por `created_at, id`: PostgreSQL lee las 20 filas necesarias en orden en vez de ordenar toda la tabla (escenario A). |
| `(estado, created_at, id)` | Igual, cuando se filtra por `estado` (escenarios B y D). |
| GIN `pg_trgm` en `titulo`, `descripcion` y `torre_unidad` | Los filtros `q` y `torre` usan `ILIKE '%texto%'`, que un índice B-tree no puede resolver (escenarios C y D). |

- Habilita la extensión `pg_trgm`, que viene con PostgreSQL. Es una extensión "de confianza": la puede crear el dueño de la base, sin ser superusuario.
- Los índices se crean con `CONCURRENTLY` (sin bloquear escrituras), por eso la migración no usa transacción. Es reversible: `db:rollback` los elimina.
- Los tests (`test/models/indices_reportes_test.rb`) comprueban que los índices existen y que cada consulta puede usarlos.

## Qué **no** se cambió y por qué

- **El listado sin paginar (escenario E)** sigue igual. Era lo más lento del diagnóstico (≈ 0,3 s con 5.000 reportes, ≈ 3 s con 50.000), pero ponerle un límite cambia lo que ve la web hoy: mostraría solo la primera página sin forma de ver el resto. Se decidió no hacerlo en esta tarea; queda como mejora pendiente junto con una paginación en la web.
- **`COUNT(*)` para `X-Total-Count`**: sigue recorriendo la tabla cuando no hay filtro de texto. Con los índices de texto el escenario C y D bajan mucho, pero A y B siguen en ≈ 5-6 ms con 50.000 reportes.
- No había N+1 que corregir.

## Resultados (`EXPLAIN ANALYZE`, ms, misma base y misma máquina)

Consulta de la **página** (`ORDER BY created_at, id LIMIT 20`):

| Escenario | 5.000: antes | 5.000: después | 50.000: antes | 50.000: después |
|---|---:|---:|---:|---:|
| A - Listado paginado | 0,49 | 0,04 | 7,77 | 0,04 |
| B - Filtro por estado | 0,60 | 0,04 | 7,07 | 0,04 |
| C - Búsqueda por texto | 6,23 | 0,68 | 56,47 | 0,34 |
| D - Filtros combinados | 2,90 | 0,52 | 32,91 | 0,39 |

Consulta del **`COUNT(*)`**:

| Escenario | 5.000: antes | 5.000: después | 50.000: antes | 50.000: después |
|---|---:|---:|---:|---:|
| A | 0,52 | 0,65 | 5,79 | 5,05 |
| B | 0,56 | 0,75 | 6,49 | 5,98 |
| C | 5,61 | 5,64 | 57,76 | 5,37 |
| D | 3,01 | 2,98 | 31,92 | 4,93 |

Tiempo del controlador (una petición, modo `development`; **varía de una ejecución a otra**):

| Escenario | 5.000: antes | 5.000: después | 50.000: antes | 50.000: después |
|---|---:|---:|---:|---:|
| A | 6,6 | 4,3 | 13,6 | 7,0 |
| B | 6,2 | 5,7 | 17,7 | 10,7 |
| C | 27,9 | 14,5 | 131,7 | 11,3 |
| D | 11,4 | 10,4 | 69,4 | 10,9 |
| E (sin paginar) | 349 | 278 | 3.140 | 2.768 |

### Cómo leerlo

- Con **50.000 reportes** la mejora es clara: la búsqueda de texto pasa de 56 a 0,3 ms en la página y de 58 a 5 ms en el `COUNT`; la petición completa de C baja de ≈ 130 a ≈ 11 ms.
- Con **5.000 reportes** casi todo ya era rápido: la consulta de la página mejora mucho en términos relativos (0,5 → 0,04 ms), pero la petición completa solo gana unos pocos milisegundos, y el `COUNT` queda igual. Las diferencias en E son ruido: esa petición no cambió.
- Son números de una petición y de `development`. La comparación formal (30 iteraciones por escenario con Postman, mismos datos que `antes.md`) es SCRUM-236.

Salida completa: [`evidencia/correccion_5000_reportes.txt`](evidencia/correccion_5000_reportes.txt) y [`evidencia/correccion_50000_reportes.txt`](evidencia/correccion_50000_reportes.txt).

## Riesgos al desplegar

- En producción la migración corre al arrancar el contenedor (`bin/docker-entrypoint` ejecuta `db:prepare`). Si el usuario de la base no puede crear extensiones, el contenedor nuevo no arranca y el health check del build de Jenkins falla. `pg_trgm` es de confianza desde PostgreSQL 13 y el usuario de la imagen oficial de PostgreSQL es el dueño de su base, así que no debería ocurrir; si ocurre, basta `CREATE EXTENSION pg_trgm;` con un superusuario y volver a lanzar el build.
- No se probó contra la base de producción real: solo en PostgreSQL 16 local (Docker). Conviene vigilar el primer despliegue.
- Los índices ocupan espacio y hacen un poco más lentas las escrituras; con el volumen del proyecto es despreciable.
