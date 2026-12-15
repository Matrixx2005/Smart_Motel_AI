-- Focused repair for property creation. Requires the base schema and Supabase Auth.
-- Can run independently of tenant account/finance feature migrations.
begin;
create or replace function public.create_property_with_owner(
 p_name text,p_address text,p_billing_day int,p_due_day int
) returns public.properties language plpgsql security definer set search_path=public,pg_temp as $$
declare p public.properties; v_user uuid=auth.uid();
begin
 if v_user is null or not exists(select 1 from auth.users where id=v_user)
   or exists(select 1 from auth.users where id=v_user and raw_app_meta_data->>'tenant_account'='true') then
   raise exception 'Chỉ tài khoản chủ trọ được tạo nhà.' using errcode='42501';
 end if;
 if nullif(trim(p_name),'') is null or p_billing_day is null or p_due_day is null
   or p_billing_day not between 1 and 31 or p_due_day not between 1 and 31 then
   raise exception 'Tên hoặc ngày tính tiền không hợp lệ.';
 end if;
 -- Accounts registered before the profile trigger was installed may have no public profile.
 insert into public.users(id,full_name,phone)
 select id,coalesce(raw_user_meta_data->>'full_name',''),phone from auth.users where id=v_user
 on conflict(id) do nothing;
 insert into public.properties(name,address,owner_id,default_billing_day,default_due_day)
 values(trim(p_name),nullif(trim(p_address),''),v_user,p_billing_day,p_due_day) returning * into p;
 insert into public.property_members(property_id,user_id,role) values(p.id,v_user,'owner');
 return p;
end $$;
revoke all on function public.create_property_with_owner(text,text,int,int) from public,anon;
grant execute on function public.create_property_with_owner(text,text,int,int) to authenticated;
notify pgrst,'reload schema';
commit;
