# Mejora arquitectónica: reglas de reportes fuera del controlador (SCRUM-237)

> **Pull Requests:** [#76](https://github.com/Isaac-Andrade970/condotrack_Backend/pull/76) (`ReportePolicy`, issue #59) y, como primera parte de la misma mejora, [#63](https://github.com/Isaac-Andrade970/condotrack_Backend/pull/63) (`ReportesQuery`, issue #54).

## Resumen

Las reglas de **quién puede hacer qué con un reporte** estaban escritas como condicionales dentro de `ReportesController`. Se movieron a una clase propia, `ReportePolicy`, que el controlador solo consulta. El comportamiento de la API **no cambia**: mismos códigos y mismos mensajes. Lo que cambia es dónde vive la regla y cómo se prueba.

Esta mejora completa a la anterior: los filtros de `GET /reportes` ya viven en su propio objeto, `ReportesQuery` (SCRUM-224). Con ambas, el controlador de reportes queda como lo que debe ser: recibir la petición, preguntar y responder.

## El problema

Antes, la regla de edición estaba así en el controlador:

```ruby
CAMPOS_DE_CONTENIDO = %w[titulo descripcion torre_unidad categoria_id].freeze

def authorize_update!
  return if @reporte.usuario_id == current_user.id
  return authorize_owner!(@reporte) unless current_user.administrador?
  return if (params.keys & CAMPOS_DE_CONTENIDO).empty?

  render_forbidden("Un administrador solo puede cambiar el estado de un reporte ajeno")
end
```

y la de borrado, en otra parte: `before_action -> { authorize_owner!(@reporte) }, only: :destroy`.

Dificultades concretas:

1. **La regla mezcla tres cosas**: la decisión de negocio ("un administrador ajeno solo cambia el estado"), los parámetros HTTP (`params.keys`) y la respuesta (`render_forbidden`). Para saber qué puede hacer un administrador hay que leer las tres a la vez.
2. **Solo se puede probar por HTTP.** Cada caso (autor, residente ajeno, administrador ajeno, cada campo de contenido) exige armar una petición completa con token.
3. **La regla está repartida**: edición en un método del controlador, borrado en un `lambda` y el mensaje genérico en `ApplicationController`. Si mañana cambia el permiso del administrador, hay que acordarse de los tres sitios.
4. **Los textos de los 403 están incrustados** en la lógica, así que no hay un lugar único donde ver qué se le dice a cada rol.

## La decisión

Una clase Ruby simple, `app/policies/reporte_policy.rb`, que recibe el usuario y el reporte y responde preguntas:

```ruby
politica = ReportePolicy.new(current_user, @reporte)

politica.editar?(params.keys)   # ¿puede editar estos campos?
politica.eliminar?              # ¿puede eliminarlo?
politica.motivo_de_rechazo_al_editar   # el mensaje del 403 que corresponde
```

El controlador queda así:

```ruby
def authorize_update!
  politica = ReportePolicy.new(current_user, @reporte)
  render_forbidden(politica.motivo_de_rechazo_al_editar) unless politica.editar?(params.keys)
end

def authorize_destroy!
  politica = ReportePolicy.new(current_user, @reporte)
  render_forbidden(politica.motivo_de_rechazo_al_eliminar) unless politica.eliminar?
end
```

### Reglas (sin cambios respecto de antes)

| Quién | Editar campos de contenido | Cambiar solo el estado | Eliminar |
|---|:---:|:---:|:---:|
| Autor del reporte | Sí | Sí | Sí |
| Administrador (no es el autor) | No (403) | Sí | No (403) |
| Residente (no es el autor) | No (403) | No (403) | No (403) |

## Diagramas

### Antes

```mermaid
flowchart LR
  P["PATCH / DELETE<br/>/reportes/:id"] --> C["ReportesController<br/>authorize_update!<br/>(reglas + params + respuesta)"]
  C -->|"también usa"| A["ApplicationController<br/>authorize_owner!"]
  C --> R["Respuesta 200 / 403"]
```

### Después

```mermaid
flowchart LR
  P["PATCH / DELETE<br/>/reportes/:id"] --> C["ReportesController<br/>pregunta y responde"]
  C -->|"¿puede?"| Pol["ReportePolicy<br/>(las reglas, un solo lugar)"]
  Pol -->|"sí / no + motivo"| C
  C --> R["Respuesta 200 / 403"]
  Q["ReportesQuery<br/>(filtros de GET /reportes)"] -.-> C
```

## Alternativas descartadas

| Alternativa | Por qué no |
|---|---|
| **Dejarlo en el controlador** | Es el problema original: reglas, parámetros y respuesta mezclados y solo comprobables por HTTP. |
| **Gema Pundit o CanCanCan** | Resuelven lo mismo, pero con una sola entidad que proteger no justifican una dependencia nueva, su configuración y que el equipo la aprenda antes de la entrega. La clase es pequeña y su forma (`editar?`, `eliminar?`) es la misma que usaría Pundit, así que migrar después es directo. |
| **Métodos en el modelo (`Reporte#editable_por?`)** | Haría que el modelo conozca a los usuarios y los nombres de parámetros de una petición. El modelo debe describir los datos, no quién puede tocarlos. |
| **Un `concern` o módulo en el controlador** | Mueve el código a otro archivo pero sigue acoplado a `params` y a `render`; no se podría probar sin HTTP. |

## Cómo se comprobó que nada cambió

- Los tests de autorización existentes (`autorizacion_test.rb`, `recursos_test.rb` y `cobertura_401_403_test.rb`) **pasan sin modificarlos**: mismos códigos, mismos mensajes.
- Se agregó `test/policies/reporte_policy_test.rb`, que prueba cada regla de la tabla sin armar peticiones HTTP, incluido cada campo de contenido por separado y el caso del administrador que es autor.

## Beneficios obtenidos

- Las reglas de autorización de reportes están en un solo archivo (`app/policies/reporte_policy.rb`) y el controlador no decide nada: pregunta `editar?` / `eliminar?` y responde 403.
- Cada regla se prueba sin armar peticiones HTTP (9 tests nuevos); la suite pasó de 158 a 167 tests sin modificar los de autorización existentes.
- Agregar un campo editable o una regla nueva es un cambio en un lugar, no una búsqueda de condicionales.

## Alcance y límites

- Solo se movieron las reglas de **reportes**. Las de comentarios (`authorize_owner!`), categorías y métricas (`authorize_admin!`) siguen en `ApplicationController`; son de una línea y no tienen la complejidad de la de reportes. Si crecen, el mismo patrón sirve.
- No es una mejora de rendimiento ni de seguridad: no agrega ni quita permisos. El rendimiento se trató aparte en [`docs/performance/`](../performance/correccion.md).
- Si se agregara un campo editable a `Reporte`, hay que decidir en `CAMPOS_DE_CONTENIDO` si el administrador puede cambiarlo; hoy esa lista es el único lugar donde se decide.
