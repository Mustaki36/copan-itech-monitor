# COPAN i-TECH MONITOR | Entrega operacional

La [guía de Gestión de RIS y PR](RIS-PR-V024.md) explica el registro por tipo, las asignaciones y los reportes.
Fecha: 2026-12-09. Estado: entrega técnica disponible; aceptación operacional ABIERTA.
Baseline verificada: c6ac404614f34a59adcc96ccc194ba01f22dcc33.
Evidencias: [Publicación #142](https://github.com/Mustaki36/copan-itech-monitor/actions/runs/48413146043), [Pages #52](https://github.com/Mustaki36/copan-itech-monitor/actions/runs/48413148185), [Regresión #93](https://github.com/Mustaki36/copan-itech-monitor/actions/runs/48413148447).

## Acceso y uso
1. Abrir https://mustaki36.github.io/copan-itech-monitor/ desde navegador autorizado e iniciar sesión con cuenta propia. No compartir contraseñas.
2. Consultar inventario por SP, categoría y ubicación; confirmar registro antes de operar. Registrar recepciones, retiros, transferencias o reemplazos únicamente por transacciones reales autorizadas. Si hay error, consultar historial y utilizar reversión autorizada; no duplicar movimientos.
3. Para reportes, seleccionar tipo y filtros disponibles, crear reporte desde revisión confirmada y exportar PDF o Excel. Verificar contenido antes de distribuirlo por canales autorizados.
4. Si no se confirma un movimiento, detener nuevos intentos, revisar historial y reportar incidencia al responsable de mantenimiento. No borrar almacenamiento ni modificar la base de datos como remedio.

## Aceptación operacional
Abrir https://mustaki36.github.io/copan-itech-monitor/physical-qa.html?v=2. Escanear cada etiqueta con cámara del teléfono, pegar URL, comparar ubicación física y digital, registrar alias de inspector/dispositivo, referencia de evidencia y PASS/FAIL. Exportar CSV y JSON antes de cambiar de dispositivo. Los registros son locales; no hay importación ni fusión automática.
- Verificar 70 etiquetas y estados de MOD2-05, MOD2-18 y MOD2-31 sin cambiar datos.
- Dos cuentas autorizadas en dos dispositivos: inicio de sesión, coincidencia de inventario en lectura, navegación QR y cierre de sesión. No hacer movimientos ficticios en producción.
- Abrir XLSX de prueba en Microsoft Excel de escritorio y confirmar hojas, cantidades y contenido.
- Revisor independiente: verificar evidencias, discrepancias, acciones y disposición. Utilizar [protocolo físico](FINAL-PHYSICAL-ACCEPTANCE.md).
- Registrar fecha AST, responsable, dispositivo, revisión, resultado y evidencia. No registrar credenciales, tokens ni datos sensibles.

## Autorización y entrega
Responsable COPAN: pendiente de designación. Inspector: pendiente. Revisor independiente: pendiente. Fecha y firma: pendientes. Disposición: ABIERTA.
La publicación técnica no constituye autorización empresarial ni aceptación operacional. Conservar evidencias en repositorio interno autorizado; no publicar inventario real ni fotografías internas en GitHub público.
Sin modificaciones de inventario ni contratación de servicios adicionales durante la preparación.
