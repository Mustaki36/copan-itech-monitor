# IBL-PROP-PM-001 — PM Management v0.02
CEO approval 2026-12-09. Baseline 2b4085741e0ed2914d391ef2fa08cfeb1c1d5392. Development branch only; no production deployment or database changes without separate approval.
## Preliminary multidisciplinary review (assistant perspectives, not independent signoffs)
Operations: coordinate production windows, shifts and LOTO under approved SOPs.
Product: asset registry, approved plan revisions, calendar, work orders and history first.
Technology: additive schema, isolated fixtures, stable IDs, idempotent scheduling, UTC storage and AST display.
Quality: immutable completion evidence, original due date, approval and deviation traceability; no regulatory compliance claim.
Security: server-side role enforcement, RLS, least privilege, no credentials in logs.
UX: mobile checklist, accessible labels, offline status explicit, no false sync success.
Inventory: reserve separately from consumption, atomic authorized movements, no negative stock.
Reliability: defined KPI denominators, missing data explicit; no invented predictions.
Documentation: approved SOP references, version control, training and handoff.
Finance: no paid services, verify existing quotas before enabling jobs.
Commercial: separate COPAN data and IP; no external distribution without authorization.
Support: recovery, backups, rollback and incident escalation.
## Release gates
G1 asset hierarchy and duplicate prevention; G2 plan revisions and scheduling with calendar/runtime/cycle triggers; G3 work order state transitions, evidence and approval; G4 inventory integration in isolated database; G5 reporting and accessibility; G6 independent review and operational authorization.
MVP: asset registry, calendar PM, work orders, role enforcement, audit history. Later: runtime/cycle/condition triggers, inventory reservation, analytics, passdown, predictive suggestions.
No production writes, no main merge, no deployment. Formal departmental reviews and actual SOP mapping pending.
