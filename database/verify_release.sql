-- Read-only smoke checks; run as database administrator after deployment.
begin read only;
do $$
declare f text; b text;
begin
  foreach f in array array['generate_invoice_for_period(uuid,date)',
    'billing_financial_summary(uuid,jsonb)',
    'record_payment_once(uuid,uuid,uuid,payment_kind,bigint,payment_method,timestamp with time zone,text)',
    'create_property_with_owner(text,text,integer,integer)',
    'create_contract_with_tenant(uuid,uuid,date,date,bigint,bigint,integer)',
    'management_create_contract(uuid,uuid,uuid,uuid,text,text,date,date,bigint,bigint,integer)',
    'tenant_portal_extras(uuid)','management_payment_info(uuid)','tenant_request_post_message(uuid,text)',
    'tenant_request_renewal(uuid,integer,text)',
    'invoice_receipts(uuid,boolean,uuid)','submit_invoice_receipt(uuid,uuid,bigint,text)',
    'review_invoice_receipt(uuid,uuid,boolean,text)',
    'tenant_portal_meter_history(uuid)','tenant_request_submit_feedback(uuid,integer,text)'] loop
    if to_regprocedure('public.'||f) is null then raise exception 'Missing function: %',f; end if;
    if has_function_privilege('anon','public.'||f,'execute') then raise exception 'Public access enabled: %',f; end if;
  end loop;
  if exists(select 1 from public.invoices where status<>'void' and (total<>subtotal or paid_amount>total)) then
    raise exception 'Financial reconciliation failed.';
  end if;
  foreach b in array array['tenant_requests','tenant_request_photos','tenant_request_feedback',
    'tenant_login_accounts','invoices','payments','audit_logs','invoice_transfer_receipts'] loop
    if not exists(select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace
      where n.nspname='public' and c.relname=b and c.relrowsecurity) then raise exception 'Missing RLS: %',b; end if;
  end loop;
  if not exists(select 1 from storage.buckets where id='tenant-request-photos' and not public) then
    raise exception 'Evidence bucket missing or public.';
  end if;
  if has_table_privilege('authenticated','public.audit_logs','DELETE') then raise exception 'Audit log deletion is allowed.'; end if;
end $$;
select 'DATABASE_CHECKS_PASSED' as result;
rollback;

