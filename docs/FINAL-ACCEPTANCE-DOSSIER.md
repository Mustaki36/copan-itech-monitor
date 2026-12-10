# COPAN i-TECH MONITOR | Acceptance dossier
Status: OPEN — not final release certification.

## Verified evidence
- Pages #36: https://github.com/Mustaki36/copan-itech-monitor/actions/runs/48383953454
- Regression #77: https://github.com/Mustaki36/copan-itech-monitor/actions/runs/48383953470
- Auth, RLS, Realtime, v051 and v053 authenticated RPC #15: https://github.com/Mustaki36/copan-itech-monitor/actions/runs/48383953551
- PDF visual sample and extraction #59: https://github.com/Mustaki36/copan-itech-monitor/actions/runs/48378024183
- Linked replacement and reversal: implemented at 697120ec1b16e2dae7291fea3cd2f3f9223ca71b; CI pending. Synthetic printer QA-PR-001, RIS QA-RIS-001, stock 8→7→8, retained record and duplicate reversal rejection.

## Outstanding gates
- Physical scan of all 70 labels and confirmation of three out-of-service locations.
- Two independent physical devices and authorized accounts, read-only production verification.
- Independent reviewer signoff with evidence and discrepancies.
- Follow FINAL-PHYSICAL-ACCEPTANCE.md. Do not record credentials or modify production for QA.

## Approval record
Reviewer: pending. Date: pending. Physical evidence: pending. Disposition: OPEN.

## Evidence reconciliation — 2026-12-09
Existing CI logs reviewed without rerunning tests or changing production data.
- Deployment #129: https://github.com/Mustaki36/copan-itech-monitor/actions/runs/48394274313 (success, ab84f214).
- Pages #39: https://github.com/Mustaki36/copan-itech-monitor/actions/runs/48394267857 (public HTML, cache 0609, inventory controls and Storage assets PASS).
- Regression #80: https://github.com/Mustaki36/copan-itech-monitor/actions/runs/48394268014 (static, browser, database success; synthetic inventory, mobile overflow, rendered PDF and text extraction PASS). PDF artifact: https://github.com/Mustaki36/copan-itech-monitor/actions/runs/48394268014/artifacts/16330327060
- Local Auth Realtime #17: https://github.com/Mustaki36/copan-itech-monitor/actions/runs/48394221863 (697120ec): two independent users, outsider RLS, committed Realtime event and readback, v051 migration, v053 authenticated RPC and linked replacement/reversal stock 8→7→8 PASS. Supersedes earlier CI-pending note.
- Excel-specific output not independently inspected in this reconciliation. Physical acceptance and independent signoff remain OPEN. Direct public browser fetch unavailable in this session; public CI evidence is not a physical-device test.
- Maintenance advisory: CI warns of deprecated Node.js 20 action runtimes; plan compatible action upgrades separately.

## XLSX independent acceptance — 2026-12-09
Deployment #131, Pages #41 and regression #82 PASS for 0e87546. Generated synthetic master XLSX (18,058 bytes) using actual reports.js; independent ZIP local-header inspection confirmed five sheets, QA-XLSX-001, numeric quantity 3 and literal =1+1 inline string. Added fixture generator at 0151b586 and openpyxl reader CI at 39a9dcd9; independent library result pending. No production writes or paid service used. Physical worksheet available in FINAL-PHYSICAL-ACCEPTANCE.md; physical scans and independent signoff remain OPEN. Direct web fetch failed; public CI evidence remains available.

## Independent reader PASS and mobile field tool — 2026-12-09
Openpyxl independent reader PASS at 21:43:35 UTC: https://github.com/Mustaki36/copan-itech-monitor/actions/runs/48412336024/job/148691025150 . Five sheets, numeric quantity, literal formula text and frozen pane verified. Desktop Excel manual check remains separate. Pages acceptance #44 PASS; deployment #134 not yet confirmed at observation. Mobile physical QA tool added in 47bc2620: physical-qa.html, local-only 70-label checklist, required evidence, CSV/JSON export, no backend writes. Manual browser acceptance and deployment of tool pending. Physical scans, two-device checks and independent signoff OPEN.

## Mobile physical QA regression — 2026-12-09
Deployment #136, Pages #46 and regression #87 PASS for 7e109272. Direct asset-specific availability not yet verified by those runs. Code review identified unreadable local evidence overwrite risk; 6c5de9b2 blocks save and displays recovery warning. Browser test ea3c6675 covers 70 labels, 320px layout, required fields, persistence, next pending, out-of-service, CSV/JSON and corrupted storage preservation; wired into existing regression at ca559796. Public asset check added at 472b56a9. New CI and deployment pending. No production inventory writes or paid services. Physical inspections and independent approval OPEN.

