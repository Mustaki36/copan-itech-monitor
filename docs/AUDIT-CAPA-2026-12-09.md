# Matriz CAPA AUD-001 a AUD-014
09-DIC-2026. Responsables funcionales propuestos, no asignaciones humanas confirmadas. Todos abiertos salvo cierre con evidencia independiente.

| ID | Prioridad | Área | Acción | Criterio de aceptación | Estado |
|---|---|---|---|---|---|
| AUD-001 | Alta | Documentación | Manual vigente y README histórico diferenciado | Manual publicado y revisión Drive | Documentado; revisión independiente pendiente |
| AUD-002 | Crítica | Seguridad | Autorizar roles PM individuales | Dos cuentas autorizadas y pruebas RLS | Abierto |
| AUD-003 | Crítica | Tecnología | Validar Realtime real | Dos sesiones independientes con cambios autorizados | Abierto |
| AUD-004 | Alta | QA | Aislar contextos de descarga | 14 archivos y CI PASS | Verificado técnicamente; revisión independiente pendiente |
| AUD-005 | Media | Calidad | Verificar logo Excel | Inspección visual Excel escritorio | Abierto |
| AUD-006 | Alta | Producto | Validar RIS–PR–SP | Rechazo de asociaciones inválidas | Abierto |
| AUD-007 | Alta | Calidad | Validar páginas SOP | Referencia dentro del PDF aprobado | Abierto |
| AUD-008 | Alta | Tecnología | Paginación servidor | Prueba con más de 1000 registros aislados | Reportes PASS; selectores pendientes |
| AUD-009 | Alta | Continuidad | Restauración de respaldo | Restauración aislada y comparación | Abierto |
| AUD-010 | Alta | QA | Safari iPhone | Evidencia dispositivo físico | Abierto |
| AUD-011 | Media | Producto | Filtros restantes | Resultados contra datos representativos | Abierto |
| AUD-012 | Alta | Operaciones | Recurrencia PM | Fechas y prevención duplicados | Abierto |
| AUD-013 | Alta | Ingeniería | Validar umbrales | Manual fabricante aprobado | Abierto |
| AUD-014 | Alta | Inventario | Integración PM inventario | Consumo autorizado atómico y trazable | Abierto |

Run 48433020099: seguridad PASS; exportación FAIL tras diez descargas incluso con recarga. No publicar como aceptado. Conservar v0.01 y datos.

Evidencia AUD-004: run 48433502809 PASS, artefacto 16347902037 inspeccionado: ZIP íntegro, 7 PDF legibles de una página con imagen y título, 7 XLSX legibles con imagen PNG y relaciones de dibujo internas. Datos vacíos aislados. Contextos independientes resolvieron el fallo de CI; no prueba descargas ilimitadas en producción. AUD-005 abierto: openpyxl no reconoce imágenes visibles. Revisión independiente pendiente.

AUD-001: manual vigente editable creado en carpeta Drive del proyecto, ID 1hGxxcbsoG5dU0s0hwkh-ytErrnacP3nQihE89cYBLL8; README históricos conservados. Revisión independiente pendiente. AUD-002/003: requieren autorización de cuentas individuales y roles específicos, sin elevación automática.

AUD-008: run 48434984516 PASS dominio y seguridad; log PASS pagination 1251 isolated records for simple and composite keys. Regresión 14 exportaciones PASS con datos vacíos. Selectores paginados en eefd9d8ca17c291f932f503dbdfe71c8f8223c5b; run 48435142232 pendiente. Límite 20000, bloques 500, no garantiza snapshot consistente ante cambios concurrentes de igual cardinalidad. Pendiente prueba de selectores y rendimiento real.
