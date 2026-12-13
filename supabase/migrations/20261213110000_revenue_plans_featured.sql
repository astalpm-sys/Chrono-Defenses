-- Paw Mart: ingresos de la plataforma.
--  * Comisión por venta (porcentaje editable por Paw Mart).
--  * Planes de suscripción mensual y anual para vendedores («Mi plan»).
--  * Productos destacados pagados (amplía private.sponsored_requests).
--  * Libro de cobros a vendedores: Paw Mart marca a mano cada cobro como pagado
--    mientras no exista pago en línea.
-- Montos y porcentajes quedan SIN definir (null): Paw Mart los fija en el panel.
-- Solo agrega tablas, columnas y funciones; no borra datos.

-- 1. Configuración ---------------------------------------------------------
create table if not exists private.revenue_settings (
  id boolean primary key default true check (id),
  commission_percent numeric(5,2) check (commission_percent is null or (commission_percent >= 0 and commission_percent <= 50)),
  featured_price_per_day numeric(12,0) check (featured_price_per_day is null or featured_price_per_day >= 0),
  plan_required boolean not null default false,
  payment_instructions text check (payment_instructions is null or char_length(payment_instructions) <= 1500),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id) on delete set null
);
alter table private.revenue_settings enable row level security;
insert into private.revenue_settings (id) values (true) on conflict (id) do nothing;

create table if not exists private.subscription_plans (
  code text primary key check (code in ('monthly','annual')),
  name text not null check (char_length(name) between 2 and 60),
  months integer not null check (months in (1,12)),
  price numeric(12,0) check (price is null or price >= 0),
  description text check (description is null or char_length(description) <= 400),
  is_active boolean not null default true,
  sort_order integer not null default 0,
  updated_at timestamptz not null default now()
);
alter table private.subscription_plans enable row level security;
insert into private.subscription_plans (code, name, months, price, description, sort_order) values
  ('monthly', 'Plan mensual', 1, null, 'Vende en Paw Mart durante un mes. Se renueva cuando tú lo pidas.', 1),
  ('annual',  'Plan anual',  12, null, 'Vende en Paw Mart durante doce meses con un solo pago.', 2)
on conflict (code) do nothing;

-- 2. Suscripciones de vendedores ---------------------------------------------
create table if not exists private.seller_subscriptions (
  id uuid primary key default gen_random_uuid(),
  seller_id uuid not null references private.sellers(id) on delete cascade,
  plan_code text not null references private.subscription_plans(code),
  plan_name text not null,
  months integer not null check (months > 0),
  price numeric(12,0) not null check (price >= 0),
  status text not null default 'pending' check (status in ('pending','active','cancelled')),
  granted boolean not null default false,
  starts_at timestamptz,
  ends_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (status <> 'active' or (starts_at is not null and ends_at > starts_at))
);
alter table private.seller_subscriptions enable row level security;
create unique index if not exists seller_subscriptions_one_pending
  on private.seller_subscriptions (seller_id) where status = 'pending';
create index if not exists seller_subscriptions_seller_idx on private.seller_subscriptions (seller_id, ends_at);
create index if not exists seller_subscriptions_plan_idx on private.seller_subscriptions (plan_code);

-- 3. Destacados pagados (amplía la tabla existente) ---------------------------
alter table private.sponsored_requests drop constraint if exists sponsored_requests_days_check;
alter table private.sponsored_requests add constraint sponsored_requests_days_check check (days in (3,7,14,30));
alter table private.sponsored_requests drop constraint if exists sponsored_requests_status_check;
alter table private.sponsored_requests add constraint sponsored_requests_status_check
  check (status in ('pending','approved','rejected','active','finished','cancelled'));
alter table private.sponsored_requests
  add column if not exists price numeric(12,0) check (price is null or price >= 0),
  add column if not exists price_per_day numeric(12,0),
  add column if not exists starts_at timestamptz,
  add column if not exists ends_at timestamptz,
  add column if not exists notes text check (notes is null or char_length(notes) <= 500);
create index if not exists sponsored_requests_product_idx on private.sponsored_requests (product_id, ends_at);

