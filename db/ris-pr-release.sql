-- Run once with psql as migration owner. The Supabase API receives the same
-- SQL bodies in this order as a single versioned migration.
\set ON_ERROR_STOP on
begin;
\ir ris-pr-release-checkpoint.sql
\ir ris-pr-catalog.sql
\ir ris-pr-event-guard.sql
\ir ris-pr-pm-history.sql
\ir ris-pr-pm-report.sql
commit;
