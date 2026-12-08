# Diagnóstico de GET /reportes: para cada escenario de la medición (A-D, más el
# listado sin paginar que usa la web) imprime las consultas SQL que se ejecutan,
# su plan con EXPLAIN (ANALYZE, BUFFERS) y el tiempo de la acción en el
# controlador. Los escenarios A-D son los mismos de docs/performance/antes.md.
#
#   bin/rails runner script/diagnostico_reportes.rb
#
# Requiere datos: bin/rails datos_prueba:generar. Solo para desarrollo o test.
abort "No se ejecuta en producción." if Rails.env.production?

ESCENARIOS = {
  "A - Listado paginado" => { page: "1", per_page: "20" },
  "B - Filtro por estado" => { estado: "pendiente", page: "1", per_page: "20" },
  "C - Búsqueda por texto" => { q: "ascensor", page: "1", per_page: "20" },
  "D - Filtros combinados" => { estado: "pendiente", q: "ascensor", page: "1", per_page: "20" },
  "E - Listado sin paginar (lo que pide la web)" => {}
}.freeze

def plan(relacion)
  relacion.explain(:analyze, :buffers).inspect
end

puts "Reportes en la base: #{Reporte.count}"
puts "PostgreSQL: #{ActiveRecord::Base.connection.select_value('SHOW server_version')}"
puts

usuario = User.order(:id).first or abort "No hay usuarios: ejecute bin/rails datos_prueba:generar."
cabeceras = { "Authorization" => "Bearer #{JsonWebToken.encode(user_id: usuario.id)}", "Host" => "localhost" }
sesion = ActionDispatch::Integration::Session.new(Rails.application)

ESCENARIOS.each do |nombre, parametros|
  puts "=" * 78, nombre, "=" * 78
  puts "Parámetros: #{parametros.empty? ? '(ninguno)' : parametros.to_query}"

  consultas = []
  acciones = []
  sql = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, datos|
    consultas << datos[:sql] unless datos[:name] == "SCHEMA" || datos[:sql].match?(/\A\s*(BEGIN|COMMIT)/)
  end
  accion = ActiveSupport::Notifications.subscribe("process_action.action_controller") do |evento|
    acciones << evento
  end

  3.times { sesion.get("/reportes", params: parametros, headers: cabeceras) } # calienta cachés
  consultas.clear
  acciones.clear
  sesion.get("/reportes", params: parametros, headers: cabeceras)
  ActiveSupport::Notifications.unsubscribe(sql)
  ActiveSupport::Notifications.unsubscribe(accion)

  evento = acciones.last
  datos = evento.payload
  puts "HTTP #{sesion.response.status}, #{JSON.parse(sesion.response.body).size} filas en el cuerpo, " \
       "X-Total-Count: #{sesion.response.headers['X-Total-Count'] || '(no se envía)'}"
  puts "Controlador: #{evento.duration.round(1)} ms en total " \
       "(ActiveRecord #{datos[:db_runtime].to_f.round(1)} ms, serialización/vistas #{datos[:view_runtime].to_f.round(1)} ms)"
  puts "Consultas SQL por request: #{consultas.size}"
  consultas.each { |c| puts "  - #{c.squish}" }
  puts

  # Las consultas fuera de un request necesitan el contexto de ejecución de Rails.
  Rails.application.executor.wrap do
    base = ReportesQuery.new(parametros).call
    if parametros.key?(:page)
      puts "--- EXPLAIN (ANALYZE, BUFFERS) de COUNT(*) (X-Total-Count)"
      cuenta = base.except(:order).select("COUNT(*)").to_sql
      puts ActiveRecord::Base.connection.select_values("EXPLAIN (ANALYZE, BUFFERS) #{cuenta}").join("\n")
      puts
      puts "--- EXPLAIN (ANALYZE, BUFFERS) de la página"
      puts plan(base.offset(0).limit(parametros[:per_page].to_i))
    else
      puts "--- EXPLAIN (ANALYZE, BUFFERS) del listado completo"
      puts plan(base)
    end
    puts
  end
end
