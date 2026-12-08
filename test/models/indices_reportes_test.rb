require "test_helper"

# Los índices de GET /reportes (docs/performance/diagnostico.md). Con pocas filas
# PostgreSQL prefiere recorrer la tabla, así que se desactiva el Seq Scan solo
# dentro de la transacción del test para comprobar que cada consulta *puede*
# usar el índice previsto.
class IndicesReportesTest < ActiveSupport::TestCase
  INDICES = %w[
    index_reportes_on_created_at_and_id
    index_reportes_on_estado_and_created_at_and_id
    index_reportes_on_titulo_trgm
    index_reportes_on_descripcion_trgm
    index_reportes_on_torre_unidad_trgm
  ].freeze

  test "existen los índices del listado" do
    existentes = ActiveRecord::Base.connection.indexes(:reportes).map(&:name)

    assert_empty INDICES - existentes
  end

  test "la extensión pg_trgm está habilitada" do
    assert ActiveRecord::Base.connection.extension_enabled?("pg_trgm")
  end

  test "la página sin filtros se ordena con el índice (created_at, id)" do
    assert_usa_indice "index_reportes_on_created_at_and_id", ReportesQuery.new({}).call.limit(20)
  end

  test "la página filtrada por estado usa el índice (estado, created_at, id)" do
    assert_usa_indice "index_reportes_on_estado_and_created_at_and_id",
      ReportesQuery.new({ estado: "pendiente" }).call.limit(20)
  end

  test "la búsqueda de texto usa los índices trigram" do
    plan = plan_sin_seq_scan(ReportesQuery.new({ q: "ascensor" }).call.except(:order))

    assert_includes plan, "index_reportes_on_titulo_trgm"
    assert_includes plan, "index_reportes_on_descripcion_trgm"
  end

  test "el filtro por torre usa el índice trigram" do
    assert_usa_indice "index_reportes_on_torre_unidad_trgm",
      ReportesQuery.new({ torre: "Torre A" }).call.except(:order)
  end

  private

  def assert_usa_indice(nombre, relacion)
    assert_includes plan_sin_seq_scan(relacion), nombre
  end

  def plan_sin_seq_scan(relacion)
    ActiveRecord::Base.connection.execute("SET LOCAL enable_seqscan = off")
    relacion.explain.inspect
  end
end
