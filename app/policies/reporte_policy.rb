# Quién puede hacer qué con un reporte. Es la única fuente de estas reglas: el
# controlador pregunta y responde 403 con el mensaje que corresponda, sin
# repetir las condiciones.
#
#   - El autor edita todo su reporte y lo elimina.
#   - Un administrador ajeno solo cambia el estado (gestión del caso); no
#     edita lo que escribió el residente ni lo elimina.
#   - Un residente ajeno no modifica nada.
class ReportePolicy
  # Campos que solo puede cambiar el autor.
  CAMPOS_DE_CONTENIDO = %w[titulo descripcion torre_unidad categoria_id].freeze

  MENSAJE_SIN_PERMISO = "No tienes permiso para modificar este recurso".freeze
  MENSAJE_SOLO_ESTADO = "Un administrador solo puede cambiar el estado de un reporte ajeno".freeze

  def initialize(usuario, reporte)
    @usuario = usuario
    @reporte = reporte
  end

  # campos: nombres de los parámetros que envía el cliente.
  def editar?(campos = [])
    autor? || (@usuario.administrador? && (campos.map(&:to_s) & CAMPOS_DE_CONTENIDO).empty?)
  end

  def eliminar?
    autor?
  end

  # Mensaje del 403 cuando editar? es falso: a un administrador se le explica
  # qué sí puede hacer; a los demás, que no tienen permiso.
  def motivo_de_rechazo_al_editar
    @usuario.administrador? ? MENSAJE_SOLO_ESTADO : MENSAJE_SIN_PERMISO
  end

  def motivo_de_rechazo_al_eliminar
    MENSAJE_SIN_PERMISO
  end

  private

  def autor?
    @reporte.usuario_id == @usuario.id
  end
end
