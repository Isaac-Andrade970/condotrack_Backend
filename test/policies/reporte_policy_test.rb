require "test_helper"

# Reglas de autorización de reportes, sin pasar por HTTP.
class ReportePolicyTest < ActiveSupport::TestCase
  setup do
    @autor = crear_usuario(nombre: "Autor")
    @ajeno = crear_usuario(nombre: "Ajeno")
    @admin = crear_usuario(nombre: "Admin", rol: "administrador")
    @reporte = crear_reporte(usuario: @autor)
  end

  def politica(usuario)
    ReportePolicy.new(usuario, @reporte)
  end

  test "el autor edita cualquier campo, incluido el estado" do
    assert politica(@autor).editar?(%w[titulo descripcion torre_unidad categoria_id estado])
    assert politica(@autor).editar?
  end

  test "el autor elimina su reporte" do
    assert politica(@autor).eliminar?
  end

  test "un residente ajeno no edita ni elimina" do
    assert_not politica(@ajeno).editar?(%w[estado])
    assert_not politica(@ajeno).editar?(%w[titulo])
    assert_not politica(@ajeno).eliminar?
  end

  test "un administrador ajeno solo cambia el estado" do
    assert politica(@admin).editar?(%w[estado])
    assert politica(@admin).editar?
  end

  test "un administrador ajeno no edita el contenido, sea cual sea el campo" do
    ReportePolicy::CAMPOS_DE_CONTENIDO.each do |campo|
      assert_not politica(@admin).editar?([ "estado", campo ]), "no debería poder editar #{campo}"
    end
  end

  test "un administrador ajeno no elimina" do
    assert_not politica(@admin).eliminar?
  end

  test "un administrador que es autor edita y elimina como cualquier autor" do
    propio = crear_reporte(usuario: @admin)
    politica_propia = ReportePolicy.new(@admin, propio)

    assert politica_propia.editar?(%w[titulo])
    assert politica_propia.eliminar?
  end

  test "acepta los nombres de campo como símbolos" do
    assert_not politica(@admin).editar?([ :titulo ])
    assert politica(@admin).editar?([ :estado ])
  end

  test "los mensajes de rechazo distinguen al administrador de los demás" do
    assert_equal ReportePolicy::MENSAJE_SOLO_ESTADO, politica(@admin).motivo_de_rechazo_al_editar
    assert_equal ReportePolicy::MENSAJE_SIN_PERMISO, politica(@ajeno).motivo_de_rechazo_al_editar
    assert_equal ReportePolicy::MENSAJE_SIN_PERMISO, politica(@admin).motivo_de_rechazo_al_eliminar
  end
end
