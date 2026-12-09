# COPAN i-TECH MONITOR | Entrega operacional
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

## Adenda de auditoría integral documental y estática — 09-DIC-2026
Candidato revisado: 1d8bac6c1d55b95718c88e891f22d4d95a55ced2. No equivale a aceptación física ni publicación PM operacional. Mantener README históricos como archivo, no como instrucciones vigentes.
### Inventario y monitoreo
Documentar Engineering Control Center, salud i-Tech, vida calendario 12 meses, registro printer, inspección, Storage Management, categorías, piezas y repuestos, reemplazo, reportes PDF/Excel/JSON, análisis predictivo y academia. La academia y sus simulaciones no son transacciones reales. Las predicciones son orientativas; validar umbrales con fabricante. Para alta, recepción, retiro, transferencia, reversión y recuperación de movimiento pendiente: verificar autorización, SP, ubicación, cantidad, historial y revisión; no reintentar a ciegas. Distinguir JSON de respaldo restaurable probado. No publicar información interna.
### Acceso y continuidad
Cuenta individual, recuperación de contraseña, cierre de sesión, estado online/Realtime, revisión y cambios pendientes. Descargar pendientes antes de recargar; no borrar almacenamiento con operaciones pendientes. Escalar conflictos y discrepancias al responsable. Validar restauración, revocación, expiración de sesión, acceso cruzado y PWA/caché en dispositivo real. No asumir que noindex protege información.
### PM Management (candidato, no aprobado)
RIS máquina, PR conjunto modular, SP componente de catálogo. Plan por RIS+PR; SP en checklist. Roles planner, supervisor, technician, auditor; aprobación separada del creador. Registrar activo, componente, plan/revisión, checklist, SOP aprobado, asignación, reconocimiento SOP, ejecución PASS/FAIL con evidencia, revisión y cierre. No iniciar sin SOP disponible; no cerrar con FAIL pendiente. Referencias de página requieren validar contra PDF real. Reconciliar metadatos/objetos y SHA-256 sin borrado automático; detener y escalar discrepancias. Directorio de técnicos activos, selectores dependientes RIS/PR y SOP/revisión; asociación SP y permisos reales pendientes de aceptación.
### Reportes PM
Siete tipos: Work Orders, Master Schedule, Compliance, Corrective Actions, Maintenance History, Technical Document Register, Audit Trail. PDF y XLSX. Filtros RIS/PR/fecha para órdenes, programación y cumplimiento; estado no aplicable a cumplimiento. Otros cuatro tipos sin esos filtros. Cumplimiento: órdenes vencidas en AST cerradas a tiempo / órdenes vencidas; no confundir con porcentaje de cierre. Límite de consulta 1000: no presentar resultado truncado como completo; implementar paginación/filtrado servidor. Validar logo, encabezados, datos representativos, fechas, ceros iniciales, privacidad, Excel escritorio y PDF visualmente.
### Brechas y criterios de liberación
P0: roles PM reales autorizados, RLS y Realtime con dos sesiones, publicación controlada y verificación pública; no sustituir por QA simulado. P1: prueba consecutiva de 14 descargas (fallo tras diez en runs 48432222743 y 48432641187; los formatos funcionan acumuladamente), run 48433020099 pendiente de confirmar; verificar logo Excel, iPhone Safari, formularios sucios, referencias PDF y recuperación. P1: validar calendario recurrente operacional, asociación RIS–PR–SP, integración inventario y permisos de reportes; no prometer funciones QA como operacionales. P2: filtros restantes, paginación, accesibilidad, capacitación, respaldo/restauración, límites de servicio y soporte. Mantener v0.01 y datos; sin gastos adicionales. Registrar responsable, evidencia, SHA, fecha AST, resultado y revisor independiente. No declarar cierre sin aceptación. Esta auditoría es estática/documental, no recorrido autenticado completo.
