# Gestión de RIS y PR · v0.02.3-dev

Esta guía describe la versión histórica v0.02.3-dev, cuyo catálogo solo gestionaba printers. La [guía vigente de RIS y PR](RIS-PR-V024.md) incluye printers, otros equipos y conjuntos. Un RIS identifica a la máquina. El supervisor administra las fichas en **Gestión de RIS y PR**. Un técnico autorizado puede seleccionar un PR registrado en **Gestión de Printers**, revisar su asignación y confirmar el RIS de destino. El sistema utiliza la fecha y hora del servidor y muestra las horas en Puerto Rico. Las fichas archivadas y sus asignaciones siguen disponibles en las consultas.

Cada traslado cierra el intervalo anterior y abre el nuevo en una transacción. La revisión impide aplicar una selección obsoleta. Si se pierde la respuesta, se recupera la operación pendiente desde el mismo navegador y cuenta. El recibo vincula la solicitud a su identificador original. Las demás sesiones reciben la revisión por Realtime y disponen de consulta periódica de respaldo.

La migración conserva los identificadores de registros y los datos originales. Una asignación observada puede tener fecha de instalación desconocida. Solo se reconstruyen cambios antiguos cuando el historial identifica explícitamente la reasignación y su fecha. El reporte distingue el RIS actual del RIS de la intervención y conserva esas diferencias al exportar. Un reemplazo ingresado después del traslado requiere una asignación verificable en la fecha y hora de instalación.

El reporte de ejecución PM conserva el RIS planificado y distingue el RIS físico documentado al ejecutar cada actividad. El personal con acceso PM puede consultarlo desde el Centro de Reportes. Una orden anterior o un PR sin asignación verificable mantiene su ubicación histórica como desconocida.

## Despliegue y recuperación

1. Ejecutar la aceptación con datos sintéticos fuera de producción. Verificar la regresión y las dos sesiones autenticadas en el PR. Comparar antes de intervenir el esquema, la revisión del workspace y las relaciones que deben conservarse.
2. Como propietario de la migración, aplicar en una sola transacción el checkpoint, el catálogo, las protecciones de eventos y los cambios de PM, en el orden definido en [ris-pr-release.sql](../db/ris-pr-release.sql). Comparar integridad, permisos, estado de asignaciones y funciones después de confirmar.
3. Integrar el candidato aprobado y comparar los activos de GitHub Pages con el commit publicado. Los resultados de esta entrega se registran en el [Issue #11](https://github.com/Mustaki36/copan-itech-monitor/issues/11).
4. Ante una incidencia previa al primer uso, [ris-pr-release-rollback.sql](../db/ris-pr-release-rollback.sql) verifica el checkpoint y restaura las funciones y privilegios previos. Conserva la evidencia en el esquema privado. Si la revisión cambió o se asentaron operaciones, el procedimiento se detiene. En ese caso, conservar los libros y conciliar los cambios antes de una corrección hacia adelante.

El [ensayo de recuperación](../tests/ris-pr-release-recovery.sh) comprueba en una base desechable que un fallo tardío revierte el lote entero y que la reversión protege la actividad posterior. Las verificaciones físicas de planta mantienen su expediente independiente.
