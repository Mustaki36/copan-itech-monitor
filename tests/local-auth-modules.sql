\set ON_ERROR_STOP on
-- Loaded only into the temporary Supabase stack started by local-auth.yml.
-- Match the inventory implementation used by the existing web application.
begin;
\ir ../db/category-management.sql
\ir ../db/storage-locations.sql
\ir ../db/storage-inventory-integration.sql
commit;
\ir ../db/module-lifecycle-candidate.sql
\ir ../db/module-cancellation-rpc-candidate.sql
\ir ../db/module-identity-rpc-candidate.sql
\ir ../db/module-rpc.sql
insert into itech_private.lifecycle_supervisor_candidate(user_id)
select id from auth.users where email = 'qa0@example.test';
notify pgrst, 'reload schema';
