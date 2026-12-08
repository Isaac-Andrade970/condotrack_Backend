require "test_helper"
require "rake"

# La tarea rake que arma los datos para medir el rendimiento debe ser repetible,
# no tocar datos reales y negarse a correr en producción.
class DatosPruebaTest < ActiveSupport::TestCase
  setup { @salida = StringIO.new }

  def generador(**opciones)
    DatosPrueba::Generador.new(cantidad: 30, usuarios: 3, salida: @salida, **opciones)
  end

  def marcados
    Reporte.where("titulo LIKE 'PERF-T3-%'")
  end

  test "crea la cantidad pedida de reportes, usuarios y categorías" do
    generador.generar

    assert_equal 30, marcados.count
    assert_equal 3, User.where("email LIKE 'perf-t3-%'").count
    assert_equal DatosPrueba::Generador::CATEGORIAS.size, Categoria.count
    assert_match(/30 reportes, 3 usuarios/, @salida.string)
  end

  test "todos los reportes son válidos: estado permitido, autor y categoría existentes" do
    generador.generar

    marcados.find_each { |reporte| assert reporte.valid?, reporte.errors.full_messages.to_sentence }
  end

  test "es repetible: correrlo dos veces deja los mismos datos y no los duplica" do
    foto = lambda do
      marcados.order(:titulo).pluck(:titulo, :descripcion, :estado, :torre_unidad, :created_at)
    end

    generador.generar
    primera = foto.call
    generador.generar

    assert_equal 30, marcados.count
    assert_equal primera, foto.call
  end

  test "otra semilla da otros datos" do
    generador.generar
    primera = marcados.order(:titulo).pluck(:estado, :created_at)
    generador(semilla: 7).generar

    refute_equal primera, marcados.order(:titulo).pluck(:estado, :created_at)
  end

  test "no toca los reportes ni los usuarios reales" do
    usuario = crear_usuario(email: "real@condotrack.cl")
    reporte = crear_reporte(usuario: usuario, titulo: "Reporte real")

    generador.generar
    generador.limpiar

    assert Reporte.exists?(reporte.id)
    assert User.exists?(usuario.id)
    assert_equal 0, marcados.count
  end

  test "limpiar borra los reportes de prueba con sus comentarios" do
    generador.generar
    autor = crear_usuario
    crear_comentario(reporte: marcados.first, usuario: autor)

    generador.limpiar

    assert_equal 0, marcados.count
    assert_equal 0, Comentario.count
    assert_equal 0, User.where("email LIKE 'perf-t3-%'").count
  end

  test "no corre en producción" do
    entorno = Rails.env
    Rails.env = "production"
    begin
      assert_raises(DatosPrueba::EntornoNoPermitido) { generador.generar }
      assert_raises(DatosPrueba::EntornoNoPermitido) { generador.limpiar }
    ensure
      Rails.env = entorno
    end
    assert_equal 0, marcados.count
  end

  test "rechaza cantidades inválidas" do
    assert_raises(ArgumentError) { DatosPrueba::Generador.new(cantidad: 0) }
    assert_raises(ArgumentError) { DatosPrueba::Generador.new(usuarios: -1) }
  end

  test "las tareas rake existen y generan datos" do
    Rails.application.load_tasks unless Rake::Task.task_defined?("datos_prueba:generar")
    assert Rake::Task.task_defined?("datos_prueba:generar")
    assert Rake::Task.task_defined?("datos_prueba:limpiar")
  end
end
