# SOP · Storage acceptance

Baseline: 5f302043c5316c08e9d97763e389b336dda622ed. CI run 48366343473 passed PostgreSQL, JavaScript and 70 independent QR decodes. Supabase migration registered 70 locations, three OOS, with RLS enabled and anonymous mutation denied.

## Acceptance gates
1. Verify public deployment and asset versions.
2. Sign in with two authorized test accounts; confirm directory updates within polling interval plus network latency.
3. Verify physical location before marking active; do not infer availability from the photograph.
4. Test UUID selection, module/drawer match, rejected OOS association, and unchanged stock balances and history using isolated fixtures.
5. Export filtered PDF and XLSX; compare rows to confirmed inventory revision.
6. Print QR, scan with a phone, authenticate and verify exact location. Test sign-out and account switching.
7. Record evidence, failures and corrective commits. Never mark browser acceptance passed from static CI alone.

Public deployment and authenticated device acceptance remain unverified. No new paid resources authorized.
