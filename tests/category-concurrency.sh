#!/usr/bin/env bash
set -euo pipefail
# Only run against the disposable CI service.
export PGHOST=localhost PGUSER=postgres PGDATABASE=postgres
psql -v ON_ERROR_STOP=1 -f <(sed 's/^rollback;$/commit;/' tests/category-db.sql | sed 's@^\\ir ../db/@\\i db/@')
psql -v ON_ERROR_STOP=1 -c "insert into public.itech_members values('33333333-3333-4333-8333-333333333333','Second','member',true)"
id=$(psql -Atc "select id from public.itech_categories where name='Mechanical'")
ver=$(psql -Atc "select updated_at from public.itech_categories where id='$id'")
psql -v ON_ERROR_STOP=1 -c "begin; set local role authenticated; select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true); select public.itech_category_mutate('$id','$ver','edit','{\"name\":\"Mechanical A\"}'); select pg_sleep(2); commit;" > /tmp/category-a.log &
a=$!
sleep 0.5
set +e
psql -v ON_ERROR_STOP=1 -c "begin; set local role authenticated; select set_config('request.jwt.claim.sub','33333333-3333-4333-8333-333333333333',true); select public.itech_category_mutate('$id','$ver','edit','{\"name\":\"Mechanical B\"}'); commit;" > /tmp/category-b.log 2>&1
rc=$?
set -e
wait "$a"
test "$rc" -ne 0
grep -F 'La categoría cambió' /tmp/category-b.log
test "$(psql -Atc "select name from public.itech_categories where id='$id'")" = 'Mechanical A'
echo 'PASS independent session stale write rejection'
