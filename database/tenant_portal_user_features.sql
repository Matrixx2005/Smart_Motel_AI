-- Tenant-facing meter history and post-resolution request feedback.
-- Run after the migrations listed before this file in migration_manifest.json.
begin;

create or replace function public.tenant_portal_meter_history(p_contract_id uuid)
returns jsonb language plpgsql stable security definer set search_path=public as $$
declare
  v_room_id uuid;
  v_start_date date;
  v_show_billing boolean;
begin
  if auth.uid() is null or not public.tenant_can_access(p_contract_id) then
    raise exception 'Bạn không có quyền truy cập phòng này.' using errcode='42501';
  end if;

  select r.id,c.start_date,p.tenant_portal_show_billing
    into v_room_id,v_start_date,v_show_billing
  from public.contracts c
  join public.rooms r on r.id=c.room_id
  join public.properties p on p.id=r.property_id
  where c.id=p_contract_id;

  if not coalesce(v_show_billing,false) then
    return '[]'::jsonb;
  end if;

  return (
    select coalesce(jsonb_agg(jsonb_build_object(
      'meter_type',x.meter_type,
      'period_month',x.period_month,
      'reading_value',x.reading_value,
      'previous_value',x.previous_value,
      'consumption',case
        when x.previous_value is null then null
        else x.reading_value-x.previous_value
      end
    ) order by x.period_month desc,x.meter_type),'[]'::jsonb)
    from (
      select
        meter_type,
        period_month,
        reading_value,
        lag(reading_value) over (partition by meter_type order by period_month) as previous_value,
        row_number() over (partition by meter_type order by period_month desc) as period_rank
      from public.meter_readings
      where room_id=v_room_id
        and period_month>=date_trunc('month',v_start_date)::date
    ) x
    where x.period_rank<=12
  );
end $$;
revoke all on function public.tenant_portal_meter_history(uuid) from public,anon;
grant execute on function public.tenant_portal_meter_history(uuid) to authenticated;

create table if not exists public.tenant_request_feedback (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.tenant_requests(id) on delete cascade,
  tenant_user_id uuid not null references auth.users(id) on delete cascade,
  resolution_at timestamptz not null,
  rating smallint not null check (rating between 1 and 5),
  comment text check (comment is null or char_length(comment)<=500),
  created_at timestamptz not null default now(),
  unique(request_id,tenant_user_id,resolution_at)
);
create index if not exists tenant_request_feedback_request_idx
  on public.tenant_request_feedback(request_id,created_at desc);
alter table public.tenant_request_feedback enable row level security;
revoke all on public.tenant_request_feedback from public,anon,authenticated;
grant all on public.tenant_request_feedback to service_role;

create or replace function public.tenant_request_submit_feedback(
  p_request_id uuid,p_rating integer,p_comment text default null
) returns jsonb language plpgsql security definer set search_path=public as $$
declare
  v_contract_id uuid;
  v_status public.tenant_request_status;
  v_resolution_at timestamptz;
  v_comment text:=nullif(btrim(p_comment),'');
  v_existing public.tenant_request_feedback;
begin
  if auth.uid() is null then
    raise exception 'Vui lòng đăng nhập để đánh giá yêu cầu.' using errcode='42501';
  end if;

  select contract_id into v_contract_id
  from public.tenant_requests where id=p_request_id;
  if v_contract_id is null or not public.tenant_can_access(v_contract_id) then
    raise exception 'Bạn không có quyền đánh giá yêu cầu này.' using errcode='42501';
  end if;

  select contract_id,status,resolved_at into v_contract_id,v_status,v_resolution_at
  from public.tenant_requests where id=p_request_id for update;
  if v_contract_id is null or not public.tenant_can_access(v_contract_id) then
    raise exception 'Bạn không có quyền đánh giá yêu cầu này.' using errcode='42501';
  end if;
  if p_rating is null or p_rating not between 1 and 5 then
    raise exception 'Mức đánh giá phải từ 1 đến 5 sao.';
  end if;
  if char_length(coalesce(p_comment,''))>500 then
    raise exception 'Góp ý tối đa 500 ký tự.';
  end if;
  if v_status<>'resolved' or v_resolution_at is null then
    raise exception 'Chỉ có thể đánh giá sau khi yêu cầu được xử lý.';
  end if;

  select * into v_existing from public.tenant_request_feedback
  where request_id=p_request_id and tenant_user_id=auth.uid()
    and resolution_at=v_resolution_at;
  if found then
    if v_existing.rating=p_rating and v_existing.comment is not distinct from v_comment then
      return jsonb_build_object('ok',true,'already_submitted',true);
    end if;
    raise exception 'Bạn đã gửi đánh giá cho yêu cầu này.';
  end if;

  insert into public.tenant_request_feedback(
    request_id,tenant_user_id,resolution_at,rating,comment)
  values(p_request_id,auth.uid(),v_resolution_at,p_rating,v_comment);
  return jsonb_build_object('ok',true,'already_submitted',false);
end $$;
revoke all on function public.tenant_request_submit_feedback(uuid,integer,text) from public,anon;
grant execute on function public.tenant_request_submit_feedback(uuid,integer,text) to authenticated;

create or replace function public.tenant_request_json(p_id uuid,p_with_events boolean default true)
returns jsonb language sql stable security definer set search_path=public as $$
  select to_jsonb(tr)||jsonb_build_object(
    'room_code',r.code,
    'photo_paths',(select coalesce(jsonb_agg(ph.storage_path order by ph.position),'[]')
      from public.tenant_request_photos ph where ph.request_id=tr.id),
    'events',case when p_with_events then
      (select coalesce(jsonb_agg(to_jsonb(e) order by e.created_at desc),'[]')
       from (select actor_name,old_status,new_status,reply_changed,created_at
         from public.tenant_request_events where request_id=tr.id
         order by created_at desc limit 20) e)
      else '[]'::jsonb end,
    'feedback',case
      when public.tenant_can_access(tr.contract_id) then
        (select jsonb_build_object(
          'rating',f.rating,'comment',f.comment,'submitted_at',f.created_at)
         from public.tenant_request_feedback f
          where f.request_id=tr.id and f.tenant_user_id=auth.uid()
            and f.resolution_at=tr.resolved_at)
      when public.is_property_member(public.get_contract_property(tr.contract_id)) then
        (select jsonb_build_object(
          'rating',f.rating,'comment',f.comment,'submitted_at',f.created_at)
         from public.tenant_request_feedback f
          where f.request_id=tr.id and f.resolution_at=tr.resolved_at
         order by f.created_at desc,f.tenant_user_id
         limit 1)
      else null
    end
  )
  from public.tenant_requests tr
  join public.contracts c on c.id=tr.contract_id
  join public.rooms r on r.id=c.room_id
  where tr.id=p_id
$$;
revoke all on function public.tenant_request_json(uuid,boolean) from public,anon,authenticated;

notify pgrst,'reload schema';
commit;
