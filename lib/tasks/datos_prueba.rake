require Rails.root.join("lib/datos_prueba/generador")

namespace :datos_prueba do
  desc "Genera reportes, usuarios y categorías de prueba (CANTIDAD=5000 USUARIOS=50 SEMILLA=2026). No corre en producción."
  task generar: :environment do
    DatosPrueba::Generador.new(
      cantidad: ENV.fetch("CANTIDAD", 5000),
      usuarios: ENV.fetch("USUARIOS", 50),
      semilla: ENV.fetch("SEMILLA", 2026)
    ).generar
  rescue DatosPrueba::EntornoNoPermitido, ArgumentError => e
    abort e.message
  end

  desc "Borra solo los datos creados por datos_prueba:generar. No corre en producción."
  task limpiar: :environment do
    DatosPrueba::Generador.new.limpiar
  rescue DatosPrueba::EntornoNoPermitido => e
    abort e.message
  end
end