-- 4. Cobros a vendedores ---------------------------------------------------
create table if not exists private.seller_charges (
  id uuid primary key default gen_random_uuid(),
  code text not null unique default private.random_code('CB-'),
  seller_id uuid not null references private.sellers(id) on delete cascade,
  kind text not null check (kind in ('subscription','featured','commission')),
  description text not null check (char_length(description) <= 300),
  amount numeric(12,0) not null check (amount >= 0),
  status text not null default 'pending' check (status in ('pending','paid','cancelled')),
  subscription_id uuid references private.seller_subscriptions(id) on delete set null,
  sponsored_request_id uuid references private.sponsored_requests(id) on delete set null,
  order_id uuid references private.orders(id) on delete set null,
  base_amount numeric(12,0),
  rate numeric(5,2),
  note text check (note is null or char_length(note) <= 500),
  marked_by uuid references auth.users(id) on delete set null,
  paid_at timestamptz,
  cancelled_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table private.seller_charges enable row level security;
create unique index if not exists seller_charges_one_commission
  on private.seller_charges (order_id, seller_id) where kind = 'commission';
create index if not exists seller_charges_seller_idx on private.seller_charges (seller_id, created_at desc);
create index if not exists seller_charges_status_idx on private.seller_charges (status, created_at desc);
create index if not exists seller_charges_subscription_idx on private.seller_charges (subscription_id);
create index if not exists seller_charges_sponsored_idx on private.seller_charges (sponsored_request_id);
create index if not exists seller_charges_marked_by_idx on private.seller_charges (marked_by);

drop trigger if exists seller_subscriptions_touch on private.seller_subscriptions;
create trigger seller_subscriptions_touch before update on private.seller_subscriptions
  for each row execute function private.touch_updated_at();
drop trigger if exists seller_charges_touch on private.seller_charges;
create trigger seller_charges_touch before update on private.seller_charges
  for each row execute function private.touch_updated_at();

-- 5. Ayudantes ---------------------------------------------------------------
-- Finanzas: el superadministrador o un administrador con permiso «finance».
create or replace function private.can_manage_finance()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from private.admin_users a
                 where a.user_id = (select auth.uid()) and a.is_active
                   and (a.role = 'superadmin' or coalesce((a.permissions->>'all')::boolean, false)
                        or coalesce((a.permissions->>'finance')::boolean, false)));
$$;

create or replace function private.seller_plan_until(p_seller uuid)
returns timestamptz language sql stable security definer set search_path = '' as $$
  select max(ends_at) from private.seller_subscriptions
  where seller_id = p_seller and status = 'active' and starts_at <= now();
$$;

create or replace function private.seller_has_plan(p_seller uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from private.seller_subscriptions
                 where seller_id = p_seller and status = 'active' and starts_at <= now() and ends_at > now());
$$;

create or replace function private.product_featured_now(p_product uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from private.sponsored_requests
                 where product_id = p_product and status = 'active' and starts_at <= now() and ends_at > now());
$$;

create or replace function private.charge_kind_label(p text)
returns text language sql immutable set search_path = '' as $$
  select case p when 'subscription' then 'Plan' when 'featured' then 'Destacado' when 'commission' then 'Comisión' else p end;
$$;
create or replace function private.charge_status_label(p text)
returns text language sql immutable set search_path = '' as $$
  select case p when 'pending' then 'Por pagar' when 'paid' then 'Pagado' when 'cancelled' then 'Anulado' else p end;
$$;
create or replace function private.featured_label(p_status text, p_starts timestamptz, p_ends timestamptz)
returns text language sql stable set search_path = '' as $$
  select case
    when p_status = 'pending' then 'Esperando pago'
    when p_status = 'active' and p_starts > now() then 'Programado'
    when p_status = 'active' and p_ends > now() then 'Activo'
    when p_status = 'active' then 'Finalizado'
    when p_status = 'finished' then 'Terminado por Paw Mart'
    when p_status = 'rejected' then 'Rechazado'
    when p_status = 'cancelled' then 'Cancelado'
    when p_status = 'approved' then 'Aprobado'
    else p_status end;
$$;

create or replace function private.charge_json(c private.seller_charges)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', c.id, 'code', c.code, 'kind', c.kind, 'kind_label', private.charge_kind_label(c.kind),
    'description', c.description, 'amount', c.amount, 'status', c.status,
    'status_label', private.charge_status_label(c.status), 'base_amount', c.base_amount, 'rate', c.rate,
    'note', c.note, 'created_at', c.created_at, 'paid_at', c.paid_at, 'cancelled_at', c.cancelled_at,
    'order_code', (select o.order_number from private.orders o where o.id = c.order_id));
$$;

-- Activa una suscripción: empieza cuando termina el plan vigente (o ahora).
create or replace function private.activate_subscription(p_sub uuid)
returns timestamptz language plpgsql security definer set search_path = '' as $$
declare s private.seller_subscriptions; v_start timestamptz;
begin
  select * into s from private.seller_subscriptions where id = p_sub for update;
  if s.id is null or s.status <> 'pending' then raise exception 'Esa solicitud de plan ya no está pendiente.'; end if;
  v_start := greatest(now(), coalesce((select max(ends_at) from private.seller_subscriptions
                                        where seller_id = s.seller_id and status = 'active'), now()));
  update private.seller_subscriptions set status = 'active', starts_at = v_start,
         ends_at = v_start + make_interval(months => s.months) where id = p_sub;
  return v_start + make_interval(months => s.months);
end; $$;

