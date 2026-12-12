-- 1) Private storage for transfer receipts (images or PDF, up to 5 MB).
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('transfer-receipts', 'transfer-receipts', false, 5242880,
        array['image/jpeg', 'image/png', 'image/webp', 'application/pdf'])
on conflict (id) do update
  set public = false,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

-- Owners upload into their own folder; only they and the admin can open receipts.
drop policy if exists receipts_insert on storage.objects;
create policy receipts_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'transfer-receipts'
              and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists receipts_select on storage.objects;
create policy receipts_select on storage.objects for select to authenticated
  using (bucket_id = 'transfer-receipts'
         and ((storage.foldername(name))[1] = auth.uid()::text or public.is_admin()));

-- 2) The receipt and the sender's name on the order.
alter table public.payment_orders
  add column if not exists receipt_path text,
  add column if not exists sender_name text,
  add column if not exists receipt_at timestamptz;

-- 3) An owner attaches a receipt to their own pending transfer.
create or replace function public.owner_attach_receipt(p_order uuid, p_path text, p_sender text)
returns void language plpgsql security definer set search_path = public as $$
begin
  update public.payment_orders
     set receipt_path = p_path,
         sender_name = left(nullif(btrim(p_sender), ''), 80),
         receipt_at = now()
   where id = p_order
     and user_id = auth.uid()
     and method = 'transfer'
     and status = 'pending'
     and p_path like auth.uid()::text || '/%';
  if not found then raise exception 'not allowed'; end if;
end $$;

revoke execute on function public.owner_attach_receipt(uuid, text, text) from public, anon;
grant execute on function public.owner_attach_receipt(uuid, text, text) to authenticated;
