class ReportesController < ApplicationController
  before_action :set_reporte, only: [ :show, :update, :destroy ]
  before_action :authorize_update!, only: :update
  before_action :authorize_destroy!, only: :destroy

  # Un filtro con un valor inválido (estado desconocido, fecha mal formada...) es
  # un 422 con el motivo, no un listado vacío que parezca correcto.
  rescue_from ReportesQuery::ParametroInvalido do |error|
    render json: { errors: [ error.message ] }, status: :unprocessable_entity
  end

  def index
    render json: paginate(ReportesQuery.new(params).call)
  end

  def show
    render json: @reporte
  end

  def create
    reporte = current_user.reportes.new(reporte_params)

    if reporte.save
      render json: reporte, status: :created
    else
      render json: { errors: reporte.errors.full_messages }, status: :unprocessable_entity
    end
  end

  def update
    if @reporte.update(reporte_params)
      render json: @reporte
    else
      render json: { errors: @reporte.errors.full_messages }, status: :unprocessable_entity
    end
  end

  def destroy
    @reporte.destroy
    head :no_content
  end

  private

  def set_reporte
    @reporte = Reporte.find(params[:id])
  end

  # Las reglas (autor, administrador ajeno, residente ajeno) viven en ReportePolicy.
  def authorize_update!
    politica = ReportePolicy.new(current_user, @reporte)
    render_forbidden(politica.motivo_de_rechazo_al_editar) unless politica.editar?(params.keys)
  end

  def authorize_destroy!
    politica = ReportePolicy.new(current_user, @reporte)
    render_forbidden(politica.motivo_de_rechazo_al_eliminar) unless politica.eliminar?
  end

  def reporte_params
    params.permit(:titulo, :descripcion, :estado, :torre_unidad, :categoria_id)
  end
end
