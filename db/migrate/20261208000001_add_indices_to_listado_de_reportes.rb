# Índices para GET /reportes (diagnóstico en docs/performance/diagnostico.md).
#
# - (created_at, id) y (estado, created_at, id): la página se ordena por
#   created_at, id; con estos índices PostgreSQL lee solo las 20 filas que
#   necesita en vez de ordenar toda la tabla.
# - GIN con pg_trgm: los filtros q y torre usan ILIKE '%texto%', que un índice
#   B-tree no puede resolver.
#
# pg_trgm viene con PostgreSQL y es una extensión "de confianza" (la puede
# crear el dueño de la base). CONCURRENTLY evita bloquear escrituras al crear
# los índices, por eso la migración no usa transacción.
class AddIndicesToListadoDeReportes < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    enable_extension "pg_trgm"

    add_index :reportes, [ :created_at, :id ],
      name: "index_reportes_on_created_at_and_id", algorithm: :concurrently
    add_index :reportes, [ :estado, :created_at, :id ],
      name: "index_reportes_on_estado_and_created_at_and_id", algorithm: :concurrently

    %i[titulo descripcion torre_unidad].each do |columna|
      add_index :reportes, columna,
        name: "index_reportes_on_#{columna}_trgm", using: :gin, opclass: :gin_trgm_ops,
        algorithm: :concurrently
    end
  end
end
