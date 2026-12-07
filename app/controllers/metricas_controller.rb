class MetricasController < ApplicationController
  before_action :authorize_admin!

  # GET /metricas (solo administrador): conteo de reportes por estado y categoría.
  def index
    por_estado = Reporte.group(:estado).count
    por_categoria = Reporte.group(:categoria_id).count

    categorias = Categoria.order(:nombre).map do |categoria|
      { categoria: categoria.nombre, total: por_categoria.fetch(categoria.id, 0) }
    end

    render json: {
      total: por_estado.values.sum,
      por_estado: Reporte::ESTADOS.index_with { |estado| por_estado.fetch(estado, 0) },
      por_categoria: categorias
    }
  end
end