-- Activa un destacado: empieza cuando termina el destacado vigente del producto (o ahora).
create or replace function private.activate_featured(p_req uuid)
returns timestamptz language plpgsql security definer set search_path = '' as $$
declare r private.sponsored_requests; v_start timestamptz;
begin
  select * into r from private.sponsored_requests where id = p_req for update;
  if r.id is null or r.status <> 'pending' then raise exception 'Ese destacado ya no está pendiente.'; end if;
  v_start := greatest(now(), coalesce((select max(ends_at) from private.sponsored_requests
                                        where product_id = r.product_id and status = 'active'), now()));
  update private.sponsored_requests set status = 'active', starts_at = v_start,
         ends_at = v_start + make_interval(days => r.days), reviewed_by = (select auth.uid()), reviewed_at = now()
   where id = p_req;
  update private.products set is_sponsored = true where id = r.product_id;
  return v_start + make_interval(days => r.days);
end; $$;

-- 6. Comisión automática al marcar un pedido como pagado ---------------------
create or replace function private.order_commission_charges()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_rate numeric; it record; v_amount numeric;
begin
  if new.status = 'paid' and old.status is distinct from 'paid' then
    select commission_percent into v_rate from private.revenue_settings where id;
    if v_rate is not null and v_rate > 0 then
      for it in select i.seller_id, sum(i.line_total) as base from private.order_items i
                where i.order_id = new.id and i.seller_id is not null group by 1 loop
        v_amount := round(it.base * v_rate / 100);
        insert into private.seller_charges (seller_id, kind, description, amount, order_id, base_amount, rate)
        values (it.seller_id, 'commission',
                'Comisión ' || rtrim(rtrim(v_rate::text, '0'), '.') || '% del pedido ' || coalesce(new.order_number, ''),
                v_amount, new.id, it.base, v_rate)
        on conflict (order_id, seller_id) where kind = 'commission' do nothing;
      end loop;
    end if;
  elsif new.status in ('cancelled','refunded') and old.status is distinct from new.status then
    update private.seller_charges set status = 'cancelled', cancelled_at = now(),
           note = coalesce(note, 'Pedido ' || private.label('order', new.status) || '.')
     where order_id = new.id and kind = 'commission' and status = 'pending';
  end if;
  return new;
end; $$;
drop trigger if exists orders_commission on private.orders;
create trigger orders_commission after update of status on private.orders
  for each row execute function private.order_commission_charges();

-- 7. Tienda: destacados vigentes y plan obligatorio -------------------------
-- Misma firma que la versión anterior: solo cambia «sponsored» y el filtro de plan.
create or replace function public.list_products()
returns table (id uuid, name text, brand text, city text, category text, species text, product_type text,
               life_stage text, price numeric, regular_price numeric, expiry date, lot text, stock integer,
               icon text, status text, sponsored boolean, created_at timestamptz, image_url text, image_urls text[],
               species_list text[], seller_id uuid, seller_name text, package_size text, weight text,
               active_ingredient text, dose text, datasheet_url text, requires_prescription boolean)
language sql stable security definer set search_path = '' as $$
  select p.id, p.name, p.brand, p.city, p.category, p.species[1], p.product_type, p.life_stage, p.price,
         p.regular_price, p.expiration_date, p.lot, p.stock, p.icon, private.label('product', p.status),
         private.product_featured_now(p.id), p.created_at, p.image_urls[1], p.image_urls,
         coalesce(p.species, '{}'), p.seller_id, s.business_name, p.package_size, p.weight,
         p.active_ingredient, p.dose, p.datasheet_url, p.requires_prescription
  from private.products p join private.sellers s on s.id = p.seller_id and s.status = 'active'
  where p.status = 'approved'
    and (p.expiration_date is null or p.expiration_date >= (now() at time zone 'America/Santiago')::date)
    and (not p.requires_prescription or private.seller_can_sell_rx(p.seller_id))
    and (not coalesce((select r.plan_required from private.revenue_settings r where r.id), false)
         or private.seller_has_plan(p.seller_id))
  order by (p.stock > 0) desc, private.product_featured_now(p.id) desc, p.created_at desc;
$$;

create or replace function public.list_my_products()
returns table (id uuid, name text, brand text, city text, category text, species text, product_type text,
               life_stage text, price numeric, regular_price numeric, expiry date, lot text, stock integer,
               icon text, status text, sponsored boolean, updated_at timestamptz, image_url text, image_urls text[],
               species_list text[], package_size text, weight text, active_ingredient text, dose text,
               datasheet_url text, days_to_expiry integer, expired boolean, requires_prescription boolean, rx_hidden boolean)
language sql stable security definer set search_path = '' as $$
  select p.id, p.name, p.brand, p.city, p.category, p.species[1], p.product_type, p.life_stage, p.price,
         p.regular_price, p.expiration_date, p.lot, p.stock, p.icon, private.label('product', p.status),
         private.product_featured_now(p.id), p.updated_at, p.image_urls[1], p.image_urls,
         coalesce(p.species, '{}'), p.package_size, p.weight, p.active_ingredient, p.dose, p.datasheet_url,
         (p.expiration_date - (now() at time zone 'America/Santiago')::date),
         coalesce(p.expiration_date < (now() at time zone 'America/Santiago')::date, false),
         p.requires_prescription, p.requires_prescription and not private.seller_can_sell_rx(p.seller_id)
  from private.products p
  where p.seller_id = private.current_seller_id()
  order by p.updated_at desc;
