#!/usr/bin/env bash
# Rehearse both permitted and refused recovery paths against the isolated fixture.
set -euo pipefail
[[ ${PGDATABASE:-} == module_release_qa ]]
case "${PGHOST:-}" in localhost|127.0.0.1|::1) ;; *) exit 2 ;; esac
fixture=$PGDATABASE
copy="ris_pr_recovery_${BASHPID}_${RANDOM}"
supplied=$(mktemp -d)
created=false
cleanup() {
  if [[ $created == true ]]; then dropdb --maintenance-db=postgres "$copy"; fi
  rm -rf -- "$supplied"
}
trap cleanup EXIT
createdb --maintenance-db=postgres --template="$fixture" "$copy"
created=true
export PGDATABASE=$copy
sql=(psql -XqAt -v ON_ERROR_STOP=1)
before=$("${sql[@]}" -c "select md5(to_jsonb(w)::text) from public.itech_workspace w where id='main'")
# Disconnect on a deliberate failure after all three migrations and before COMMIT.
if {
  echo 'begin;'
  cat db/ris-pr-release-checkpoint.sql db/ris-pr-catalog.sql db/ris-pr-event-guard.sql
  echo "do \$\$ begin raise exception 'QA rollback barrier'; end \$\$;"
  echo 'commit;'
} | "${sql[@]}" > "$supplied/interrupted" 2>&1; then
  echo 'Failure injection did not interrupt migration.' >&2; exit 1
fi
grep -Fq 'QA rollback barrier' "$supplied/interrupted"
[[ $("${sql[@]}" -c "select to_regnamespace('itech_backup_0023') is null and to_regclass('itech_private.pr_assignments') is null") == t ]]
"${sql[@]}" -f db/ris-pr-release.sql
"${sql[@]}" -f db/ris-pr-release-rollback.sql
[[ $("${sql[@]}" -c "select to_regprocedure('public.itech_catalog_state()') is null and to_regclass('itech_private.pr_assignments') is null and to_regclass('itech_backup_0023.pr_assignments') is not null and not exists(select from information_schema.columns where table_schema='itech_private' and table_name='module_replacement_request' and column_name='installed_at')") == t ]]
[[ $("${sql[@]}" -c "select md5(to_jsonb(w)::text) from public.itech_workspace w where id='main'") == "$before" ]]
# Preserve the recovered checkpoint before a second release into this fixture.
"${sql[@]}" -c 'alter schema itech_backup_0023 rename to itech_backup_0023_before_retry'
"${sql[@]}" -f db/ris-pr-release.sql
"${sql[@]}" <<'SQL' >/dev/null
set role authenticated;
set request.jwt.claim.sub='11111111-1111-4111-8111-111111111111';
select public.itech_catalog_apply(gen_random_uuid(),revision,'{"action":"ris_create","code":"934567","label":"QA recovery"}')
from public.itech_workspace where id='main';
SQL
if "${sql[@]}" -f db/ris-pr-release-rollback.sql > "$supplied/refused" 2>&1; then
  echo 'Recovery accepted a catalog already in use.' >&2; exit 1
fi
grep -Fq 'Actividad posterior' "$supplied/refused"
[[ $("${sql[@]}" -c "select exists(select from itech_private.ris_catalog where code='934567') and (select count(*) from itech_private.catalog_operations)=1") == t ]]
echo 'PASS atomic failure, guarded rollback before first use, preserved workspace/DDL/privileges, retained checkpoint, safe redeployment and refusal after activity'
