# Seguridad — CondoTrack Backend

## Objetivo

Detectar secretos publicados accidentalmente en el backend Rails y en el historial de Git. El workflow `.github/workflows/gitleaks.yml` se ejecuta al recibir cambios (`push`), abrir o actualizar un pull request (`pull_request`) y manualmente (`workflow_dispatch`).

## Alcance de los controles

- `gitleaks/gitleaks-action@v3`: revisa los cambios del evento GitHub Actions.
- `gitleaks git --redact --log-opts="HEAD" /repo`: revisa todos los commits alcanzables desde la rama actual tras un checkout con `fetch-depth: 0`.
- `--redact` evita imprimir el valor completo de un secreto detectado. Si hay alertas, investigar su ubicación sin compartir contenido sensible.

## Protección de credenciales

- No versionar `.env`, contraseñas, tokens, `config/master.key`, `config/credentials/*.key`, secretos JWT, claves externas ni credenciales de PostgreSQL.
- Los archivos de ejemplo deben usar placeholders, no credenciales reales. Revisar seeds, README, fixtures, reportes de pruebas y colecciones Postman.
- No subir backups ni volcados de bases de datos reales. Tratar los tokens y datos de usuarios de los logs como sensibles.
- Guardar secretos de producción en el entorno de despliegue o un servicio de secretos autorizado y limitar su acceso.
- Un cambio posterior que elimina una contraseña del código **no** elimina su exposición previa en el historial.

## Procedimiento ante un hallazgo

1. No copiar el secreto en Jira, GitHub, capturas ni mensajes.
2. Comprobar si es real o un falso positivo mediante una revisión autorizada.
3. Si es real, revocar o rotar la credencial inmediatamente y actualizar su configuración segura.
4. Coordinar cualquier modificación del historial compartido con el equipo; no reescribirlo unilateralmente.
5. Repetir ambos escaneos y documentar la evidencia, sin incorporar excepciones para ocultar problemas reales.

## Evidencia de SCRUM-242


## Evidencia de SCRUM-242

- Rama: `feature/scrum-242-gitleaks`.
- Estado: validado el 7 de diciembre de 2026.
- Resultado: 31 commits examinados, sin secretos detectados.
- Alcance: historial Git alcanzable desde la rama actual.
- Evidencia: https://github.com/Isaac-Andrade970/condotrack_Backend/actions/runs/47869151897
- PR del backend: pendiente de crear.
- La ausencia de alertas no garantiza que no existan secretos o vulnerabilidades de otro tipo.