$$;

-- 8. Vendedor: «Mi plan» -----------------------------------------------------
create or replace function public.get_my_plan()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_seller uuid := private.current_seller_id(); st private.revenue_settings; cur private.seller_subscriptions;
        pend private.seller_subscriptions; nxt private.seller_subscriptions;
begin
  if v_seller is null then raise exception 'Solo los vendedores aprobados tienen plan.'; end if;
  select * into st from private.revenue_settings where id;
  select * into cur from private.seller_subscriptions
   where seller_id = v_seller and status = 'active' and starts_at <= now() and ends_at > now()
   order by ends_at desc limit 1;
  select * into nxt from private.seller_subscriptions
   where seller_id = v_seller and status = 'active' and starts_at > now() order by starts_at limit 1;
  select * into pend from private.seller_subscriptions where seller_id = v_seller and status = 'pending';
  return jsonb_build_object(
    'commission_percent', st.commission_percent,
    'featured_price_per_day', st.featured_price_per_day,
    'plan_required', st.plan_required,
    'payment_instructions', st.payment_instructions,
    'has_plan', cur.id is not null,
    'plan_until', private.seller_plan_until(v_seller),
    'plans', (select coalesce(jsonb_agg(jsonb_build_object('code', p.code, 'name', p.name, 'months', p.months,
                'price', p.price, 'description', p.description) order by p.sort_order), '[]'::jsonb)
              from private.subscription_plans p where p.is_active),
    'current', case when cur.id is null then null else jsonb_build_object('plan_name', cur.plan_name,
                'starts_at', cur.starts_at, 'ends_at', cur.ends_at, 'granted', cur.granted,
                'days_left', greatest(0, ceil(extract(epoch from (cur.ends_at - now())) / 86400))::int) end,
    'next', case when nxt.id is null then null else jsonb_build_object('plan_name', nxt.plan_name,
                'starts_at', nxt.starts_at, 'ends_at', nxt.ends_at) end,
    'pending', case when pend.id is null then null else jsonb_build_object('id', pend.id, 'plan_name', pend.plan_name,
                'price', pend.price, 'created_at', pend.created_at,
                'charge_code', (select c.code from private.seller_charges c where c.subscription_id = pend.id
                                 and c.status = 'pending' limit 1)) end,
    'pending_total', (select coalesce(sum(c.amount), 0) from private.seller_charges c
                      where c.seller_id = v_seller and c.status = 'pending'),
    'charges', (select coalesce(jsonb_agg(private.charge_json(c) order by c.created_at desc), '[]'::jsonb)
                from (select * from private.seller_charges c2 where c2.seller_id = v_seller
                      order by c2.created_at desc limit 100) c));
end; $$;

