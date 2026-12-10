#!/usr/bin/env bash
set -euo pipefail

# Run after module-rpc-db.sql in the disposable PostgreSQL instance.
[[ "${PGDATABASE:-}" = module_release_qa ]]
[[ "${PGHOST:-}" = localhost || "${PGHOST:-}" = 127.0.0.1 ]]
tmp=$(mktemp -d)
first=''
second=''
cleanup() {
  touch "$tmp/release"
  if [[ -n $first ]]; then wait "$first" || :; fi
  if [[ -n $second ]]; then wait "$second" || :; fi
  rm -rf "$tmp"
}
trap cleanup EXIT
db=(psql -X -qAt -v ON_ERROR_STOP=1)
cycle=$("${db[@]}" -c "select result->>'replacementId' from itech_private.inventory_operations_v053 where operation_id='44444444-4444-4444-8444-444444444444'")
[[ $cycle =~ ^[0-9a-f-]{36}$ ]]
claim="set local role authenticated; select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);"
cancel="select public.itech_module_cancel('$cycle','55555555-5555-4555-8555-555555555555','physical_return','QA return','QA-RECEIPT-1')->>'duplicate';"
# Hold session A's transaction open until PostgreSQL confirms that B is waiting for the same state.
PGAPPNAME=module_qa_first "${db[@]}" >"$tmp/first" <<SQL &
begin;
$claim
$cancel
\! touch '$tmp/ready'
\! while [ ! -f '$tmp/release' ]; do sleep 0.05; done
commit;
SQL
first=$!
for ((i=0;i<200;i++)); do
  [[ -f "$tmp/ready" ]] && break
  kill -0 "$first" 2>/dev/null || break
  sleep 0.05
done
test -f "$tmp/ready"
PGAPPNAME=module_qa_second "${db[@]}" -c "begin; $claim $cancel commit;" >"$tmp/second" &
second=$!
waiting=0
for ((i=0;i<100;i++)); do
  waiting=$("${db[@]}" -c "select count(*) from pg_stat_activity where application_name='module_qa_second' and wait_event_type='Lock'")
  [[ $waiting = 1 ]] && break
  kill -0 "$second" 2>/dev/null || break
  sleep 0.05
done
test "$waiting" = 1
touch "$tmp/release"
wait "$first"; first=''
wait "$second"; second=''
grep -Fxq false "$tmp/first"
grep -Fxq true "$tmp/second"

# A third connection checks the committed projection, durable quantities and append-only audit.
"${db[@]}" <<'SQL'
set role authenticated;
select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',false);
do $$ declare r jsonb; begin
  select x into strict r from jsonb_array_elements(public.itech_module_state()->'cycles') x
    where x#>>'{cancellation,operationId}'='55555555-5555-4555-8555-555555555555';
  if r->>'status' is distinct from 'voided' or r#>>'{cancellation,kind}' is distinct from 'physical_return'
     or r#>>'{cancellation,reference}' is distinct from 'QA-RECEIPT-1' then raise exception 'Invalid durable cancellation: %',r; end if;
end $$;
reset role;
do $$ begin
  if (select count(*) from itech_private.inventory_operations_v053 where reverse_of='44444444-4444-4444-8444-444444444444')<>1
     or (select sum(delta) from itech_private.inventory_movements_v053 where operation_id='55555555-5555-4555-8555-555555555555') is distinct from 1::numeric
     or (select count(*) from itech_private.inventory_movements_v053)<>6 then raise exception 'Return was not posted exactly once'; end if;
  if (select dataset#>>'{inventory,0,quantity}' from public.itech_workspace where id='main') is distinct from '3'
     or (select payload->>'quantity' from itech_private.workspace_records where kind='inventory' and not retired) is distinct from '3'
     or (select count(*) from itech_private.workspace_records where kind='replacement' and not retired)<>5 then raise exception 'Lost stock or historical records'; end if;
  if exists(select from itech_private.module_installation_candidate where ended_at is null) then raise exception 'Cancelled or ended cycle remained active'; end if;
end $$;
SQL
echo 'PASS concurrent physical return and retry from separate sessions, single movement, persisted projection and retained audit'
