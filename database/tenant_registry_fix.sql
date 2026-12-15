-- Targeted install/repair for the tenant registry. Requires the base schema and role policies.
begin;
create table if not exists public.tenant_property_links (
 property_id uuid not null references public.properties(id) on delete cascade,
 tenant_id uuid not null references public.tenants(id) on delete cascade,
 primary key(property_id,tenant_id)
);
alter table public.tenant_property_links enable row level security;
create index if not exists tenant_property_links_tenant_idx on public.tenant_property_links(tenant_id,property_id);
revoke all on public.tenant_property_links from public,anon,authenticated;
insert into public.tenant_property_links(property_id,tenant_id)
 select distinct r.property_id,ct.tenant_id from public.contract_tenants ct
 join public.contracts c on c.id=ct.contract_id join public.rooms r on r.id=c.room_id
 on conflict do nothing;
-- Unambiguous legacy profiles can be assigned automatically; others are kept unassigned.
insert into public.tenant_property_links(property_id,tenant_id)
 select p.id,t.id from public.tenants t join public.property_members m on m.user_id=t.owner_id and m.role='owner'
 join public.properties p on p.id=m.property_id and p.deleted_at is null
 where not exists(select 1 from public.tenant_property_links l where l.tenant_id=t.id)
 and (select count(*) from public.property_members mm join public.properties pp on pp.id=mm.property_id
   where mm.user_id=t.owner_id and mm.role='owner' and pp.deleted_at is null)=1
 on conflict do nothing;

create or replace function public.management_tenants(p_property_id uuid,p_offset integer default 0,p_limit integer default 300,p_unassigned boolean default false)
returns setof public.tenants language plpgsql stable security definer set search_path=public,pg_temp as $$
begin
 if not public.is_property_member(p_property_id) or not exists(select 1 from public.properties where id=p_property_id and deleted_at is null) then
   raise exception 'Bạn không có quyền xem nhà trọ này.' using errcode='42501';
 end if;
 if p_offset<0 or p_limit not between 1 and 300 then raise exception 'Trang không hợp lệ.'; end if;
 return query select t.* from tenants t where t.deleted_at is null and (
  (not p_unassigned and exists(select 1 from tenant_property_links l where l.tenant_id=t.id and l.property_id=p_property_id))
  or (p_unassigned and t.owner_id=auth.uid() and not exists(select 1 from tenant_property_links l where l.tenant_id=t.id)))
 order by t.full_name,t.id offset p_offset limit p_limit;
end $$;

create or replace function public.management_create_tenant(p_property_id uuid,p_full_name text,p_phone text default null,
 p_id_last4 text default null,p_hometown text default null,p_note text default null)
returns public.tenants language plpgsql security definer set search_path=public,pg_temp as $$
declare t public.tenants;
begin
 if not public.is_property_manager_or_owner(p_property_id) or not exists(select 1 from public.properties where id=p_property_id and deleted_at is null) then
   raise exception 'Bạn không có quyền thêm người thuê vào nhà trọ này.' using errcode='42501';
 end if;
 if nullif(trim(p_full_name),'') is null then raise exception 'Vui lòng nhập họ tên người thuê.'; end if;
 if p_id_last4 is not null and p_id_last4 !~ '^[0-9]{4}$' then
   raise exception 'Chỉ nhập đúng 4 số cuối CCCD hoặc để trống.';
 end if;
 insert into tenants(owner_id,full_name,phone,id_number_last4,hometown,note)
 values(auth.uid(),trim(p_full_name),p_phone,p_id_last4,p_hometown,p_note) returning * into t;
 insert into tenant_property_links(property_id,tenant_id) values(p_property_id,t.id);
 return t;
end $$;

create or replace function public.management_assign_tenant(p_property_id uuid,p_tenant_id uuid)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if not public.is_property_manager_or_owner(p_property_id) or not exists(select 1 from public.properties where id=p_property_id and deleted_at is null) then
   raise exception 'Bạn không có quyền gán người thuê vào nhà trọ này.' using errcode='42501';
 end if;
 perform 1 from tenants where id=p_tenant_id and owner_id=auth.uid() and deleted_at is null for update;
 if not found then raise exception 'Không tìm thấy hồ sơ do bạn tạo.'; end if;
 if exists(select 1 from tenant_property_links where tenant_id=p_tenant_id and property_id=p_property_id) then return; end if;
 if exists(select 1 from tenant_property_links where tenant_id=p_tenant_id) then raise exception 'Hồ sơ đã được gán nhà. Hãy tải lại.'; end if;
 insert into tenant_property_links(property_id,tenant_id) values(p_property_id,p_tenant_id);
end $$;

-- Keep the registry in sync for existing creation/import paths.
create or replace function public.management_link_contract_tenant() returns trigger
language plpgsql security definer set search_path=public,pg_temp as $$
begin
 insert into tenant_property_links(property_id,tenant_id)
 select r.property_id,new.tenant_id from contracts c join rooms r on r.id=c.room_id where c.id=new.contract_id
 on conflict do nothing;
 return new;
end $$;
drop trigger if exists management_link_tenant on public.contract_tenants;
create trigger management_link_tenant after insert or update on public.contract_tenants
for each row execute function public.management_link_contract_tenant();

-- Linked managers can see/update newly created profiles before a contract exists.
create or replace function public.management_tenant_member(p_tenant_id uuid,p_write boolean default false)
returns boolean language sql stable security definer set search_path=public,pg_temp as $$
 select exists(select 1 from tenant_property_links l where l.tenant_id=p_tenant_id
 and case when p_write then is_property_manager_or_owner(l.property_id) else is_property_member(l.property_id) end)
$$;
drop policy if exists tenants_linked_select on public.tenants;
create policy tenants_linked_select on public.tenants for select to authenticated using(public.management_tenant_member(id));
drop policy if exists tenants_linked_update on public.tenants;
create policy tenants_linked_update on public.tenants for update to authenticated
 using(public.management_tenant_member(id,true)) with check(public.management_tenant_member(id,true));

revoke all on function public.management_link_contract_tenant() from public,anon,authenticated;
revoke all on function public.management_tenants(uuid,integer,integer,boolean),
 public.management_create_tenant(uuid,text,text,text,text,text),
 public.management_assign_tenant(uuid,uuid),public.management_tenant_member(uuid,boolean) from public,anon;
grant execute on function public.management_tenants(uuid,integer,integer,boolean),
 public.management_create_tenant(uuid,text,text,text,text,text),
 public.management_assign_tenant(uuid,uuid),public.management_tenant_member(uuid,boolean) to authenticated;
notify pgrst,'reload schema';
commit;
