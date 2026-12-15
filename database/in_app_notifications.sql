-- Apply after upgrade_portal_messaging.sql. Safe to rerun; no SMS/push setup.
begin;
do $$ declare dependency text; begin
  foreach dependency in array array['tenant_request_messages','invoice_transfer_receipts','tenant_chat_messages','tenant_chat_reads'] loop
    if to_regclass('public.'||dependency) is null then
      raise exception 'MISSING_PREREQUISITE: %. Run upgrade_portal_messaging.sql first.',dependency;
    end if;
  end loop;
end $$;
create table if not exists public.app_notification_reads (
  user_id uuid not null references auth.users(id) on delete cascade,
  notification_id text not null check (char_length(notification_id) <= 512),
  read_at timestamptz not null default now(),
  primary key(user_id,notification_id)
);
alter table public.app_notification_reads enable row level security;
revoke all on public.app_notification_reads from public,anon,authenticated;
grant all on public.app_notification_reads to service_role;

-- Derive current actionable events from authoritative data. Read state is durable
-- per account; permissions and visibility are evaluated again on every request.
create or replace function public.app_notification_items(p_property_id uuid,p_contract_id uuid)
returns table(id text,title text,body text,kind text,target_id uuid,contract_id uuid,created_at timestamptz,payload jsonb)
language plpgsql stable security definer set search_path=public,pg_temp as $$
declare management boolean := p_property_id is not null; financial boolean; manager boolean;
begin
  if auth.uid() is null or ((p_property_id is null) = (p_contract_id is null)) then
    raise exception 'Bạn không có quyền xem thông báo này.' using errcode='42501';
  end if;
  if management then
    if not coalesce(public.is_property_member(p_property_id),false) then
      raise exception 'Bạn không có quyền xem thông báo này.' using errcode='42501';
    end if;
    financial := true;
    manager := coalesce(public.is_property_manager_or_owner(p_property_id),false);
  else
    if not coalesce(public.tenant_can_access(p_contract_id),false) then
      raise exception 'Bạn không có quyền xem thông báo này.' using errcode='42501';
    end if;
    select p.tenant_portal_show_billing into financial from public.properties p
      where p.id=public.get_contract_property(p_contract_id);
    manager := false;
  end if;
  return query
  with scoped as (
    select c.*,r.code,r.property_id from public.contracts c
    join public.rooms r on r.id=c.room_id join public.properties p on p.id=r.property_id
    where r.deleted_at is null and p.deleted_at is null
      and ((management and r.property_id=p_property_id) or (not management and c.id=p_contract_id))
  ), bills as (
    select i.*,s.code from public.invoices i join scoped s on s.id=i.contract_id
    where financial and i.status not in ('draft','void')
  ), requests as (
    select q.*,s.code from public.tenant_requests q join scoped s on s.id=q.contract_id
  )
  select 'invoice:'||i.id||':'||i.status||':'||i.paid_amount||':'||i.total,
    case when i.paid_amount>=i.total then 'Hóa đơn đã thanh toán'
         when i.paid_amount>0 then 'Hóa đơn đã nhận một phần tiền' else 'Hóa đơn mới' end,
    'Phòng '||i.code||' · Tháng '||to_char(i.period_month,'MM/YYYY'),
    'invoice',i.id,i.contract_id,i.updated_at,
    jsonb_build_object('period',i.period_month,'remaining',greatest(i.total-i.paid_amount,0))
  from bills i where not management
  union all
  select 'debt:'||i.id||':'||i.due_date||':'||i.paid_amount||':'||i.total,
    'Hóa đơn quá hạn','Phòng '||i.code||' · Còn nợ '||(i.total-i.paid_amount)::text||' đ',
    'invoice',i.id,i.contract_id,i.due_date::timestamptz,
    jsonb_build_object('period',i.period_month,'remaining',i.total-i.paid_amount)
  from bills i where i.due_date<current_date and i.total>i.paid_amount
  union all
  select 'receipt:'||r.id||':'||r.status||':'||coalesce(r.payment_id::text,''),
    case when r.status='pending' then 'Biên lai chờ xác nhận'
      when r.status='rejected' then 'Biên lai bị từ chối'
      when r.payment_id is null then 'Khoản thanh toán đã được điều chỉnh'
      else 'Biên lai đã được xác nhận' end,
    'Phòng '||i.code||' · '||r.amount::text||' đ'||
      case when r.status='rejected' and r.reason is not null then ' · '||left(r.reason,300) else '' end,
    'receipt',i.id,i.contract_id,coalesce(r.reviewed_at,r.submitted_at),
    jsonb_build_object('period',i.period_month,'remaining',greatest(i.total-i.paid_amount,0))
  from public.invoice_transfer_receipts r join bills i on i.id=r.invoice_id
  where (management and manager and r.status='pending') or (not management and r.sender_id=auth.uid())
  union all
  select 'request:'||q.id||':'||q.status||':'||coalesce(q.updated_at,q.created_at)::text,
    case when management then 'Yêu cầu mới cần xử lý'
      when q.status='resolved' then 'Yêu cầu đã được xử lý' else 'Yêu cầu có cập nhật' end,
    'Phòng '||q.code||' · '||left(coalesce(nullif(q.landlord_note,''),q.description),200),
    'request',q.id,q.contract_id,coalesce(q.updated_at,q.created_at),
    jsonb_build_object('status',q.status,'description',left(q.description,200))
  from requests q where (management and q.status='new')
    or (not management and (q.status<>'new' or nullif(q.landlord_note,'') is not null))
  union all
  select 'reply:'||m.id,'Yêu cầu hỗ trợ có tin nhắn mới',
    'Phòng '||q.code||' · '||left(m.body,200), 'request',q.id,q.contract_id,m.created_at,
    jsonb_build_object('status',q.status,'description',left(q.description,200))
  from requests q join lateral (
    select x.* from public.tenant_request_messages x where x.request_id=q.id
      and x.author_id<>auth.uid()
      and x.author_kind=case when management then 'tenant' else 'landlord' end
    order by x.created_at desc,x.id desc limit 1
  ) m on true
  union all
  select 'chat:'||s.id||':'||m.seq,'Tin nhắn chưa đọc',
    'Phòng '||s.code||' · '||left(m.body,200),'chat',s.id,s.id,m.created_at,'{}'::jsonb
  from scoped s join lateral (
    select x.* from public.tenant_chat_messages x
    where x.contract_id=s.id and x.sender_id<>auth.uid()
      and x.seq>coalesce((select rd.last_seq from public.tenant_chat_reads rd
        where rd.contract_id=s.id and rd.user_id=auth.uid()),0)
    order by x.seq desc limit 1
  ) m on true where (not management or manager)
  union all
  select 'expiry:'||s.id||':'||s.end_date,
    case when s.end_date<current_date then 'Hợp đồng đã quá hạn' else 'Hợp đồng sắp hết hạn' end,
    'Phòng '||s.code||' · Hết hạn '||to_char(s.end_date,'DD/MM/YYYY'),
    'contract',s.id,s.id,s.end_date::timestamptz,
    jsonb_build_object('room_id',s.room_id,'end_date',s.end_date,'room_code',s.code)
  from scoped s where s.status='active' and s.end_date<=current_date+30;