## Operational handoff — 2026-12-09
Technical baseline a45922d089496a9c9c8de238f04ba96e35fffd60: deployment #141, public acceptance #51 and regression #92 all PASS. Browser log 21:47:22 UTC: PASS physical QA mobile, fields, persistence, progress, CSV/JSON and recovery guard (https://github.com/Mustaki36/copan-itech-monitor/actions/runs/48412980917/job/148693301677). Public log 21:47:30 UTC: PASS public physical QA recovery guard and public HTML/cache/inventory/Storage (https://github.com/Mustaki36/copan-itech-monitor/actions/runs/48412981066). Deployment https://github.com/Mustaki36/copan-itech-monitor/actions/runs/48412982004.
Field handoff: open https://mustaki36.github.io/copan-itech-monitor/physical-qa.html?v=2 on authorized phone. Scan each physical QR with native camera, paste URL, compare actual and displayed location, enter inspector/device aliases and evidence reference, save PASS/FAIL, export CSV and JSON before switching devices. Local storage only; no import or cross-device merge. Do not enter credentials or perform production stock writes. Use FINAL-PHYSICAL-ACCEPTANCE.md for two-device read-only checks and independent signoff. Desktop Excel manual check remains outstanding. Technical handoff ready; final operational acceptance OPEN. No defects observed in new automated criteria; no production writes or paid services used. Documentation-only follow-up deployment not yet verified.

## Candidato de trazabilidad de módulos · 10 de diciembre de 2026

[PR #10](https://github.com/Mustaki36/copan-itech-monitor/pull/10) y [Issue #11](https://github.com/Mustaki36/copan-itech-monitor/issues/11) contienen el SHA candidato, las ejecuciones y la disposición de publicación. La [regresión de referencia](https://github.com/Mustaki36/copan-itech-monitor/actions/runs/48562256454) pasó con el inventario simulado en la prueba de anulación. El candidato incorpora el libro real de inventario, concurrencia entre sesiones, recuperación desde respaldo, pruebas de la interfaz y verificación de las RPC mediante Supabase Auth y PostgREST en un entorno aislado.

Para operar una instalación se registra la serie física, el SP de origen, el PR y la fecha y hora reales en Puerto Rico. El sistema conserva el RIS de la intervención y permite identificar ciclos históricos cuando existen los datos verificables. Una anulación documental conserva el saldo. Una devolución física requiere motivo y referencia, registra la compensación y conserva el retiro original. Ambos tratamientos dejan trazabilidad en el historial y en el reporte.

La [guía de publicación y recuperación](MODULE-RELEASE.md) identifica el contrato compatible y el orden de habilitación. La aceptación operacional permanece abierta hasta incorporar las evidencias físicas y la firma especificadas arriba.

## AUD-001 a AUD-006 | v0.02.2-dev | 10 de diciembre de 2026

La orden del CEO autoriza la publicación técnica con la aceptación de planta diferida. El [PR #12](https://github.com/Mustaki36/copan-itech-monitor/pull/12) identifica el candidato y las pruebas. El [Issue #11](https://github.com/Mustaki36/copan-itech-monitor/issues/11) registra el SHA publicado, el dictamen y la comprobación de Pages.

| Alcance | Evidencia y comportamiento verificable |
| --- | --- |
| AUD-001 | El supervisor puede archivar y reactivar un PR. El servidor conserva su historial y rechaza nuevas intervenciones mientras está archivado. La baja individual de una prueba exige coincidencia con la copia autorizada, motivo y recibo. Un saldo de prueba se ajusta y archiva con movimientos trazables. Un reemplazo vinculado se anula documentalmente cuando procede. |
| AUD-002 | La asignación nominal se conserva en el servidor. Las pruebas distinguen supervisor, miembro lector y usuario ajeno. |
| AUD-003 | Se prueba el vínculo de un ciclo histórico con una serie existente, el reintento de la operación y la reinstalación de la misma unidad. Una segunda sesión comprueba la revisión y la identidad guardadas. |
| AUD-004 a AUD-006 | El formulario móvil mantiene el campo de hora dentro de la pantalla. Las tarjetas resumen el reemplazo y permiten consultar el detalle. La interfaz y los reportes comparten las etiquetas de PR, RIS, SP, serie, fechas y estado. |

### Respaldo aplicado al alcance intervenido

Antes de la intervención se creó el esquema privado `itech_backup_0022` con copias de solo acceso administrativo de las ocho tablas de datos afectadas y definiciones anteriores de funciones y triggers. Se reconstruyeron las ocho tablas en un PostgreSQL separado y se compararon sus huellas con el manifiesto. El respaldo comprende el workspace, sus registros individuales, los libros de inventario y el ciclo de módulos. En una recuperación se debe conciliar todo movimiento posterior a la captura. El procedimiento reproducible está en [release-0022-checkpoint.sql](../db/release-0022-checkpoint.sql). El respaldo integral del servicio y de Auth requiere evidencia independiente.

Continúan diferidos el escaneo físico de las 70 etiquetas y las tres ubicaciones fuera de servicio, la comprobación en dos dispositivos y cuentas autorizadas, la apertura en Excel de escritorio y la firma independiente.
