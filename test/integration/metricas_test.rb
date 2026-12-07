require "test_helper"

# GET /metricas: solo administrador. 401 = sin sesion valida; 403 = sin permiso.
class MetricasTest < ActionDispatch::IntegrationTest
  setup do
    @residente = crear_usuario(nombre: "Residente")
    @admin = crear_usuario(nombre: "Admin", rol: "administrador")
    @categoria = crear_categoria
    @otra = crear_categoria
  end

  test "sin token no se pueden ver las metricas (401)" do
    get "/metricas"

    assert_response :unauthorized
  end

  test "un residente no puede ver las metricas (403)" do
    get "/metricas", headers: auth_headers(@residente)

    assert_response :forbidden
  end

  test "un administrador ve los reportes por estado y por categoria" do
    crear_reporte(usuario: @residente, categoria: @categoria)
    crear_reporte(usuario: @residente, categoria: @categoria).update!(estado: "en_progreso")
    crear_reporte(usuario: @residente, categoria: @otra).update!(estado: "resuelto")

    get "/metricas", headers: auth_headers(@admin)

    assert_response :ok
    body = response.parsed_body
    assert_equal 3, body["total"]
    assert_equal({ "pendiente" => 1, "en_progreso" => 1, "resuelto" => 1 }, body["por_estado"])

    por_categoria = body["por_categoria"].to_h { |c| [ c["categoria"], c["total"] ] }
    assert_equal 2, por_categoria[@categoria.nombre]
    assert_equal 1, por_categoria[@otra.nombre]
  end
end
