# CondoTrack — Medición ANTES de rendimiento (`SCRUM-233`)

## Identificación
- **Fecha:** 6 de diciembre de 2026.
- **API:** `GET /reportes`, backend Rails y PostgreSQL en Docker, ejecutados localmente.
- **Código:** rama `feature/reportes-query-filtros`, PR backend #63, antes de las correcciones de rendimiento previstas en `SCRUM-235`.
- **Conjunto de datos:** 5.003 reportes (5.000 sintéticos `PERF-T3-*` y 3 datos previos).
- **Base de datos:** `condotrack_backend_development`; PostgreSQL 16.
- **Entorno:** `http://localhost:3000`.
- **Respaldo privado:** `condotrack_t3_antes.dump` (conservar fuera del repositorio, contiene información de usuarios).
- **Herramienta:** Postman Collection Runner (modo Functional, Local).
- **Retraso configurado:** 100 ms entre solicitudes.
- **Código / commit exacto:** bf977b76181dfbf55bff2e280301a93c3dae3d88 (rama feature/reportes-query-filtros, PR #63; versión local utilizada para construir la imagen Docker de la medición ANTES).

## Escenarios y resultados

Cada escenario recibió 30 solicitudes, todas con código HTTP 200. Se ejecutaron tres comprobaciones por solicitud: HTTP 200, respuesta JSON de tipo arreglo, y presencia del encabezado `X-Total-Count`. **Estas comprobaciones no verifican por sí solas que los filtros retornen todos y solo los reportes esperados.**

| Escenario | Endpoint (query) | n | Media (ms) | Mediana (ms) | Mínimo (ms) | Máximo (ms) | P95 (ms) |
|---|---|---:|---:|---:|---:|---:|---:|
| A - Listado paginado | `page=1&per_page=20` | 30 | 11.53 | 11 | 9 | 23 | 21 |
| B - Filtro por estado | `estado=pendiente&page=1&per_page=20` | 30 | 11.37 | 11 | 10 | 18 | 13 |
| C - Búsqueda por texto | `q=ascensor&page=1&per_page=20` | 30 | 17.77 | 18 | 17 | 19 | 19 |
| D - Filtros combinados | `estado=pendiente&q=ascensor&page=1&per_page=20` | 30 | 13.83 | 13.5 | 12 | 21 | 15 |

### Resultado global

- **Solicitudes:** 120 (4 escenarios × 30).
- **Pruebas:** 360 aprobadas; 0 fallidas.
- **Media global exacta:** 13.625 ms (≈ 14 ms en el Runner).
- **Mediana global:** 13 ms.
- **Mínimo/máximo global:** 9 / 23 ms.
- **P95 global:** 19 ms.
- **Suma de latencias registradas (campo `totalTime`):** 1635 ms; no debe confundirse con la duración de la ejecución, que incluye pausas y sobrecarga del Runner.
- **Run ID:** `70ad73fe-fce4-4f2d-acf5-c5f5470961fb`.
- **Inicio (UTC):** `2026-12-06T18:03:34.282Z`.
- **Fin registrado (UTC):** `2026-12-06T18:04:01.013Z`.
- **SHA-256 del JSON original:** `fd9eea330bfc3bc21df86c535936b86060b8b326ab8cb3c61511b99e14791222`.

## Interpretación

La búsqueda textual `q=ascensor` presentó el promedio más alto (17.77 ms), seguida por filtros combinados (13.83 ms). Con un entorno local y 30 muestras por escenario, esta es una línea base de **latencia bajo carga secuencial**, no una prueba de concurrencia ni un pronóstico de latencias en producción.

## Reproducibilidad y comparación DESPUÉS

1. Mantener los **mismos 5.003 registros** y no ejecutar nuevamente el generador sintético.
2. Registrar el **commit exacto**, configuración del motor Rails, versión PostgreSQL, máquina y parámetros del Runner.
3. Aplicar las correcciones de `SCRUM-235`, sin alterar el conjunto de datos.
4. Volver a ejecutar las mismas cuatro solicitudes, con 30 iteraciones cada una, 100 ms de espera, misma paginación y valores de filtros, en el mismo equipo.
5. Comparar medias, medianas, P95, máximos, errores y pruebas por escenario. Diferencia relativa: `(ANTES - DESPUÉS) / ANTES × 100` (un número positivo significa reducción de latencia).
6. Conservar el export original `*.postman_test_run.json`, capturas del Runner, backup privado y reportes, agregando cualquier cambio de configuración o desviación.

## Seguridad

Se inspeccionó el JSON exportado; no contiene campos denominados `token`, `password`, `authorization`, ni patrones evidentes de JWT. El archivo de respaldo `.dump` sí puede contener datos de usuarios y **no debe publicarse en GitHub**.

## Referencias internas

- Jira: `https://utem-team-web.atlassian.net/browse/SCRUM-233`
- PR #63: `https://github.com/Isaac-Andrade970/condotrack_Backend/pull/63`
- Corrección de rendimiento: `https://utem-team-web.atlassian.net/browse/SCRUM-235`
