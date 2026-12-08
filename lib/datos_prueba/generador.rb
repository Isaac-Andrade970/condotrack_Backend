require "bcrypt"
require "securerandom"

module DatosPrueba
  class EntornoNoPermitido < StandardError; end

  # Genera un conjunto de datos grande y repetible para medir el rendimiento de
  # GET /reportes. Todo lo que crea queda marcado ("PERF-T3-" en el título de los
  # reportes y "perf-t3-" en el email de los usuarios) para poder borrarlo sin
  # tocar datos reales. Con la misma semilla se obtienen siempre los mismos
  # reportes: la medición ANTES y la DESPUÉS se hacen sobre datos equivalentes.
  class Generador
    MARCA_REPORTE = "PERF-T3-".freeze
    PREFIJO_EMAIL = "perf-t3-".freeze
    DOMINIO_EMAIL = "@condotrack.test".freeze
    ESTADOS = { "pendiente" => 50, "en_progreso" => 30, "resuelto" => 20 }.freeze
    CATEGORIAS = %w[Ascensores Seguridad Limpieza Estacionamientos Áreas\ comunes Ruidos Gasto\ común Mantención].freeze
    TEMAS = [
      "ascensor detenido", "portón que no cierra", "fuga de agua", "ruido molesto",
      "luz quemada", "basura acumulada", "estacionamiento ocupado", "cámara sin señal",
      "gasto común mal cobrado", "filtración en el techo", "citófono con fallas", "reja dañada"
    ].freeze
    TORRES = %w[A B C D].freeze
    # Fecha fija: así "hace N días" no cambia entre una ejecución y otra.
    ANCLA = Time.utc(2026, 12, 1, 12, 0, 0)
    DIAS_DE_HISTORIA = 180
    LOTE = 1000

    def self.verificar_entorno!
      return unless Rails.env.production?

      raise EntornoNoPermitido, "Los datos de prueba no se generan en producción."
    end

    def initialize(cantidad: 5000, usuarios: 50, semilla: 2026, salida: $stdout)
      @cantidad = Integer(cantidad)
      @usuarios = Integer(usuarios)
      @semilla = Integer(semilla)
      @salida = salida
      raise ArgumentError, "CANTIDAD debe ser mayor que 0" unless @cantidad.positive?
      raise ArgumentError, "USUARIOS debe ser mayor que 0" unless @usuarios.positive?
    end

    # Reemplaza los datos marcados por un conjunto nuevo e idéntico al anterior.
    def generar
      self.class.verificar_entorno!

      ActiveRecord::Base.transaction do
        borrar_marcados
        categorias = crear_categorias
        usuarios = crear_usuarios
        crear_reportes(categorias, usuarios)
      end
      # Sin estadísticas al día el planificador de PostgreSQL elige planes que no
      # reflejan lo que haría con estos volúmenes.
      ActiveRecord::Base.connection.execute("ANALYZE reportes")

      @salida.puts "Datos de prueba listos: #{Reporte.where('titulo LIKE ?', "#{MARCA_REPORTE}%").count} reportes, " \
                   "#{marcados_usuarios.count} usuarios y #{Categoria.count} categorías (semilla #{@semilla})."
    end

    def limpiar
      self.class.verificar_entorno!

      ActiveRecord::Base.transaction { borrar_marcados }
      @salida.puts "Datos de prueba eliminados."
    end

    private

    def marcados_reportes
      Reporte.where("titulo LIKE ?", "#{MARCA_REPORTE}%")
    end

    def marcados_usuarios
      User.where("email LIKE ?", "#{PREFIJO_EMAIL}%#{DOMINIO_EMAIL}")
    end

    def borrar_marcados
      Comentario.where(reporte_id: marcados_reportes.select(:id)).delete_all
      marcados_reportes.delete_all
      marcados_usuarios.delete_all
    end

    def crear_categorias
      CATEGORIAS.map { |nombre| Categoria.find_or_create_by!(nombre: nombre) }
    end

    # Los usuarios de prueba no inician sesión: solo son autores de los reportes.
    # La clave es aleatoria y no se muestra ni se guarda en ningún lado.
    def crear_usuarios
      digest = BCrypt::Password.create(SecureRandom.alphanumeric(24), cost: BCrypt::Engine::MIN_COST)
      ahora = Time.current
      filas = Array.new(@usuarios) do |i|
        { email: format("#{PREFIJO_EMAIL}%03d#{DOMINIO_EMAIL}", i + 1), nombre: format("Residente de prueba %03d", i + 1),
          password_digest: digest, rol: "residente", created_at: ahora, updated_at: ahora }
      end
      User.insert_all!(filas)
      marcados_usuarios.order(:email).pluck(:id)
    end

    def crear_reportes(categorias, usuarios)
      azar = Random.new(@semilla)
      ids_categoria = categorias.map(&:id)
      estados = ESTADOS.flat_map { |estado, peso| [ estado ] * peso }

      (1..@cantidad).each_slice(LOTE) do |numeros|
        filas = numeros.map do |n|
          tema = TEMAS[azar.rand(TEMAS.size)]
          creado = ANCLA - azar.rand(DIAS_DE_HISTORIA * 24 * 3600)
          {
            titulo: format("#{MARCA_REPORTE}%05d %s", n, tema.capitalize),
            descripcion: "Se informa #{tema} en la torre #{TORRES[azar.rand(TORRES.size)]}. Reporte de prueba número #{n}.",
            estado: estados[azar.rand(estados.size)],
            torre_unidad: "Torre #{TORRES[azar.rand(TORRES.size)]} - #{azar.rand(1..60)}",
            categoria_id: ids_categoria[azar.rand(ids_categoria.size)],
            usuario_id: usuarios[azar.rand(usuarios.size)],
            created_at: creado, updated_at: creado
          }
        end
        Reporte.insert_all!(filas)
      end
    end
  end
end
