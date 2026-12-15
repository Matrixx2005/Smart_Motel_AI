-- Run after release_finance.sql. Does not change tenant login accounts.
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
returns setof public.tenants language plpgsql stable security definer set search_path=public as $$
begin
 if not coalesce(is_property_member(p_property_id),false) then raise exception 'Không có quyền xem nhà trọ này.'; end if;
 if p_offset<0 or p_limit not between 1 and 300 then raise exception 'Trang không hợp lệ.'; end if;
 return query select t.* from tenants t where t.deleted_at is null and (
  (not p_unassigned and exists(select 1 from tenant_property_links l where l.tenant_id=t.id and l.property_id=p_property_id))
  or (p_unassigned and t.owner_id=auth.uid() and not exists(select 1 from tenant_property_links l where l.tenant_id=t.id)))
 order by t.full_name,t.id offset p_offset limit p_limit;
end $$;

create or replace function public.management_create_tenant(p_property_id uuid,p_full_name text,p_phone text default null,
 p_id_last4 text default null,p_hometown text default null,p_note text default null)
returns public.tenants language plpgsql security definer set search_path=public as $$
declare t public.tenants;
begin
 if not coalesce(is_property_manager_or_owner(p_property_id),false) then raise exception 'Không có quyền thêm người thuê.'; end if;
 if length(trim(coalesce(p_full_name,'')))=0 then raise exception 'Nhập họ tên người thuê.'; end if;
 insert into tenants(owner_id,full_name,phone,id_number_last4,hometown,note)
 values(auth.uid(),trim(p_full_name),p_phone,p_id_last4,p_hometown,p_note) returning * into t;
 insert into tenant_property_links values(p_property_id,t.id);
 return t;
end $$;

create or replace function public.management_assign_tenant(p_property_id uuid,p_tenant_id uuid)
returns void language plpgsql security definer set search_path=public as $$
begin
 if not coalesce(is_property_manager_or_owner(p_property_id),false) then raise exception 'Không có quyền gán người thuê.'; end if;
 perform 1 from tenants where id=p_tenant_id and owner_id=auth.uid() and deleted_at is null for update;
 if not found then raise exception 'Không tìm thấy hồ sơ do bạn tạo.'; end if;
 if exists(select 1 from tenant_property_links where tenant_id=p_tenant_id) then raise exception 'Hồ sơ đã được gán nhà. Hãy tải lại.'; end if;
 insert into tenant_property_links values(p_property_id,p_tenant_id);
end $$;

-- Keep the registry in sync for existing creation/import paths.
create or replace function public.management_link_contract_tenant() returns trigger
language plpgsql security definer set search_path=public as $$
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
returns boolean language sql stable security definer set search_path=public as $$
 select exists(select 1 from tenant_property_links l where l.tenant_id=p_tenant_id
 and case when p_write then is_property_manager_or_owner(l.property_id) else is_property_member(l.property_id) end)
$$;
drop policy if exists tenants_linked_select on public.tenants;
create policy tenants_linked_select on public.tenants for select to authenticated using(public.management_tenant_member(id));
drop policy if exists tenants_linked_update on public.tenants;
create policy tenants_linked_update on public.tenants for update to authenticated
 using(public.management_tenant_member(id,true)) with check(public.management_tenant_member(id,true));

-- Managers may sign only the landlord side. Existing tenant signatures are preserved.
alter table public.contracts add column if not exists tenant_signature text,
 add column if not exists landlord_signature text,
 add column if not exists signed_at timestamptz,
 add column if not exists landlord_signed_by uuid references public.users(id),
 add column if not exists landlord_signed_at timestamptz;
