-- 1) Bank details the admin enters; owners who pay by transfer see them.
alter table public.app_settings
  add column if not exists bank_name text,
  add column if not exists account_name text,
  add column if not exists iban text,
  add column if not exists transfer_whatsapp text;

-- 2) How each order is paid: 'card' (gateway) or 'transfer' (bank transfer).
alter table public.payment_orders
  add column if not exists method text not null default 'card';
alter table public.payment_orders drop constraint if exists payment_orders_method_check;
alter table public.payment_orders
  add constraint payment_orders_method_check check (method in ('card', 'transfer'));

-- 3) The admin confirms a transfer arrived: activates it through fulfill_order.
create or replace function public.admin_confirm_transfer(p_order uuid)
returns timestamptz language plpgsql security definer set search_path = public as $$
declare o public.payment_orders;
begin
  if not public.is_admin() then raise exception 'not allowed'; end if;
  select * into o from public.payment_orders where id = p_order;
  if not found then raise exception 'order not found'; end if;
  if o.method <> 'transfer' then raise exception 'not a transfer'; end if;
  return public.fulfill_order(p_order, 'transfer');
end $$;

-- 4) The admin removes a transfer request that never arrived.
create or replace function public.admin_delete_transfer(p_order uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'not allowed'; end if;
  delete from public.payment_orders
   where id = p_order and method = 'transfer' and status = 'pending';
end $$;

revoke execute on function public.admin_confirm_transfer(uuid) from public, anon;
revoke execute on function public.admin_delete_transfer(uuid) from public, anon;
grant execute on function public.admin_confirm_transfer(uuid) to authenticated;
grant execute on function public.admin_delete_transfer(uuid) to authenticated;
