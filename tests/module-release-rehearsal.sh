#!/usr/bin/env bash
# Restore the disposable, populated module regression database to a second database.
set -euo pipefail

if [[ ${PGDATABASE:-} != module_release_qa ]]; then
  echo "Use the synthetic module_release_qa database populated by the regression." >&2
  exit 2
fi
case ${PGHOST:-} in
  localhost|127.0.0.1|::1|/*) ;;
  *) echo "The restore rehearsal requires a local PostgreSQL service." >&2; exit 2 ;;
esac

umask 077
workdir=$(mktemp -d)
restored_db="module_restore_qa_${BASHPID}_${RANDOM}"
created=false
cleanup() {
  if [[ $created == true ]]; then dropdb --maintenance-db=postgres "$restored_db"; fi
  rm -rf -- "$workdir"
}
trap cleanup EXIT

manifest() {
  psql -X -qAt -v ON_ERROR_STOP=1 -d "$1" <<'SQL'
set timezone to 'UTC';
set search_path to pg_catalog;
-- The fixture must include actual stock movements, physical identity and cancellation.
do $$
begin
  if not exists (select 1 from itech_private.inventory_movements_v053)
    or not exists (select 1 from itech_private.module_installation_candidate)
    or not exists (select 1 from itech_private.replacement_cancellation_candidate)
    then raise exception 'Synthetic lifecycle or movement evidence missing'; end if;
end $$;

select format(
  'select %L, count(*), md5(coalesce(string_agg(md5(to_jsonb(t)::text), '''' order by md5(to_jsonb(t)::text) collate "C"), '''')) from %I.%I t',
  schemaname || '.' || tablename, schemaname, tablename)
from pg_tables
where schemaname in ('public','itech_private','auth')
order by schemaname, tablename
\gexec

-- Match effective API permissions and executable definitions after restore.
select n.nspname, p.oid::regprocedure, md5(pg_get_functiondef(p.oid)),
       has_function_privilege('anon',p.oid,'EXECUTE'),
       has_function_privilege('authenticated',p.oid,'EXECUTE')
from pg_proc p join pg_namespace n on n.oid=p.pronamespace
where n.nspname in ('public','itech_private','auth') and p.prokind='f'
order by 1, p.oid::regprocedure::text;

select n.nspname, c.relname, c.relrowsecurity,
       has_table_privilege('authenticated',c.oid,'UPDATE'),
       has_table_privilege('anon',c.oid,'SELECT')
from pg_class c join pg_namespace n on n.oid=c.relnamespace
where n.nspname in ('public','itech_private','auth') and c.relkind='r'
order by 1,2;

select schemaname, tablename, policyname, permissive, roles, cmd, qual, with_check
from pg_policies where schemaname in ('public','itech_private','auth') order by 1,2,3;

select n.nspname, c.relname, tgname, pg_get_triggerdef(t.oid), tgenabled
from pg_trigger t join pg_class c on t.tgrelid=c.oid join pg_namespace n on n.oid=c.relnamespace
where not tgisinternal and n.nspname in ('public','itech_private','auth') order by 1,2,3;

select schemaname, tablename, indexname, indexdef
from pg_indexes where schemaname in ('public','itech_private','auth') order by 1,2,3;

select n.nspname, c.relname, k.conname, pg_get_constraintdef(k.oid), k.convalidated
from pg_constraint k join pg_class c on c.oid=k.conrelid join pg_namespace n on n.oid=c.relnamespace
where n.nspname in ('public','itech_private','auth') order by 1,2,3;

select schemaname, sequencename, last_value
from pg_sequences where schemaname in ('public','itech_private','auth') order by 1,2;
select pubname, schemaname, tablename
from pg_publication_tables where schemaname in ('public','itech_private','auth') order by 1,2,3;
SQL
}
manifest "$PGDATABASE" > "$workdir/source"
pg_dump --format=custom --file="$workdir/module.dump" --dbname="$PGDATABASE"
createdb --maintenance-db=postgres --template=template0 "$restored_db"
created=true
pg_restore --dbname="$restored_db" --single-transaction --exit-on-error "$workdir/module.dump"
manifest "$restored_db" > "$workdir/restored"
cmp "$workdir/source" "$workdir/restored"
echo 'PASS PostgreSQL dump and isolated restore: synthetic data, inventory ledger, modules, cancellations, RPC grants, RLS, triggers and indexes match.'
