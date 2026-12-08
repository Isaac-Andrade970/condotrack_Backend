require "test_helper"

# Cobertura de autorización de TODA la API: cada endpoint responde 401 sin sesión
# válida y 403 a quien no tiene permiso para esa acción.
#
# La tabla PROTEGIDAS es la fuente de verdad. Si se agrega una ruta en
# config/routes.rb y no se declara aquí (o en PUBLICAS), el primer test falla; si se
# declara pero su controlador olvida la autenticación o la autorización, fallan los
# tests de su fila.
class Cobertura401403Test < ActionDispatch::IntegrationTest
  # Rutas que no piden token a propósito. "MONTAJE /cable" es el servidor de WebSockets
  # de Rails (Action Cable): la app no define canales, así que no expone nada.
  PUBLICAS = [ "POST /signup", "POST /login", "GET /health", "GET /up", "MONTAJE /cable" ].freeze

  # Rutas protegidas. `exige` dice quién puede usarlas:
  #   :sesion         cualquier usuario autenticado (solo se prueba el 401)
  #   :administrador  solo el administrador; un residente recibe 403
  #   :autor          solo el autor del recurso; otro residente y el administrador reciben 403
  # `recurso` indica a qué registro apunta el `:id` de la ruta. PUT se prueba como PATCH.
  PROTEGIDAS = [
    { verbo: "GET", ruta: "/me", exige: :sesion },

    { verbo: "GET", ruta: "/categorias", exige: :sesion },
    { verbo: "POST", ruta: "/categorias", exige: :administrador, datos: { nombre: "Nueva" } },
    { verbo: "PATCH", ruta: "/categorias/:id", recurso: :categoria, exige: :administrador, datos: { nombre: "Cambio" } },
    { verbo: "DELETE", ruta: "/categorias/:id", recurso: :categoria, exige: :administrador },

    { verbo: "GET", ruta: "/reportes", exige: :sesion },
    { verbo: "POST", ruta: "/reportes", exige: :sesion, datos: { titulo: "Nuevo" } },
    { verbo: "GET", ruta: "/reportes/:id", recurso: :reporte, exige: :sesion },
    { verbo: "PATCH", ruta: "/reportes/:id", recurso: :reporte, exige: :autor, datos: { titulo: "Cambio" } },
    { verbo: "DELETE", ruta: "/reportes/:id", recurso: :reporte, exige: :autor },

    { verbo: "GET", ruta: "/reportes/:reporte_id/comentarios", exige: :sesion },
    { verbo: "POST", ruta: "/reportes/:reporte_id/comentarios", exige: :sesion, datos: { contenido: "Hola" } },
    { verbo: "PATCH", ruta: "/reportes/:reporte_id/comentarios/:id", recurso: :comentario, exige: :autor,
      datos: { contenido: "Cambio" } },
    { verbo: "DELETE", ruta: "/reportes/:reporte_id/comentarios/:id", recurso: :comentario, exige: :autor },

    { verbo: "GET", ruta: "/metricas", exige: :administrador }
  ].freeze

  # Rutas reales de la aplicación, como "VERBO /ruta" (sin el formato ni las rutas internas de Rails).
  def self.rutas_de_la_api
    Rails.application.routes.routes.filter_map do |ruta|
      path = ruta.path.spec.to_s.delete_suffix("(.:format)")
      next if path.start_with?("/rails/") || path.include?("*")

      verbo = ruta.verb.to_s
      verbo = "MONTAJE" if verbo.empty? # otra aplicación Rack montada en la ruta
      verbo = "PATCH" if verbo == "PUT"
      "#{verbo} #{path}"
    end.uniq
  end

  setup do
    @autor = crear_usuario(nombre: "Autor")
    @otro = crear_usuario(nombre: "Otro residente")
    @admin = crear_usuario(nombre: "Admin", rol: "administrador")
    @categoria = crear_categoria
    @reporte = crear_reporte(usuario: @autor, categoria: @categoria)
    @comentario = crear_comentario(reporte: @reporte, usuario: @autor)
  end

  # --- La tabla cubre todas las rutas ----------------------------------

  test "cada ruta de la API está en la tabla de permisos o es pública a propósito" do
    declaradas = PUBLICAS + PROTEGIDAS.map { |fila| "#{fila[:verbo]} #{fila[:ruta]}" }
    reales = self.class.rutas_de_la_api

    assert_empty reales - declaradas,
      "Rutas nuevas sin declarar. Agréguelas a PROTEGIDAS (con su permiso) o a PUBLICAS si no piden token a propósito."
    assert_empty declaradas - reales,
      "La tabla declara rutas que ya no existen en config/routes.rb."
  end

  test "las rutas públicas responden sin token" do
    get "/health"
    assert_response :ok

    get "/up"
    assert_response :ok

    post "/signup", params: { email: "nuevo@test.cl", password: "clave-de-prueba-123", nombre: "Nuevo" }, as: :json
    assert_response :created
  end

  # --- Una prueba por endpoint -----------------------------------------

  PROTEGIDAS.each do |fila|
    nombre = "#{fila[:verbo]} #{fila[:ruta]}"

    test "#{nombre} sin token responde 401" do
      pedir(fila, nil)

      assert_response :unauthorized
    end

    test "#{nombre} con un token inválido responde 401" do
      pedir(fila, { "Authorization" => "Bearer token.inventado.xyz" })

      assert_response :unauthorized
    end

    case fila[:exige]
    when :administrador
      test "#{nombre} con un residente responde 403 y no cambia nada" do
        assert_forbidden_sin_cambios(fila, @otro)
      end

      test "#{nombre} con un administrador no responde 401 ni 403" do
        pedir(fila, auth_headers(@admin))

        assert_not_includes [ 401, 403 ], response.status
      end
    when :autor
      test "#{nombre} con otro residente responde 403 y no cambia nada" do
        assert_forbidden_sin_cambios(fila, @otro)
      end

      test "#{nombre} con un administrador responde 403 y no cambia nada" do
        assert_forbidden_sin_cambios(fila, @admin)
      end

      test "#{nombre} con el autor no responde 401 ni 403" do
        pedir(fila, auth_headers(@autor))

        assert_not_includes [ 401, 403 ], response.status
      end
    when :sesion
      test "#{nombre} con cualquier usuario autenticado no responde 401 ni 403" do
        pedir(fila, auth_headers(@otro))

        assert_not_includes [ 401, 403 ], response.status
      end
    end
  end

  private

  # Hace la petición de la fila con esos headers (nil = sin token).
  def pedir(fila, headers)
    opciones = { headers: headers || {} }
    opciones.merge!(params: fila[:datos] || {}, as: :json) unless fila[:verbo] == "GET"

    public_send(fila[:verbo].downcase, ruta_real(fila), **opciones)
  end

  # Cambia `:reporte_id` y `:id` por los ids reales de los registros de prueba.
  def ruta_real(fila)
    recursos = { categoria: @categoria, reporte: @reporte, comentario: @comentario }
    fila[:ruta].sub(":reporte_id", @reporte.id.to_s).sub(":id", (recursos[fila[:recurso]]&.id).to_s)
  end

  # Estado de las tres tablas con sus fechas de actualización: si algo se crea,
  # se borra o se edita, cambia.
  def huella
    [ Categoria, Reporte, Comentario ].map { |modelo| modelo.order(:id).pluck(:id, :updated_at) }
  end

  def assert_forbidden_sin_cambios(fila, usuario)
    antes = huella

    pedir(fila, auth_headers(usuario))

    assert_response :forbidden
    assert_equal antes, huella, "El 403 no debe dejar cambios en la base de datos"
  end
end
