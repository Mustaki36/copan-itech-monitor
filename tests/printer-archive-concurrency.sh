#!/usr/bin/env bash
# PostgreSQL integration test against the existing disposable module_release_qa fixture.
set -euo pipefail
[[ ${PGDATABASE:-} == module_release_qa ]] || { echo 'Requires module_release_qa.' >&2; exit 2; }
case ${PGHOST:-} in localhost|127.0.0.1|::1|/*) ;; *) echo 'Requires local PostgreSQL.' >&2; exit 2;; esac
work=$(mktemp -d)
export ARCHIVE_QA_SIGNAL="$work/commit"
mkfifo "$ARCHIVE_QA_SIGNAL"
# Keep both pipe ends available even if the worker fails before signaling.
exec 9<>"$ARCHIVE_QA_SIGNAL"
trap 'echo done >&9; rm -rf -- "$work"' EXIT
pr="QA-ARCHIVE-RACE-$BASHPID"
reader="member-archive-$BASHPID"
writer="supervisor-archive-$BASHPID"
psql -Xq -v ON_ERROR_STOP=1 -v pr="$pr" <<'SQL'
set role authenticated;
set request.jwt.claim.sub='11111111-1111-4111-8111-111111111111';
update public.itech_workspace set dataset=jsonb_set(dataset,'{printer}',dataset->'printer'||
  jsonb_build_array(jsonb_build_object('machine',:'pr','ris','QA-RIS'))),revision=revision+1 where id='main';
SQL
PGAPPNAME="$writer" psql -Xq -v ON_ERROR_STOP=1 -v pr="$pr" > "$work/archive.log" <<'SQL' &
begin;
set local role authenticated;
set local request.jwt.claim.sub='11111111-1111-4111-8111-111111111111';
select public.itech_printer_archive(gen_random_uuid(),(p->>'recordId')::uuid,true,w.revision)
from public.itech_workspace w, lateral jsonb_array_elements(w.dataset->'printer') p
where w.id='main' and p->>'machine'=:'pr';
\! touch "$ARCHIVE_QA_SIGNAL.ready"; timeout 20 head -n 1 "$ARCHIVE_QA_SIGNAL" >/dev/null
commit;
SQL
archiver=$!
for _ in {1..200}; do [[ -f "$ARCHIVE_QA_SIGNAL.ready" ]] && break; sleep .05; done
[[ -f "$ARCHIVE_QA_SIGNAL.ready" ]]
PGAPPNAME="$reader" psql -Xq -v ON_ERROR_STOP=1 -v pr="$pr" > "$work/inspection.log" 2>&1 <<'SQL' &
set role authenticated;
set request.jwt.claim.sub='22222222-2222-4222-8222-222222222222';
update public.itech_workspace set dataset=jsonb_set(dataset,'{inspection}',dataset->'inspection'||
  jsonb_build_array(jsonb_build_object('equipment',:'pr','remaining','79','tech','QA'))),revision=revision+1 where id='main';
SQL
inspector=$!
for _ in {1..100}; do
  blocked=$(psql -XqAt -c "select exists(select from pg_stat_activity where application_name='$reader' and wait_event_type='Lock')")
  [[ $blocked == t ]] && break
  sleep .05
done
[[ $blocked == t ]]
echo commit >&9
wait "$archiver"
if wait "$inspector"; then echo 'Unexpected concurrent inspection success.' >&2; exit 1; fi
grep -Fq 'La intervención requiere un PR activo' "$work/inspection.log"
result=$(psql -XqAt -v ON_ERROR_STOP=1 -v pr="$pr" <<'SQL'
set role authenticated;
set request.jwt.claim.sub='22222222-2222-4222-8222-222222222222';
select exists(select from jsonb_array_elements(dataset->'printer') p where p->>'machine'=:'pr' and p->>'archived'='true')
  and not exists(select from jsonb_array_elements(dataset->'inspection') i where i->>'equipment'=:'pr')
from public.itech_workspace where id='main';
SQL
)
[[ $result == t ]]
echo 'PASS overlapping supervisor and member sessions: archive committed, inspection rejected, second account read the confirmed revision.'