create or replace function public.management_guard_signatures() returns trigger
language plpgsql security definer set search_path=public as $$
begin
 if auth.uid() is null then return new; end if;
 if TG_OP='INSERT' then
   if new.tenant_signature is not null or new.landlord_signature is not null or new.signed_at is not null
     or new.landlord_signed_by is not null or new.landlord_signed_at is not null then
     raise exception 'Tạo hợp đồng trước khi ký từng bên.'; end if;
   return new;
 end if;
 if new.tenant_signature is distinct from old.tenant_signature then
   raise exception 'Không được ký thay người thuê từ tài khoản quản lý.'; end if;
 if new.landlord_signature is distinct from old.landlord_signature then
   if not coalesce(is_property_manager_or_owner(get_room_property(old.room_id)),false) then raise exception 'Không có quyền ký bên cho thuê.'; end if;
   if old.landlord_signature is not null then raise exception 'Chữ ký đã được lưu, không thể ghi đè.'; end if;
   if new.landlord_signature is null or length(new.landlord_signature)>500000
     or new.landlord_signature !~ '^(data:image/png;base64,)?iVBORw0KGgo' then raise exception 'Chữ ký PNG không hợp lệ.'; end if;
   new.landlord_signed_by=auth.uid(); new.landlord_signed_at=clock_timestamp();
 else
   new.landlord_signed_by=old.landlord_signed_by; new.landlord_signed_at=old.landlord_signed_at;
 end if;
 new.signed_at=case when new.tenant_signature is not null and new.landlord_signature is not null
   then coalesce(old.signed_at,clock_timestamp()) else null end;
 return new;
end $$;
drop trigger if exists management_guard_signatures on public.contracts;
create trigger management_guard_signatures before insert or update on public.contracts for each row execute function public.management_guard_signatures();

create or replace function public.management_sign_landlord(p_contract_id uuid,p_signature text)
returns void language plpgsql security definer set search_path=public as $$
declare c public.contracts;
begin
 select * into c from contracts where id=p_contract_id for update;
 if not found or not coalesce(is_property_manager_or_owner(get_room_property(c.room_id)),false) then raise exception 'Không có quyền ký hợp đồng này.'; end if;
 if c.landlord_signature=p_signature then return; end if;
 update contracts set landlord_signature=p_signature where id=p_contract_id;
end $$;

-- Serialize photo metadata operations per room, so cover changes are atomic.
create or replace function public.management_register_photo(p_room_id uuid,p_path text)
returns void language plpgsql security definer set search_path=public as $$
declare v_order integer;
begin
 perform 1 from rooms where id=p_room_id and deleted_at is null for update;
 if not found or not coalesce(is_property_manager_or_owner(get_room_property(p_room_id)),false) then raise exception 'Không có quyền thêm ảnh phòng.'; end if;
 if p_path not like p_room_id::text||'/%' or not exists(select 1 from storage.objects where bucket_id='room-photos' and name=p_path)
   then raise exception 'Không tìm thấy ảnh đã tải lên của phòng này.'; end if;
 if exists(select 1 from room_photos where room_id=p_room_id and storage_path=p_path) then return; end if;
 select coalesce(max(sort_order),-1)+1 into v_order from room_photos where room_id=p_room_id;
 insert into room_photos(room_id,storage_path,sort_order) values(p_room_id,p_path,v_order);
end $$;

create or replace function public.management_set_cover(p_room_id uuid,p_photo_id uuid)
returns void language plpgsql security definer set search_path=public as $$
declare v_old uuid; v_order integer; v_first integer;
begin
 perform 1 from rooms where id=p_room_id and deleted_at is null for update;
 if not found or not coalesce(is_property_manager_or_owner(get_room_property(p_room_id)),false) then raise exception 'Không có quyền đổi ảnh đại diện.'; end if;
 select sort_order into v_order from room_photos where id=p_photo_id and room_id=p_room_id;
 if not found then raise exception 'Ảnh không thuộc phòng này hoặc đã bị xóa.'; end if;
 select id,sort_order into v_old,v_first from room_photos where room_id=p_room_id order by sort_order,id limit 1;
 if v_old=p_photo_id then return; end if;
 -- Moving below the current minimum also handles duplicate legacy sort_order values.
 update room_photos set sort_order=v_first-1 where id=p_photo_id;
end $$;

revoke all on function public.management_link_contract_tenant(),public.management_guard_signatures() from public,anon,authenticated;
revoke all on function public.management_tenants(uuid,integer,integer,boolean),public.management_create_tenant(uuid,text,text,text,text,text),
 public.management_assign_tenant(uuid,uuid),public.management_tenant_member(uuid,boolean),public.management_sign_landlord(uuid,text),
 public.management_register_photo(uuid,text),public.management_set_cover(uuid,uuid) from public,anon;
grant execute on function public.management_tenants(uuid,integer,integer,boolean),public.management_create_tenant(uuid,text,text,text,text,text),
 public.management_assign_tenant(uuid,uuid),public.management_tenant_member(uuid,boolean),public.management_sign_landlord(uuid,text),
 public.management_register_photo(uuid,text),public.management_set_cover(uuid,uuid) to authenticated;
notify pgrst,'reload schema';
commit;
