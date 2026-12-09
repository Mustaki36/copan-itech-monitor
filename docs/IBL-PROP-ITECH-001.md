# IBL-PROP-ITECH-001 — V0.6.0
Approved by CEO on 2026-12-09.
Production baseline: v0.5.4, commit 2b7a358ec7cbe968d2e88283afd30c8d061d25f2. Preserve main and production data.

## Acceptance gates
- [ ] Authentication, registration, reset and logout in isolated test environment.
- [ ] Two authorized users: realtime, concurrent writes, offline recovery and duplicate operation replay.
- [ ] Universal stock: categories, descriptions, custom locations, receive, withdraw, transfer, adjustment, reversal and archive.
- [ ] Reject negative balances and unauthorized writes.
- [ ] PDF and XLSX reconciliation against confirmed revision.
- [ ] Mobile and desktop usability.
- [ ] Backup and restore rehearsal, SOP updates and independent quality approval.

## Scope after stabilization
Dashboard, manufacturers, photos, minimum stock, QR/barcode, equipment relationships, reporting filters.

## Evidence and release policy
No production test movements. No production schema changes during development without reviewed migration. Record test results and blockers; merge only after gates pass. Paid services require authorization.