end $$;
revoke all on function public.app_notification_items(uuid,uuid) from public,anon,authenticated;

create or replace function public.app_notifications(p_property_id uuid default null,p_contract_id uuid default null)
returns jsonb language sql stable security definer set search_path=public,pg_temp as $$
  with items as (
    select n.*,r.read_at is not null as is_read from public.app_notification_items(p_property_id,p_contract_id) n
    left join public.app_notification_reads r on r.user_id=auth.uid() and r.notification_id=n.id
  ) select jsonb_build_object(
    'unread_count',(select count(*) from items where not is_read),
    'items',coalesce((select jsonb_agg(to_jsonb(recent) order by recent.is_read,recent.created_at desc,recent.id)
      from (select * from items order by is_read,created_at desc,id limit 100) recent),'[]'::jsonb));
$$;

create or replace function public.app_notifications_mark_read(
  p_property_id uuid default null,p_contract_id uuid default null,p_id text default null
) returns void language plpgsql security definer set search_path=public,pg_temp as $$
begin
  -- Materialize and authorize the scope even if it currently contains no items.
  if p_id is not null and not exists(select 1 from public.app_notification_items(p_property_id,p_contract_id) n where n.id=p_id) then
    raise exception 'Thông báo không còn khả dụng.' using errcode='42501';
  end if;
  insert into public.app_notification_reads(user_id,notification_id)
    select auth.uid(),n.id from public.app_notification_items(p_property_id,p_contract_id) n
    where p_id is null or n.id=p_id on conflict do nothing;
end $$;
revoke all on function public.app_notifications(uuid,uuid) from public,anon;
revoke all on function public.app_notifications_mark_read(uuid,uuid,text) from public,anon;
grant execute on function public.app_notifications(uuid,uuid) to authenticated;
grant execute on function public.app_notifications_mark_read(uuid,uuid,text) to authenticated;
notify pgrst,'reload schema';
commit;
