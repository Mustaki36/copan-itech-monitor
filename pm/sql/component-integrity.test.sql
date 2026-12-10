begin;
create schema capa006;
create table capa006.stock(part text);
create table capa006.components(sp text not null);
insert into capa006.stock values ('SP-001');
create role capa006_planner nologin;
grant usage on schema capa006 to capa006_planner;
grant select on capa006.stock to capa006_planner;
grant insert on capa006.components to capa006_planner;
alter table capa006.components enable row level security;
create policy planner_insert on capa006.components for insert to capa006_planner with check(true);
create policy pm_component_catalog_guard on capa006.components as restrictive for insert to capa006_planner with check (
  length(trim(sp)) > 0 and exists(select 1 from capa006.stock s where s.part=components.sp)
);
set local role capa006_planner;
insert into capa006.components values ('SP-001');
do $$ begin
begin insert into capa006.components values ('SP-999'); raise exception 'invalid SP accepted'; exception when insufficient_privilege then null; end;
begin insert into capa006.components values (''); raise exception 'empty SP accepted'; exception when insufficient_privilege then null; end;
end $$;
reset role;
rollback;
