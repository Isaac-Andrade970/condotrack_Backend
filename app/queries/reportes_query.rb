# Arma la consulta del listado de reportes (GET /reportes) a partir de los
# parámetros del request. Todos los filtros son opcionales y combinables; uno
# vacío se ignora. Si un valor no es válido lanza ParametroInvalido, que el
# controlador responde como 422 en vez de devolver un listado engañoso.
#
#   q            texto en el título o la descripción (sin distinguir mayúsculas)
#   estado       pendiente, en_progreso o resuelto
#   categoria_id id de la categoría
#   torre        texto en la torre/unidad (sin distinguir mayúsculas)
#   desde, hasta fecha de creación, AAAA-MM-DD (ambos días inclusive)
class ReportesQuery
  class ParametroInvalido < StandardError; end

  def initialize(params, scope = Reporte.all)
    @params = params
    @scope = scope
  end

  def call
    scope = por_texto(@scope)
    scope = por_estado(scope)
    scope = por_categoria(scope)
    scope = por_torre(scope)
    scope = por_fechas(scope)
    scope.order(:created_at, :id)
  end

  private

  def valor(nombre)
    @params[nombre].to_s.strip.presence
  end

  def por_texto(scope)
    texto = valor(:q)
    return scope if texto.nil?

    patron = "%#{Reporte.sanitize_sql_like(texto)}%"
    scope.where("reportes.titulo ILIKE :patron OR reportes.descripcion ILIKE :patron", patron: patron)
  end

  def por_estado(scope)
    estado = valor(:estado)
    return scope if estado.nil?

    unless Reporte::ESTADOS.include?(estado)
      raise ParametroInvalido, "Estado no es válido (use: #{Reporte::ESTADOS.join(', ')})"
    end

    scope.where(estado: estado)
  end

  def por_categoria(scope)
    bruto = valor(:categoria_id)
    return scope if bruto.nil?

    id = Integer(bruto, exception: false)
    raise ParametroInvalido, "Categoria no es válida (debe ser un número)" if id.nil?

    scope.where(categoria_id: id)
  end

  def por_torre(scope)
    torre = valor(:torre)
    return scope if torre.nil?

    scope.where("reportes.torre_unidad ILIKE ?", "%#{Reporte.sanitize_sql_like(torre)}%")
  end

  def por_fechas(scope)
    desde = fecha(:desde, "Desde")
    hasta = fecha(:hasta, "Hasta")

    if desde && hasta && desde > hasta
      raise ParametroInvalido, "Desde no puede ser posterior a hasta"
    end

    scope = scope.where(created_at: desde.beginning_of_day..) if desde
    scope = scope.where(created_at: ..hasta.end_of_day) if hasta
    scope
  end

  def fecha(nombre, etiqueta)
    bruto = valor(nombre)
    return nil if bruto.nil?

    Date.iso8601(bruto)
  rescue Date::Error
    raise ParametroInvalido, "#{etiqueta} no es una fecha válida (use AAAA-MM-DD)"
  end
end