create or replace function public.request_my_plan(p_plan_code text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_seller uuid := private.current_seller_id(); p private.subscription_plans; v_sub uuid; v_code text;
begin
  if v_seller is null then raise exception 'Solo los vendedores aprobados pueden contratar un plan.'; end if;
  select * into p from private.subscription_plans where code = p_plan_code and is_active;
  if p.code is null then raise exception 'Ese plan no está disponible.'; end if;
  if p.price is null then raise exception 'Paw Mart aún no define el precio de este plan. Vuelve a intentarlo pronto.'; end if;
  if exists (select 1 from private.seller_subscriptions where seller_id = v_seller and status = 'pending') then
    raise exception 'Ya tienes una solicitud de plan esperando pago. Cancélala si quieres cambiar de plan.';
  end if;
  insert into private.seller_subscriptions (seller_id, plan_code, plan_name, months, price)
  values (v_seller, p.code, p.name, p.months, p.price) returning id into v_sub;
  insert into private.seller_charges (seller_id, kind, description, amount, subscription_id)
  values (v_seller, 'subscription', p.name || ' (' || p.months || case when p.months = 1 then ' mes)' else ' meses)' end,
          p.price, v_sub)
  returning code into v_code;
  perform private.audit('plan_requested', 'seller', v_seller::text, jsonb_build_object('plan', p.code, 'price', p.price, 'charge', v_code));
  return jsonb_build_object('charge_code', v_code, 'amount', p.price, 'plan_name', p.name);
end; $$;

create or replace function public.cancel_my_plan_request()
returns text language plpgsql security definer set search_path = '' as $$
declare v_seller uuid := private.current_seller_id(); v_sub uuid;
begin
  if v_seller is null then raise exception 'Solo los vendedores aprobados tienen plan.'; end if;
  select id into v_sub from private.seller_subscriptions where seller_id = v_seller and status = 'pending' for update;
  if v_sub is null then raise exception 'No tienes una solicitud de plan pendiente.'; end if;
  update private.seller_subscriptions set status = 'cancelled' where id = v_sub;
  update private.seller_charges set status = 'cancelled', cancelled_at = now(), note = 'Cancelado por el vendedor.'
   where subscription_id = v_sub and status = 'pending';
  perform private.audit('plan_request_cancelled', 'seller', v_seller::text, '{}'::jsonb);
  return 'Solicitud de plan cancelada.';
end; $$;

-- 9. Vendedor: destacados -------------------------------------------------
create or replace function public.request_sponsorship(p_product_id uuid, p_days integer)
returns void language plpgsql security definer set search_path = '' as $$
declare v_seller uuid := private.current_seller_id(); v_ppd numeric; v_req uuid; v_name text;
begin
  if v_seller is null then raise exception 'Solo los vendedores aprobados pueden solicitar promoción.'; end if;
  if p_days not in (3,7,14,30) then raise exception 'Elige 3, 7, 14 o 30 días.'; end if;
  select name into v_name from private.products where id = p_product_id and seller_id = v_seller and status = 'approved';
  if v_name is null then raise exception 'Selecciona una de tus publicaciones aprobadas.'; end if;
  select featured_price_per_day into v_ppd from private.revenue_settings where id;
  if v_ppd is null then raise exception 'Paw Mart aún no define la tarifa para destacar productos. Vuelve a intentarlo pronto.'; end if;
  if exists (select 1 from private.sponsored_requests where product_id = p_product_id and status = 'pending') then
    raise exception 'Ya existe una solicitud pendiente para este producto.';
  end if;
  insert into private.sponsored_requests (seller_id, product_id, days, price, price_per_day)
  values (v_seller, p_product_id, p_days, v_ppd * p_days, v_ppd) returning id into v_req;
  insert into private.seller_charges (seller_id, kind, description, amount, sponsored_request_id)
  values (v_seller, 'featured', 'Destacar «' || left(v_name, 120) || '» por ' || p_days || ' días', v_ppd * p_days, v_req);
  perform private.audit('featured_requested', 'product', p_product_id::text, jsonb_build_object('days', p_days, 'price', v_ppd * p_days));
end; $$;

drop function if exists public.list_my_sponsorship_requests();
create function public.list_my_sponsorship_requests()
returns table (id uuid, product_id uuid, days integer, status text, created_at timestamptz,
               status_code text, price numeric, starts_at timestamptz, ends_at timestamptz, charge_code text, live boolean)
language sql stable security definer set search_path = '' as $$
  select r.id, r.product_id, r.days, private.featured_label(r.status, r.starts_at, r.ends_at), r.created_at,
         r.status, r.price, r.starts_at, r.ends_at,
         (select c.code from private.seller_charges c where c.sponsored_request_id = r.id order by c.created_at desc limit 1),
         (r.status = 'active' and r.starts_at <= now() and r.ends_at > now())
  from private.sponsored_requests r where r.seller_id = private.current_seller_id()
  order by r.created_at desc;
$$;

create or replace function public.cancel_my_sponsorship_request(p_id uuid)
returns text language plpgsql security definer set search_path = '' as $$
declare v_seller uuid := private.current_seller_id(); v_ok uuid;
begin
  if v_seller is null then raise exception 'Solo los vendedores aprobados pueden hacer esto.'; end if;
  update private.sponsored_requests set status = 'cancelled'
   where id = p_id and seller_id = v_seller and status = 'pending' returning id into v_ok;
  if v_ok is null then raise exception 'Esa solicitud ya no se puede cancelar.'; end if;
  update private.seller_charges set status = 'cancelled', cancelled_at = now(), note = 'Cancelado por el vendedor.'
   where sponsored_request_id = p_id and status = 'pending';
  return 'Solicitud cancelada.';
end; $$;

-- 10. Panel: tarifas -----------------------------------------------------------
create or replace function public.admin_get_revenue_settings()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare st private.revenue_settings;
begin
  if not private.can_manage_finance() then raise exception 'Acceso solo para el superadministrador o finanzas.'; end if;
  select * into st from private.revenue_settings where id;
  return jsonb_build_object('commission_percent', st.commission_percent, 'featured_price_per_day', st.featured_price_per_day,
    'plan_required', st.plan_required, 'payment_instructions', st.payment_instructions, 'updated_at', st.updated_at,
    'plans', (select coalesce(jsonb_agg(jsonb_build_object('code', p.code, 'name', p.name, 'months', p.months, 'price', p.price,
                'description', p.description, 'is_active', p.is_active) order by p.sort_order), '[]'::jsonb) from private.subscription_plans p),
    'sellers_without_plan', (select count(*) from private.sellers s where s.status = 'active' and not private.seller_has_plan(s.id)));
end; $$;

-- p: {commission_percent, featured_price_per_day, plan_required, payment_instructions,
--     plans: [{code, name, price, description, is_active}]}; un número vacío (null) deja el monto «por definir».
create or replace function public.admin_save_revenue_settings(p jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_comm numeric; v_ppd numeric; v_req boolean; v_instr text; pl jsonb; v_price numeric; v_name text; v_desc text;
begin
  if not private.can_manage_finance() then raise exception 'Acceso solo para el superadministrador o finanzas.'; end if;
  begin
    v_comm := nullif(trim(coalesce(p->>'commission_percent', '')), '')::numeric;
    v_ppd := nullif(trim(coalesce(p->>'featured_price_per_day', '')), '')::numeric;
  exception when others then raise exception 'Revisa los números: usa solo dígitos (y coma o punto en el porcentaje).';
  end;
  if v_comm is not null and (v_comm < 0 or v_comm > 50) then raise exception 'La comisión debe estar entre 0 y 50 %%.'; end if;
  if v_ppd is not null and (v_ppd < 0 or v_ppd <> round(v_ppd)) then raise exception 'La tarifa diaria de destacados debe ser un monto entero en pesos.'; end if;
  v_req := coalesce((p->>'plan_required')::boolean, false);
  v_instr := nullif(trim(coalesce(p->>'payment_instructions', '')), '');
  if char_length(v_instr) > 1500 then raise exception 'Las instrucciones de pago son muy largas (máximo 1.500 caracteres).'; end if;
  for pl in select * from jsonb_array_elements(coalesce(p->'plans', '[]'::jsonb)) loop
    begin v_price := nullif(trim(coalesce(pl->>'price', '')), '')::numeric;
    exception when others then raise exception 'Revisa el precio de los planes: usa solo dígitos.'; end;
    if v_price is not null and (v_price < 0 or v_price <> round(v_price)) then raise exception 'El precio de un plan debe ser un monto entero en pesos.'; end if;
    v_name := trim(coalesce(pl->>'name', ''));
    if char_length(v_name) < 2 or char_length(v_name) > 60 then raise exception 'Cada plan necesita un nombre de 2 a 60 letras.'; end if;
    v_desc := nullif(trim(coalesce(pl->>'description', '')), '');
    if char_length(v_desc) > 400 then raise exception 'La descripción de un plan es muy larga (máximo 400 caracteres).'; end if;
    update private.subscription_plans set name = v_name, price = v_price, description = v_desc,
           is_active = coalesce((pl->>'is_active')::boolean, true), updated_at = now()
     where code = pl->>'code';
  end loop;
  if v_req and not exists (select 1 from private.subscription_plans where is_active and price is not null) then
    raise exception 'Para exigir plan, primero define el precio de al menos un plan activo.';
  end if;
  update private.revenue_settings set commission_percent = v_comm, featured_price_per_day = v_ppd, plan_required = v_req,
         payment_instructions = v_instr, updated_at = now(), updated_by = (select auth.uid()) where id;
  perform private.audit('revenue_settings_saved', 'settings', 'revenue',
    jsonb_build_object('commission_percent', v_comm, 'featured_price_per_day', v_ppd, 'plan_required', v_req,
                       'plans', (select jsonb_agg(jsonb_build_object('code', code, 'price', price, 'active', is_active)) from private.subscription_plans)));
  return public.admin_get_revenue_settings();
end; $$;

-- 11. Panel: cobros e ingresos --------------------------------------------------
create or replace function public.admin_list_charges(p_status text default 'pending', p_kind text default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.can_manage_finance() then raise exception 'Acceso solo para el superadministrador o finanzas.'; end if;
  return (select coalesce(jsonb_agg(private.charge_json(c) || jsonb_build_object('seller', s.business_name, 'seller_id', s.id)
                                    order by c.created_at desc), '[]'::jsonb)
          from (select * from private.seller_charges c2
                where (p_status is null or p_status = 'all' or c2.status = p_status)
                  and (p_kind is null or p_kind = '' or c2.kind = p_kind)
                order by c2.created_at desc limit 300) c
          join private.sellers s on s.id = c.seller_id);
end; $$;

create or replace function public.admin_revenue_summary()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_now timestamp := now() at time zone 'America/Santiago';
begin
  if not private.can_manage_finance() then raise exception 'Acceso solo para el superadministrador o finanzas.'; end if;
  return jsonb_build_object(
    'pending_total', (select coalesce(sum(amount), 0) from private.seller_charges where status = 'pending'),
    'pending_count', (select count(*) from private.seller_charges where status = 'pending'),
    'paid_month', (select coalesce(sum(amount), 0) from private.seller_charges where status = 'paid'
                   and date_trunc('month', paid_at at time zone 'America/Santiago') = date_trunc('month', v_now)),
    'paid_year', (select coalesce(sum(amount), 0) from private.seller_charges where status = 'paid'
                  and date_trunc('year', paid_at at time zone 'America/Santiago') = date_trunc('year', v_now)),
    'active_plans', (select count(distinct seller_id) from private.seller_subscriptions
                     where status = 'active' and starts_at <= now() and ends_at > now()),
    'active_featured', (select count(*) from private.sponsored_requests where status = 'active' and starts_at <= now() and ends_at > now()),
    'months', (select coalesce(jsonb_agg(m order by m->>'month' desc), '[]'::jsonb) from (
        select jsonb_build_object('month', to_char(date_trunc('month', paid_at at time zone 'America/Santiago'), 'YYYY-MM'),
          'subscription', coalesce(sum(amount) filter (where kind = 'subscription'), 0),
          'featured', coalesce(sum(amount) filter (where kind = 'featured'), 0),
          'commission', coalesce(sum(amount) filter (where kind = 'commission'), 0),
          'total', coalesce(sum(amount), 0)) m
        from private.seller_charges where status = 'paid' and paid_at > now() - interval '12 months'
        group by date_trunc('month', paid_at at time zone 'America/Santiago')) x),
    'sellers', (select coalesce(jsonb_agg(jsonb_build_object('seller_id', s.id, 'seller', s.business_name,
                  'has_plan', private.seller_has_plan(s.id), 'plan_until', private.seller_plan_until(s.id),
                  'plan_name', (select ss.plan_name from private.seller_subscriptions ss where ss.seller_id = s.id
                                and ss.status = 'active' and ss.starts_at <= now() and ss.ends_at > now() order by ss.ends_at desc limit 1),
                  'pending_plan', exists (select 1 from private.seller_subscriptions ss where ss.seller_id = s.id and ss.status = 'pending'),
                  'owed', (select coalesce(sum(c.amount), 0) from private.seller_charges c where c.seller_id = s.id and c.status = 'pending'))
                  order by s.business_name), '[]'::jsonb)
                from private.sellers s where s.status = 'active'));
end; $$;

create or replace function public.admin_mark_charge_paid(p_charge_id uuid, p_note text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c private.seller_charges; v_until timestamptz; v_msg text;
begin
  if not private.can_manage_finance() then raise exception 'Acceso solo para el superadministrador o finanzas.'; end if;
  select * into c from private.seller_charges where id = p_charge_id for update;
  if c.id is null then raise exception 'Cobro no encontrado.'; end if;
  if c.status <> 'pending' then raise exception 'Ese cobro ya está «%».', private.charge_status_label(c.status); end if;
  if c.kind = 'subscription' and c.subscription_id is not null then
    v_until := private.activate_subscription(c.subscription_id);
    v_msg := 'Plan activo hasta el ' || to_char(v_until at time zone 'America/Santiago', 'DD-MM-YYYY') || '.';
  elsif c.kind = 'featured' and c.sponsored_request_id is not null then
    if not exists (select 1 from private.sponsored_requests r join private.products p on p.id = r.product_id
                   where r.id = c.sponsored_request_id and p.status = 'approved') then
      raise exception 'El producto ya no está aprobado. Anula este cobro en vez de marcarlo pagado.';
    end if;
    v_until := private.activate_featured(c.sponsored_request_id);
    v_msg := 'Producto destacado hasta el ' || to_char(v_until at time zone 'America/Santiago', 'DD-MM-YYYY HH24:MI') || '.';
  else
    v_msg := 'Comisión registrada como pagada.';
  end if;
  update private.seller_charges set status = 'paid', paid_at = now(), marked_by = (select auth.uid()),
         note = coalesce(nullif(trim(coalesce(p_note, '')), ''), note) where id = c.id;
  perform private.audit('charge_paid', 'seller_charge', c.id::text,
    jsonb_build_object('code', c.code, 'kind', c.kind, 'amount', c.amount, 'note', nullif(trim(coalesce(p_note, '')), '')));
  return jsonb_build_object('code', c.code, 'message', v_msg);
end; $$;

create or replace function public.admin_cancel_charge(p_charge_id uuid, p_note text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c private.seller_charges; v_note text := nullif(trim(coalesce(p_note, '')), '');
begin
  if not private.can_manage_finance() then raise exception 'Acceso solo para el superadministrador o finanzas.'; end if;
  if v_note is null then raise exception 'Escribe el motivo de la anulación.'; end if;
  select * into c from private.seller_charges where id = p_charge_id for update;
  if c.id is null then raise exception 'Cobro no encontrado.'; end if;
  if c.status <> 'pending' then raise exception 'Solo se anulan cobros por pagar. Este está «%».', private.charge_status_label(c.status); end if;
  update private.seller_charges set status = 'cancelled', cancelled_at = now(), marked_by = (select auth.uid()), note = v_note where id = c.id;
  if c.subscription_id is not null then
    update private.seller_subscriptions set status = 'cancelled' where id = c.subscription_id and status = 'pending';
  end if;
  if c.sponsored_request_id is not null then
    update private.sponsored_requests set status = 'rejected', notes = v_note, reviewed_by = (select auth.uid()), reviewed_at = now()
     where id = c.sponsored_request_id and status = 'pending';
  end if;
  perform private.audit('charge_cancelled', 'seller_charge', c.id::text,
    jsonb_build_object('code', c.code, 'kind', c.kind, 'amount', c.amount, 'note', v_note));
  return jsonb_build_object('code', c.code, 'message', 'Cobro ' || c.code || ' anulado.');
end; $$;

-- Plan sin costo (por ejemplo, la tienda propia de Paw Mart o un período de prueba).
create or replace function public.admin_grant_plan(p_seller_id uuid, p_plan_code text, p_note text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare p private.subscription_plans; v_sub uuid; v_until timestamptz; v_note text := nullif(trim(coalesce(p_note, '')), '');
begin
  if not private.can_manage_finance() then raise exception 'Acceso solo para el superadministrador o finanzas.'; end if;
  if v_note is null then raise exception 'Escribe el motivo (queda en la auditoría).'; end if;
  if not exists (select 1 from private.sellers where id = p_seller_id and status = 'active') then
    raise exception 'Ese vendedor no está activo.';
  end if;
  select * into p from private.subscription_plans where code = p_plan_code;
  if p.code is null then raise exception 'Plan no encontrado.'; end if;
  insert into private.seller_subscriptions (seller_id, plan_code, plan_name, months, price, granted)
  values (p_seller_id, p.code, p.name || ' (sin costo)', p.months, 0, true) returning id into v_sub;
  v_until := private.activate_subscription(v_sub);
  perform private.audit('plan_granted', 'seller', p_seller_id::text, jsonb_build_object('plan', p.code, 'note', v_note));
  return jsonb_build_object('message', 'Plan sin costo activo hasta el ' || to_char(v_until at time zone 'America/Santiago', 'DD-MM-YYYY') || '.');
end; $$;

-- 12. Panel: destacados ----------------------------------------------------
create or replace function public.admin_list_featured(p_filter text default 'current')
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.can_manage_finance() then raise exception 'Acceso solo para el superadministrador o finanzas.'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'product', p.name, 'product_id', p.id,
            'product_status', private.label('product', p.status), 'seller', s.business_name, 'days', r.days,
            'price', r.price, 'status', r.status, 'status_label', private.featured_label(r.status, r.starts_at, r.ends_at),
            'live', (r.status = 'active' and r.starts_at <= now() and r.ends_at > now()),
            'starts_at', r.starts_at, 'ends_at', r.ends_at, 'created_at', r.created_at, 'notes', r.notes,
            'charge_id', (select c.id from private.seller_charges c where c.sponsored_request_id = r.id order by c.created_at desc limit 1),
            'charge_code', (select c.code from private.seller_charges c where c.sponsored_request_id = r.id order by c.created_at desc limit 1))
          order by r.created_at desc), '[]'::jsonb)
          from private.sponsored_requests r join private.products p on p.id = r.product_id join private.sellers s on s.id = r.seller_id
          where case coalesce(p_filter, 'current')
                  when 'current' then r.status = 'pending' or (r.status = 'active' and r.ends_at > now())
                  when 'past' then r.status in ('rejected','finished','cancelled','approved') or (r.status = 'active' and r.ends_at <= now())
                  else true end);
end; $$;

create or replace function public.admin_end_featured(p_id uuid, p_note text)
returns text language plpgsql security definer set search_path = '' as $$
declare v_note text := nullif(trim(coalesce(p_note, '')), ''); v_ok uuid;
begin
  if not private.can_manage_finance() then raise exception 'Acceso solo para el superadministrador o finanzas.'; end if;
  if v_note is null then raise exception 'Escribe el motivo.'; end if;
  update private.sponsored_requests set status = 'finished', ends_at = least(coalesce(ends_at, now()), now()), notes = v_note,
         reviewed_by = (select auth.uid()), reviewed_at = now()
   where id = p_id and status = 'active' and ends_at > now() returning id into v_ok;
  if v_ok is null then raise exception 'Ese destacado no está vigente.'; end if;
  perform private.audit('featured_ended', 'sponsored_request', p_id::text, jsonb_build_object('note', v_note));
  return 'Destacado terminado. Si corresponde devolver dinero, hazlo por fuera de Paw Mart.';
end; $$;

-- 13. Permisos ---------------------------------------------------------------
do $$
declare f text;
begin
  foreach f in array array[
    'get_my_plan()', 'request_my_plan(text)', 'cancel_my_plan_request()', 'request_sponsorship(uuid,integer)',
    'list_my_sponsorship_requests()', 'cancel_my_sponsorship_request(uuid)', 'list_my_products()',
    'admin_get_revenue_settings()', 'admin_save_revenue_settings(jsonb)', 'admin_list_charges(text,text)',
    'admin_revenue_summary()', 'admin_mark_charge_paid(uuid,text)', 'admin_cancel_charge(uuid,text)',
    'admin_grant_plan(uuid,text,text)', 'admin_list_featured(text)', 'admin_end_featured(uuid,text)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
  execute 'revoke all on function public.list_products() from public, anon, authenticated';
  execute 'grant execute on function public.list_products() to anon, authenticated';
  foreach f in array array[
    'can_manage_finance()', 'seller_plan_until(uuid)', 'seller_has_plan(uuid)', 'product_featured_now(uuid)',
    'charge_kind_label(text)', 'charge_status_label(text)', 'featured_label(text,timestamptz,timestamptz)',
    'charge_json(private.seller_charges)', 'activate_subscription(uuid)', 'activate_featured(uuid)',
    'order_commission_charges()'] loop
    execute format('revoke all on function private.%s from public, anon, authenticated', f);
  end loop;
end $$;
