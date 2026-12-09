create function pm_internal.technician_directory() returns table(user_id uuid,display_name text) language plpgsql security definer set search_path='' as $$ begin if not pm_internal.has_role('supervisor') then raise exception 'Unauthorized' using errcode='42501';end if;return query select m.user_id,i.display_name from public.pm_members m join public.itech_members i on i.user_id=m.user_id where m.active and i.active and m.role='technician' order by i.display_name;end $$;
revoke all on function pm_internal.technician_directory() from public,anon;
grant execute on function pm_internal.technician_directory() to authenticated;
create function public.pm_technician_directory() returns table(user_id uuid,display_name text) language sql security invoker set search_path='' as $$ select * from pm_internal.technician_directory() $$;
revoke all on function public.pm_technician_directory() from public,anon;
grant execute on function public.pm_technician_directory() to authenticated;