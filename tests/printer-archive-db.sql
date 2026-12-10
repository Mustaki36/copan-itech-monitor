\set ON_ERROR_STOP on
-- Disposable module_release_qa fixture. Migration stays installed, example rows roll back.
\ir ../db/printer-archive.sql
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
do $$ declare
  w public.itech_workspace%rowtype; printer uuid; operation uuid:=gen_random_uuid(); confirmed jsonb; payload jsonb;
  saved_inspections jsonb; saved_replacements jsonb; expected bigint;
begin
  update public.itech_workspace set dataset=jsonb_set(dataset,'{printer}',
    dataset->'printer'||jsonb_build_array(jsonb_build_object('machine','ARCHIVE-QA','ris','RIS-QA'))),revision=revision+1 where id='main';
  select * into strict w from public.itech_workspace where id='main';
  select (p->>'recordId')::uuid into strict printer from jsonb_array_elements(w.dataset->'printer') p where p->>'machine'='ARCHIVE-QA';
  saved_inspections:=w.dataset->'inspection'; saved_replacements:=w.dataset->'replacement'; expected:=w.revision;

  perform set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',true);
  begin
    perform public.itech_printer_archive(operation,printer,true,expected);
    raise exception 'Ordinary member archived equipment' using errcode='XX000';
  exception when insufficient_privilege then null; end;
  perform set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
  begin
    update public.itech_workspace set dataset=jsonb_set(dataset,array['printer',(jsonb_array_length(dataset->'printer')-1)::text,'archived'],'true'),revision=revision+1 where id='main';
    raise exception 'Direct workspace write changed archive state' using errcode='XX000';
  exception when insufficient_privilege then null; end;

  confirmed:=public.itech_printer_archive(operation,printer,true,expected);
  if confirmed->>'printerId'<>printer::text or confirmed->>'archived'<>'true'
    or (confirmed->>'revision')::bigint<>expected+1
    or confirmed is distinct from public.itech_printer_archive(operation,printer,true,expected)
    then raise exception 'Incorrect confirmed/replayed archive'; end if;
  begin
    perform public.itech_printer_archive(gen_random_uuid(),printer,false,expected);
    raise exception 'Stale revision changed archive state' using errcode='XX000';
  exception when serialization_failure then null; end;

  select * into strict w from public.itech_workspace where id='main';
  if w.dataset->'inspection' is distinct from saved_inspections or w.dataset->'replacement' is distinct from saved_replacements
    or not exists(select from jsonb_array_elements(w.dataset->'printer') p where p->>'recordId'=printer::text and p->'archived'='true'::jsonb)
    then raise exception 'Archive changed history or did not persist'; end if;
  payload:=jsonb_build_object('equipment','ARCHIVE-QA','remaining','75','tech','QA');
  begin
    update public.itech_workspace set dataset=jsonb_set(dataset,'{inspection}',dataset->'inspection'||jsonb_build_array(payload)),revision=revision+1 where id='main';
    raise exception 'Archived equipment accepted an inspection' using errcode='XX000';
  exception when check_violation then
    if sqlerrm<>'La intervención requiere un PR activo' then raise; end if;
  end;
  begin
    perform public.itech_module_replace(gen_random_uuid(),jsonb_build_object('action','replacement','reason','QA',
      'recordId',w.dataset#>>'{inventory,0,recordId}',
      'replacement',jsonb_build_object('equipment','ARCHIVE-QA','old','QA','new','QA','tech','QA','installedOn','2025-01-01')),'ARCHIVE-SERIAL','2025-01-01 12:00-04',null);
    raise exception 'Archived equipment accepted an inventory intervention' using errcode='XX000';
  exception when check_violation then
    if sqlerrm<>'La intervención requiere un PR activo' then raise; end if;
  end;
  if (select revision from public.itech_workspace where id='main')<>w.revision then raise exception 'Rejected operation affected revision'; end if;
  perform public.itech_printer_archive(gen_random_uuid(),printer,false,w.revision);
  update public.itech_workspace set dataset=jsonb_set(dataset,'{inspection}',dataset->'inspection'||jsonb_build_array(payload)),revision=revision+1 where id='main';
  -- Historical equipment IDs cannot be renamed even while the PR is active.
  begin
    update public.itech_workspace set dataset=jsonb_set(dataset,array['printer',(jsonb_array_length(dataset->'printer')-1)::text,'machine'],'"QA-RENAMED"'),revision=revision+1 where id='main';
    raise exception 'Renamed PR with inspection history' using errcode='XX000';
  exception when check_violation then
    if sqlerrm<>'El identificador de un PR archivado o con historial se conserva' then raise; end if;
  end;
end $$;
-- A fully identified, valid reading must still be rejected on an archived PR.
do $$ declare w public.itech_workspace%rowtype; installed jsonb; pr uuid; reading jsonb;
begin
  update public.itech_workspace set dataset=jsonb_set(dataset,'{printer}',dataset->'printer'||'[{"machine":"ARCHIVE-UNIT","ris":"RIS-UNIT"}]'::jsonb),revision=revision+1 where id='main';
  select * into strict w from public.itech_workspace where id='main';
  select (p->>'recordId')::uuid into strict pr from jsonb_array_elements(w.dataset->'printer') p where p->>'machine'='ARCHIVE-UNIT';
  installed:=public.itech_module_replace(gen_random_uuid(),jsonb_build_object('action','replacement','reason','QA archive',
    'recordId',w.dataset#>>'{inventory,0,recordId}',
    'replacement',jsonb_build_object('equipment','ARCHIVE-UNIT','old','QA','new','QA','tech','QA','installedOn','2025-01-01')),
    'ARCHIVE-UNIT-SN','2025-01-01 12:00-04',null);
  perform public.itech_printer_archive(gen_random_uuid(),pr,true,(installed->>'revision')::bigint);
  reading:=jsonb_build_object('equipment','ARCHIVE-UNIT','risAtEvent','RIS-UNIT','remaining','75','moduleCycleId',installed->>'replacementId',
                             'moduleId',installed->>'moduleId','moduleSerial','ARCHIVE-UNIT-SN','date',clock_timestamp(),'tech','QA');
  begin
    update public.itech_workspace set dataset=jsonb_set(dataset,'{inspection}',dataset->'inspection'||jsonb_build_array(reading)),revision=revision+1 where id='main';
    raise exception 'Archived PR accepted a fully identified reading' using errcode='XX000';
  exception when check_violation then
    if sqlerrm<>'La intervención requiere un PR activo' then raise; end if;
  end;
end $$;
reset role;
do $$ begin
  if (select count(*) from itech_private.printer_archive_events e join public.itech_workspace w on w.id='main'
      where exists (select from jsonb_array_elements(w.dataset->'printer') p where p->>'machine'='ARCHIVE-QA' and p->>'recordId'=e.printer_id::text))<>2
    or has_function_privilege('anon','public.itech_printer_archive(uuid,uuid,boolean,bigint)','execute')
    or has_table_privilege('authenticated','itech_private.printer_archive_events','insert')
  then raise exception 'Archive audit or grants failed'; end if;
end $$;
rollback;
\echo PASS supervisor archive, member restrictions, audit, idempotency, history, stale revision, blocked inspection and atomic stock replacement, reactivation
