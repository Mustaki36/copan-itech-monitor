# Independent acceptance — PM v0.02
Review by a person or separate authorized reviewer not responsible for implementation. Status NO-GO. Review exact candidate SHA and CI logs; do not sign on aggregate green alone.
- Reproduce 14 native exports, empty XLSX regression (CI 48425055099 failed rowCount>=2; fix 1e70b6d1), verify content and RLS, RIS totals and period.
- Inspect synthetic report artifacts visually in PDF viewer and desktop Excel; compare logo-000.png and approved corporate template; verify pagination, no clipping, headers, leading zeros.
- Review offline reconciliation with complete metadata snapshot and uploads stopped; verify missing, orphan, mismatch, no deletion.
- Verify authenticated PDF on actual iPhone Safari, page reference, logout and cross-plant denial. Chromium viewport is not physical acceptance.
- Record reviewer, date, SHA, evidence links, deviations, PASS/FAIL per item. No production changes or real documents. CEO release authorization separate.
