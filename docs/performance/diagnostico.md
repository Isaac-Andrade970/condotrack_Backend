# Diagnóstico de rendimiento de `GET /reportes` (SCRUM-234)

Este documento explica **dónde se va el tiempo** en el listado de reportes antes de corregir nada. Las correcciones están en SCRUM-235 y se miden en SCRUM-236; la línea base de latencia (Postman) está en [`antes.md`](antes.md).

## Cómo se obtuvo

| Dato | Valor |
|---|---|
| Código | `main` con `ReportesQuery` (PR #63) y sin ninguna corrección de rendimiento |
| Entorno | Rails en modo `development`, PostgreSQL 16.15 en Docker, una sola máquina local |
| Datos | `bin/rails datos_prueba:generar` (semilla 2026): 5.000 reportes y, para ver cómo escala, 50.000 |
| Herramientas | Bullet (N+1), notificaciones de Rails (consultas SQL y tiempos del controlador) y `EXPLAIN (ANALYZE, BUFFERS)` |
| Escenarios | Los mismos A-D de la medición ANTES, más E: el listado **sin paginar**, que es lo que pide hoy la web |

Todo se reproduce con dos comandos (ver [Cómo repetirlo](#cómo-repetirlo)). La salida completa está en [`evidencia/`](evidencia/):

- [`diagnostico_5000_reportes.txt`](evidencia/diagnostico_5000_reportes.txt)
- [`diagnostico_50000_reportes.txt`](evidencia/diagnostico_50000_reportes.txt)

Los tiempos del controlador son de una sola petición ya "calentada" y varían de una ejecución a otra; los tiempos de `EXPLAIN ANALYZE` son los más estables y son los que se usan para comparar. No sustituyen a la medición con Postman: sirven para saber **qué** corregir.

## Hallazgos

### 1. No hay N+1 (Bullet sin alertas)

Cada petición ejecuta exactamente tres consultas, sin importar los filtros: buscar al usuario del token, `COUNT(*)` para el encabezado `X-Total-Count` y la página de reportes. El serializador solo usa columnas propias de `reportes`, así que no recorre asociaciones. Bullet no registró ninguna alerta, ni con 5.000 ni con 50.000 reportes. Para descartar que Bullet estuviera apagado se provocó un N+1 a propósito (`Reporte.limit(5).each { |r| r.categoria.nombre }`) y lo detectó.

Conclusión: **no hay un N+1 que eliminar**. No conviene agregar `includes` "por si acaso", porque cargaría datos que nadie usa.

### 2. El listado sin paginar es, con diferencia, lo más lento

Sin `page` ni `per_page` la API devuelve todos los reportes, y la web llama así (`GET /reportes` sin parámetros, ver `ReportesPage.jsx`).

| Reportes | Filas devueltas | Controlador | De eso, serialización | De eso, base de datos |
|---:|---:|---:|---:|---:|
| 5.000 | 5.000 | ≈ 350-390 ms | ≈ 340-380 ms | ≈ 8-9 ms |
| 50.000 | 50.000 | ≈ 3.140 ms | ≈ 3.040 ms | ≈ 95 ms |

El costo crece de forma lineal con la cantidad de reportes y casi todo es convertir filas a JSON, no la consulta. Además, con 50.000 filas el `ORDER BY` ya no cabe en memoria (`Sort Method: external merge  Disk: 9160kB`). Frente a esto, cualquier índice es secundario: el problema es no tener un límite.

### 3. El orden de la página ordena toda la tabla

Todas las consultas paginadas terminan en `ORDER BY created_at, id LIMIT 20`, y no hay ningún índice que sirva para ese orden. PostgreSQL lee **todas** las filas y las ordena para quedarse con 20 (`Sort` con `top-N heapsort`).

Plan del escenario A con 50.000 reportes:

```
Limit  (actual time=7.716..7.722 rows=20 loops=1)
  ->  Sort  (actual time=7.715..7.718 rows=20 loops=1)
        Sort Key: created_at, id
        Sort Method: top-N heapsort  Memory: 34kB
        ->  Seq Scan on reportes  (actual time=0.007..3.871 rows=50000 loops=1)
Execution Time: 7.770 ms
```

Para sacar 20 filas se leen 50.000.

### 4. La búsqueda de texto recorre toda la tabla

`q` usa `titulo ILIKE '%…%' OR descripcion ILIKE '%…%'`. Un patrón con `%` al inicio no puede usar un índice B-tree normal, así que cada búsqueda es un `Seq Scan`:

```
Seq Scan on reportes  (actual time=0.025..56.125 rows=4133 loops=1)
  Filter: (((titulo)::text ~~* '%ascensor%'::text) OR (descripcion ~~* '%ascensor%'::text))
  Rows Removed by Filter: 45867
```

Lo mismo vale para el filtro `torre`, que también usa `ILIKE '%…%'`.

### 5. `COUNT(*)` repite el trabajo de la página

Para escribir `X-Total-Count` se hace un `COUNT(*)` con los mismos filtros, que vuelve a recorrer la tabla. Con filtros de texto cuesta lo mismo que la página, es decir, **la consulta se paga dos veces**.

### 6. Filtrar por estado no usa índice

`estado` tiene solo tres valores y no tiene índice. En B se leen todas las filas y se descartan las que no coinciden (`Rows Removed by Filter: 25261`). Un índice solo en `estado` no ayudaría, porque cada valor abarca cerca de un tercio o la mitad de la tabla: lo que sirve es un índice que incluya además el orden.

## Tiempos de las consultas (`EXPLAIN ANALYZE`, ms)

| Escenario | 5.000: página | 5.000: `COUNT` | 50.000: página | 50.000: `COUNT` |
|---|---:|---:|---:|---:|
| A - Listado paginado | 0,49 | 0,52 | 7,77 | 5,79 |
| B - Filtro por estado | 0,60 | 0,56 | 7,07 | 6,49 |
| C - Búsqueda por texto | 6,23 | 5,61 | 56,47 | 57,76 |
| D - Filtros combinados | 2,90 | 3,01 | 32,91 | 31,92 |

Con 5.000 reportes todo está bajo los 10 ms, por eso la medición ANTES (≈ 14 ms de media) se ve "rápida". El costo está en cómo crece: los escenarios con texto (C y D) pasan de 6 a 57 ms al multiplicar los datos por diez, y el listado sin paginar de 0,4 s a 3,1 s.

## Qué se va a corregir (SCRUM-235)

| Hallazgo | Corrección prevista | Escenarios que mejoran |
|---|---|---|
| 2 | Poner un límite al listado: que siempre se pagine y tenga un máximo, con compatibilidad para la web. **No se hizo en SCRUM-235** (cambia lo que ve la web); ver [`correccion.md`](correccion.md) | E |
| 3 y 6 | Índices compuestos `(created_at, id)` y `(estado, created_at, id)`, para leer solo las 20 filas necesarias en orden | A, B |
| 4 | Índices GIN con `pg_trgm` sobre `titulo`, `descripcion` y `torre_unidad` | C, D |
| 5 | Evaluar si el `COUNT` puede ser más barato una vez que existan los índices. Resultado: baja mucho con filtro de texto, pero sin filtro sigue en ≈ 5 ms con 50.000 reportes | A-D |
| 1 | Nada: no hay N+1 | — |

## Cómo repetirlo

```bash
# 1. Datos (no corre en producción; borra y recrea solo lo marcado PERF-T3-)
CANTIDAD=5000 bin/rails datos_prueba:generar

# 2. Diagnóstico: consultas, tiempos del controlador y EXPLAIN ANALYZE
bin/rails runner script/diagnostico_reportes.rb
```

Para Bullet no se agregó la gema al `Gemfile` (evita una dependencia más solo para este diagnóstico). Se usó así:

```bash
bundle add bullet --group development   # y en config/environments/development.rb:
#   config.after_initialize { Bullet.enable = true; Bullet.bullet_logger = true }
#   config.middleware.use Bullet::Rack
# Luego se repiten las peticiones y se revisa log/bullet.log (vacío = sin N+1).
```

## Límites de este diagnóstico

- Es **modo `development`**, que es más lento que producción; sirve para comparar entre sí, no como cifra absoluta.
- Los datos son sintéticos: los títulos salen de 12 frases y los reportes se reparten parejo entre categorías y estados. Una base real tiene una distribución distinta.
- Los tiempos del controlador son de una petición; para la comparación formal se usa la medición con Postman (30 iteraciones por escenario).
