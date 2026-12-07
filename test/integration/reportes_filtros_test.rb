require "test_helper"

# GET /reportes con búsqueda y filtros (ReportesQuery) y la torre/unidad:
# se lista, se filtra y se edita.
class ReportesFiltrosTest < ActionDispatch::IntegrationTest
  setup do
    @autor = crear_usuario(nombre: "Autor")
    @admin = crear_usuario(nombre: "Admin", rol: "administrador")
    @ascensores = crear_categoria(nombre: "Ascensores")
    @agua = crear_categoria(nombre: "Filtraciones")

    @ascensor = crear_reporte(usuario: @autor, categoria: @ascensores, titulo: "Ascensor detenido",
      descripcion: "Se quedó en el piso 3", torre_unidad: "Torre A", estado: "pendiente")
    @filtracion = crear_reporte(usuario: @autor, categoria: @agua, titulo: "Filtración en pasillo",
      descripcion: "Gotea el techo", torre_unidad: "Torre B", estado: "en_progreso")
    @luz = crear_reporte(usuario: @autor, categoria: @ascensores, titulo: "Luz del ascensor",
      descripcion: "Parpadea", torre_unidad: "Torre B - 12", estado: "resuelto")

    @ascensor.update_columns(created_at: Time.utc(2026, 11, 1, 10))
    @filtracion.update_columns(created_at: Time.utc(2026, 11, 15, 10))
    @luz.update_columns(created_at: Time.utc(2026, 11, 30, 23, 30))
  end

  # Ids de los reportes que devuelve GET /reportes con esos filtros.
  def ids(filtros = {})
    get "/reportes", params: filtros, headers: auth_headers(@autor)
    assert_response :ok
    response.parsed_body.map { |reporte| reporte["id"] }
  end

  # --- Filtros ---------------------------------------------------------

  test "sin filtros devuelve todos los reportes en orden de creación" do
    assert_equal [ @ascensor.id, @filtracion.id, @luz.id ], ids
  end

  test "q busca en el título sin distinguir mayúsculas" do
    assert_equal [ @ascensor.id, @luz.id ], ids(q: "ASCENSOR")
  end

  test "q también busca en la descripción" do
    assert_equal [ @filtracion.id ], ids(q: "techo")
  end

  test "q trata % y _ como texto literal, no como comodines" do
    assert_empty ids(q: "%")
    assert_empty ids(q: "_")
  end

  test "estado filtra por estado" do
    assert_equal [ @filtracion.id ], ids(estado: "en_progreso")
  end

  test "categoria_id filtra por categoría" do
    assert_equal [ @ascensor.id, @luz.id ], ids(categoria_id: @ascensores.id)
  end

  test "torre filtra por torre/unidad sin distinguir mayúsculas y con coincidencia parcial" do
    assert_equal [ @filtracion.id, @luz.id ], ids(torre: "torre b")
    assert_equal [ @luz.id ], ids(torre: "12")
  end

  test "desde y hasta filtran por fecha de creación, ambos días inclusive" do
    assert_equal [ @filtracion.id, @luz.id ], ids(desde: "2026-11-10")
    assert_equal [ @ascensor.id, @filtracion.id ], ids(hasta: "2026-11-15")
    # El 30/11 a las 23:30 cuenta como parte del día 30.
    assert_equal [ @luz.id ], ids(desde: "2026-11-30", hasta: "2026-11-30")
  end

  test "los filtros se combinan" do
    assert_equal [ @luz.id ], ids(categoria_id: @ascensores.id, estado: "resuelto")
    assert_equal [ @ascensor.id ], ids(q: "ascensor", torre: "torre a")
    assert_empty ids(q: "ascensor", estado: "en_progreso")
  end

  test "un filtro vacío se ignora" do
    assert_equal [ @ascensor.id, @filtracion.id, @luz.id ], ids(q: "", estado: "", torre: " ", desde: "")
  end

  test "la paginación respeta los filtros y X-Total-Count cuenta solo los filtrados" do
    get "/reportes", params: { q: "ascensor", per_page: 1, page: 2 }, headers: auth_headers(@autor)

    assert_response :ok
    assert_equal "2", response.headers["X-Total-Count"]
    assert_equal [ @luz.id ], response.parsed_body.map { |reporte| reporte["id"] }
  end

  # --- Valores inválidos: 422 con el motivo ----------------------------

  test "un estado desconocido responde 422" do
    get "/reportes", params: { estado: "inventado" }, headers: auth_headers(@autor)

    assert_response :unprocessable_entity
    assert_match(/Estado no es válido/, response.parsed_body["errors"].first)
  end

  test "una categoría que no es número responde 422" do
    get "/reportes", params: { categoria_id: "abc" }, headers: auth_headers(@autor)

    assert_response :unprocessable_entity
    assert_match(/Categoria/, response.parsed_body["errors"].first)
  end

  test "una fecha mal formada responde 422" do
    get "/reportes", params: { desde: "ayer" }, headers: auth_headers(@autor)

    assert_response :unprocessable_entity
    assert_match(/Desde no es una fecha válida/, response.parsed_body["errors"].first)
  end

  test "desde posterior a hasta responde 422" do
    get "/reportes", params: { desde: "2026-12-01", hasta: "2026-11-01" }, headers: auth_headers(@autor)

    assert_response :unprocessable_entity
    assert_match(/posterior/, response.parsed_body["errors"].first)
  end

  test "sin token el listado filtrado responde 401" do
    get "/reportes", params: { q: "ascensor" }

    assert_response :unauthorized
  end

  # --- Torre/unidad: listar y editar -----------------------------------

  test "el listado incluye la torre/unidad de cada reporte" do
    get "/reportes", headers: auth_headers(@autor)

    torres = response.parsed_body.to_h { |reporte| [ reporte["id"], reporte["torre_unidad"] ] }
    assert_equal({ @ascensor.id => "Torre A", @filtracion.id => "Torre B", @luz.id => "Torre B - 12" }, torres)
  end

  test "crear un reporte guarda la torre/unidad" do
    post "/reportes", params: { titulo: "Ruido", categoria_id: @agua.id, torre_unidad: "Torre C" },
      headers: auth_headers(@autor), as: :json

    assert_response :created
    assert_equal "Torre C", response.parsed_body["torre_unidad"]
    assert_equal "Torre C", Reporte.find(response.parsed_body["id"]).torre_unidad
  end

  test "el autor edita la torre/unidad y el cambio queda guardado y filtrable" do
    patch "/reportes/#{@ascensor.id}", params: { torre_unidad: "Torre D" }, headers: auth_headers(@autor), as: :json

    assert_response :ok
    assert_equal "Torre D", response.parsed_body["torre_unidad"]
    assert_equal "Torre D", @ascensor.reload.torre_unidad
    assert_equal [ @ascensor.id ], ids(torre: "torre d")
  end

  test "un administrador no puede editar la torre/unidad de un reporte ajeno" do
    patch "/reportes/#{@ascensor.id}", params: { torre_unidad: "Torre Z" }, headers: auth_headers(@admin), as: :json

    assert_response :forbidden
    assert_equal "Torre A", @ascensor.reload.torre_unidad
  end
end
