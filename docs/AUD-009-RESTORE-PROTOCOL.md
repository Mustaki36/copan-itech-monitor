# AUD-009 — Protocolo de restauración aislada
Estado: pendiente de ejecución. No restaurar sobre producción.
1. Identificar respaldo v0.01 y commit 2b4085741e0ed2914d391ef2fa08cfeb1c1d5392. El respaldo Git protege código, no equivale a respaldo de base de datos.
2. Inventariar exportaciones autorizadas de esquema, datos, objetos privados y metadatos; registrar fecha AST, alcance, SHA-256 y responsable. No copiar credenciales ni datos corporativos a GitHub público.
3. Restaurar exclusivamente en PostgreSQL aislado o entorno corporativo autorizado sin gasto adicional. Usar fixtures sintéticos si no hay autorización de datos reales; identificar alcance de la evidencia.
4. Comparar conteos por tabla, claves, restricciones, relaciones RIS/PR/SP, cantidades, historial, revisiones SOP y hashes de objetos. Verificar RLS y permisos sin elevar usuarios.
5. Probar lectura, reportes, transacciones autorizadas y reversión en aislamiento. Registrar RPO/RTO medidos, errores y evidencias. No declarar recuperación operacional por una prueba de código.
6. Revisor independiente verifica resultados. Cualquier restauración real requiere autorización separada, ventana de mantenimiento y plan de reversión.
