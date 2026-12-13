-- Paw Mart: compra como invitado con RUT, despacho por vendedor y seguimiento.
-- Solo agrega tablas, columnas y funciones. No borra ni reescribe datos.
-- Decisiones de Ángelo: compra como invitado permitida; RUT siempre obligatorio
-- y con dígito verificador; un RUT por cuenta; cada vendedor define costo de
-- despacho y regiones; el vendedor agrega empresa de transporte y número de
-- seguimiento; el comprador ve los cambios en «Mis pedidos».

-- 1. RUT chileno ------------------------------------------------------
-- Devuelve el RUT normalizado (12345678-5) o null si no es válido.
create or replace function private.normalize_rut(p_rut text)
returns text language plpgsql immutable set search_path = '' as $$
declare v text := upper(regexp_replace(coalesce(p_rut, ''), '[^0-9kK]', '', 'g'));
        body text; dv text; s int := 0; m int := 2; r int; expected text;
begin
  if char_length(v) < 8 or char_length(v) > 9 then return null; end if;
  body := left(v, char_length(v) - 1); dv := right(v, 1);
  if body !~ '^[0-9]+$' then return null; end if;
  for i in reverse char_length(body)..1 loop
    s := s + substr(body, i, 1)::int * m;
    m := case when m = 7 then 2 else m + 1 end;
  end loop;
  r := 11 - (s % 11);
  expected := case r when 11 then '0' when 10 then 'K' else r::text end;
  if dv <> expected then return null; end if;
  return ltrim(body, '0') || '-' || dv;
end; $$;

create or replace function private.region_list()
returns text[] language sql immutable set search_path = '' as $$
  select array['Arica y Parinacota','Tarapacá','Antofagasta','Atacama','Coquimbo','Valparaíso',
               'Metropolitana','O''Higgins','Maule','Ñuble','Biobío','La Araucanía','Los Ríos',
               'Los Lagos','Aysén','Magallanes']::text[];
$$;

-- 2. Columnas nuevas (todas opcionales o con valor por defecto) ------
alter table private.customers add column if not exists rut text;
create unique index if not exists customers_rut_unique on private.customers (rut) where rut is not null;

alter table private.sellers add column if not exists shipping_configured boolean not null default false;
alter table private.sellers add column if not exists shipping_regions text[] not null default '{}';
alter table private.sellers add column if not exists shipping_cost numeric not null default 0;
alter table private.sellers add column if not exists free_shipping_over numeric;
alter table private.sellers add column if not exists shipping_days text;
do $$ begin
  alter table private.sellers add constraint sellers_shipping_cost_ok check (shipping_cost >= 0 and shipping_cost <= 1000000);
exception when duplicate_object then null; end $$;

alter table private.orders add column if not exists buyer_rut text;
alter table private.orders add column if not exists buyer_name text;
alter table private.orders add column if not exists buyer_email text;
alter table private.orders add column if not exists buyer_phone text;
alter table private.orders add column if not exists is_guest boolean not null default false;
create index if not exists orders_buyer_email_idx on private.orders (lower(buyer_email));

-- 3. Despacho por vendedor dentro de un pedido ------------------------
create table if not exists private.order_shipments (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references private.orders(id) on delete cascade,
  seller_id uuid references private.sellers(id) on delete set null,
  seller_name_snapshot text not null,
  shipping_cost numeric not null default 0,
  cost_pending boolean not null default false,
  status text not null default 'pending' check (status in ('pending','preparing','shipped','delivered','cancelled')),
  courier text check (courier is null or char_length(courier) <= 60),
  tracking_number text check (tracking_number is null or char_length(tracking_number) <= 80),
  shipped_at timestamptz,
  delivered_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (order_id, seller_id)
);
alter table private.order_shipments enable row level security;
create index if not exists order_shipments_seller_idx on private.order_shipments (seller_id);
drop trigger if exists order_shipments_touch on private.order_shipments;
create trigger order_shipments_touch before update on private.order_shipments
  for each row execute function private.touch_updated_at();

create or replace function private.shipment_label(p_status text)
returns text language sql immutable set search_path = '' as $$
  select case p_status when 'pending' then 'Esperando pago' when 'preparing' then 'En preparación'
    when 'shipped' then 'Enviado' when 'delivered' then 'Entregado' when 'cancelled' then 'Cancelado' end;
$$;

create or replace function private.order_shipments_json(p_order uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'seller', s.seller_name_snapshot, 'shipping_cost', s.shipping_cost, 'cost_pending', s.cost_pending,
           'status', s.status, 'status_label', private.shipment_label(s.status),
           'courier', s.courier, 'tracking_number', s.tracking_number,
           'shipped_at', s.shipped_at, 'delivered_at', s.delivered_at) order by s.seller_name_snapshot), '[]'::jsonb)
  from private.order_shipments s where s.order_id = p_order;
$$;

-- 4. Cotizar despacho (antes de pagar, con o sin sesión) -------------
create or replace function public.list_regions()
returns jsonb language sql immutable security definer set search_path = '' as $$
  select to_jsonb(private.region_list());
$$;

create or replace function public.quote_shipping(p_items jsonb, p_region text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_out jsonb := '[]'::jsonb; v_ship numeric := 0; v_sub numeric := 0; r record; v_ok boolean := true;
begin
  if p_region is null or not (p_region = any(private.region_list())) then raise exception 'Elige una región de despacho.'; end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 or jsonb_array_length(p_items) > 50 then
    raise exception 'Tu canasta está vacía.';
  end if;
  for r in
    select s.id, s.business_name, s.shipping_configured, s.shipping_regions, s.shipping_cost, s.free_shipping_over, s.shipping_days,
           sum(p.price * least(greatest((e->>'quantity')::int, 1), 99)) as subtotal
      from jsonb_array_elements(p_items) e
      join private.products p on p.id = (e->>'product_id')::uuid and p.status = 'approved'
      join private.sellers s on s.id = p.seller_id and s.status = 'active'
     group by s.id
  loop
    declare v_ships boolean := not r.shipping_configured or p_region = any(r.shipping_regions);
            v_cost numeric := case when not r.shipping_configured then 0
                                   when r.free_shipping_over is not null and r.subtotal >= r.free_shipping_over then 0
                                   else r.shipping_cost end;
    begin
      if not v_ships then v_ok := false; end if;
      v_sub := v_sub + r.subtotal;
      if v_ships then v_ship := v_ship + v_cost; end if;
      v_out := v_out || jsonb_build_object('seller', r.business_name, 'subtotal', r.subtotal, 'ships', v_ships,
        'shipping_cost', case when v_ships then v_cost end, 'cost_pending', not r.shipping_configured,
        'free_shipping_over', r.free_shipping_over, 'shipping_days', r.shipping_days);
    end;
  end loop;
  return jsonb_build_object('sellers', v_out, 'subtotal', v_sub, 'shipping', v_ship, 'total', v_sub + v_ship, 'all_ship', v_ok);
end; $$;

-- 5. Crear pedido con datos de despacho (con o sin sesión) ------------
create or replace function public.create_order_checkout(p_items jsonb, p_buyer jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); v_my_seller uuid := private.current_seller_id();
        v_rut text := private.normalize_rut(p_buyer->>'rut');
        v_name text := nullif(trim(p_buyer->>'name'), ''); v_email text := lower(trim(coalesce(p_buyer->>'email', '')));
        v_phone text := nullif(trim(p_buyer->>'phone'), ''); v_region text := p_buyer->>'region';
        v_commune text := nullif(trim(p_buyer->>'commune'), ''); v_address text := nullif(trim(p_buyer->>'address'), '');
        v_notes text := nullif(trim(coalesce(p_buyer->>'notes', '')), '');
        v_order uuid; v_code text; v_sub numeric := 0; v_ship numeric := 0; it record; p private.products; s record; v_owner uuid;
begin
  if v_rut is null then raise exception 'Revisa tu RUT: el dígito verificador no coincide.'; end if;
  if v_name is null or char_length(v_name) > 120 then raise exception 'Escribe tu nombre completo.'; end if;
  if v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or char_length(v_email) > 254 then raise exception 'Revisa tu correo electrónico.'; end if;
  if v_phone is null or char_length(v_phone) > 30 then raise exception 'Escribe un teléfono de contacto.'; end if;
  if v_region is null or not (v_region = any(private.region_list())) then raise exception 'Elige una región de despacho.'; end if;
  if v_commune is null or char_length(v_commune) > 80 then raise exception 'Escribe tu comuna.'; end if;
  if v_address is null or char_length(v_address) > 200 then raise exception 'Escribe la dirección de despacho.'; end if;
  if char_length(coalesce(v_notes, '')) > 300 then raise exception 'La nota de despacho es muy larga.'; end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 or jsonb_array_length(p_items) > 50 then
    raise exception 'Tu canasta está vacía.';
  end if;

  if v_uid is not null then
    select user_id into v_owner from private.customers where rut = v_rut;
    if v_owner is not null and v_owner <> v_uid then
      raise exception 'Ese RUT ya está asociado a otra cuenta de Paw Mart.';
    end if;
    if (select count(*) from private.orders where customer_user_id = v_uid and created_at > now() - interval '1 hour') >= 20 then
      raise exception 'Registraste muchos pedidos seguidos. Inténtalo más tarde.';
    end if;
    insert into private.customers (user_id, email, full_name, phone)
    values (v_uid, coalesce((select auth.jwt() ->> 'email'), v_email), v_name, v_phone)
    on conflict (user_id) do nothing;
    update private.customers set rut = coalesce(rut, v_rut),
           full_name = coalesce(nullif(full_name, ''), v_name), phone = coalesce(nullif(phone, ''), v_phone)
     where user_id = v_uid;
    if (select rut from private.customers where user_id = v_uid) <> v_rut then
      raise exception 'Usa el RUT registrado en tu cuenta.';
    end if;
  else
    if (select count(*) from private.orders where (buyer_rut = v_rut or lower(buyer_email) = v_email)
          and created_at > now() - interval '1 hour') >= 5 then
      raise exception 'Registraste varios pedidos seguidos. Inténtalo más tarde.';
    end if;
  end if;

  v_code := private.random_code('PM-');
  insert into private.orders (customer_user_id, order_number, buyer_rut, buyer_name, buyer_email, buyer_phone, is_guest, shipping_data)
  values (v_uid, v_code, v_rut, v_name, v_email, v_phone, v_uid is null,
          jsonb_build_object('region', v_region, 'commune', v_commune, 'address', v_address, 'notes', v_notes))
  returning id into v_order;

  for it in select (e->>'product_id')::uuid as product_id, sum((e->>'quantity')::int)::int as qty
            from jsonb_array_elements(p_items) e group by 1 loop
    if it.qty is null or it.qty < 1 or it.qty > 99 then raise exception 'Cantidad no válida.'; end if;
    select pr.* into p from private.products pr join private.sellers sl on sl.id = pr.seller_id and sl.status = 'active'
     where pr.id = it.product_id and pr.status = 'approved'
       and (pr.expiration_date is null or pr.expiration_date >= (now() at time zone 'America/Santiago')::date);
    if p.id is null then raise exception 'Uno de los productos ya no está disponible. Actualiza la página.'; end if;
    if v_my_seller is not null and p.seller_id = v_my_seller then
      raise exception 'No puedes comprar tus propios productos (%). Quítalo de la canasta.', p.name;
    end if;
    if p.stock < it.qty then raise exception 'No hay stock suficiente de %.', p.name; end if;
    insert into private.order_items (order_id, product_id, seller_id, product_name_snapshot, quantity, unit_price, line_total)
    values (v_order, p.id, p.seller_id, p.name, it.qty, p.price, p.price * it.qty);
    v_sub := v_sub + p.price * it.qty;
    p := null;
  end loop;

  for s in select sl.id, sl.business_name, sl.shipping_configured, sl.shipping_regions, sl.shipping_cost, sl.free_shipping_over,
                  sum(i.line_total) as subtotal
             from private.order_items i join private.sellers sl on sl.id = i.seller_id
            where i.order_id = v_order group by sl.id loop
    if s.shipping_configured and not (v_region = any(s.shipping_regions)) then
      raise exception '% no despacha a la región %. Quita sus productos o elige otra dirección.', s.business_name, v_region;
    end if;
    insert into private.order_shipments (order_id, seller_id, seller_name_snapshot, shipping_cost, cost_pending)
    values (v_order, s.id, s.business_name,
            case when not s.shipping_configured then 0
                 when s.free_shipping_over is not null and s.subtotal >= s.free_shipping_over then 0
                 else s.shipping_cost end,
            not s.shipping_configured);
  end loop;
  select coalesce(sum(shipping_cost), 0) into v_ship from private.order_shipments where order_id = v_order;
  update private.orders set subtotal = v_sub, shipping_total = v_ship, total = v_sub + v_ship where id = v_order;
  perform private.audit('order_created', 'order', v_order::text, jsonb_build_object('code', v_code, 'guest', v_uid is null));
  return jsonb_build_object('code', v_code, 'subtotal', v_sub, 'shipping', v_ship, 'total', v_sub + v_ship, 'guest', v_uid is null);
end; $$;

-- 6. Seguir un pedido como invitado (código + correo) ----------------
create or replace function public.track_order(p_code text, p_email text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare o private.orders;
begin
  select * into o from private.orders
   where order_number = upper(trim(coalesce(p_code, ''))) and lower(buyer_email) = lower(trim(coalesce(p_email, '')));
  if o.id is null then raise exception 'No encontramos un pedido con ese código y correo.'; end if;
  return jsonb_build_object('code', o.order_number, 'status', private.label('order', o.status), 'created_at', o.created_at,
    'subtotal', o.subtotal, 'shipping', o.shipping_total, 'total', o.total,
    'region', o.shipping_data->>'region', 'commune', o.shipping_data->>'commune',
    'items', (select coalesce(jsonb_agg(jsonb_build_object('product_name', i.product_name_snapshot,
               'quantity', i.quantity, 'unit_price', i.unit_price)), '[]'::jsonb) from private.order_items i where i.order_id = o.id),
    'shipments', private.order_shipments_json(o.id));
end; $$;

-- 7. «Mis pedidos» con despacho y seguimiento ------------------------
create or replace function public.list_my_orders()
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'code', o.order_number, 'status', private.label('order', o.status), 'total', o.total,
           'subtotal', o.subtotal, 'shipping', o.shipping_total, 'created_at', o.created_at,
           'region', o.shipping_data->>'region', 'commune', o.shipping_data->>'commune', 'address', o.shipping_data->>'address',
           'items', (select coalesce(jsonb_agg(jsonb_build_object('product_name', i.product_name_snapshot,
                       'quantity', i.quantity, 'unit_price', i.unit_price)), '[]'::jsonb)
                     from private.order_items i where i.order_id = o.id),
           'shipments', private.order_shipments_json(o.id))
         order by o.created_at desc), '[]'::jsonb)
  from private.orders o where o.customer_user_id = (select auth.uid());
$$;

-- 8. Vendedor: configurar despacho y registrar envíos ----------------
create or replace function public.get_my_shipping_settings()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare s private.sellers;
begin
  select * into s from private.sellers where id = private.current_seller_id();
  if s.id is null then raise exception 'Solo los vendedores aprobados pueden configurar despachos.'; end if;
  return jsonb_build_object('configured', s.shipping_configured, 'regions', to_jsonb(s.shipping_regions),
    'cost', s.shipping_cost, 'free_over', s.free_shipping_over, 'days', s.shipping_days,
    'all_regions', to_jsonb(private.region_list()));
end; $$;

create or replace function public.save_my_shipping_settings(p_regions text[], p_cost numeric, p_free_over numeric, p_days text)
returns text language plpgsql security definer set search_path = '' as $$
declare v_seller uuid := private.current_seller_id(); v_regions text[];
begin
  if v_seller is null then raise exception 'Solo los vendedores aprobados pueden configurar despachos.'; end if;
  select coalesce(array_agg(r order by array_position(private.region_list(), r)), '{}') into v_regions
    from (select distinct unnest(coalesce(p_regions, '{}')) r) x where r = any(private.region_list());
  if cardinality(v_regions) = 0 then raise exception 'Elige al menos una región a la que despachas.'; end if;
  if cardinality(v_regions) <> cardinality(array(select distinct unnest(coalesce(p_regions, '{}')))) then
    raise exception 'Una de las regiones no es válida.';
  end if;
  if p_cost is null or p_cost < 0 or p_cost > 1000000 then raise exception 'Revisa el costo de despacho.'; end if;
  if p_free_over is not null and (p_free_over < 1 or p_free_over > 100000000) then raise exception 'Revisa el monto para despacho gratis.'; end if;
  if char_length(coalesce(p_days, '')) > 80 then raise exception 'El plazo de despacho es muy largo.'; end if;
  update private.sellers set shipping_configured = true, shipping_regions = v_regions, shipping_cost = round(p_cost),
         free_shipping_over = round(p_free_over), shipping_days = nullif(trim(coalesce(p_days, '')), '')
   where id = v_seller;
  perform private.audit('seller_shipping_saved', 'seller', v_seller::text,
    jsonb_build_object('regions', v_regions, 'cost', p_cost, 'free_over', p_free_over));
  return 'Despacho guardado.';
end; $$;

create or replace function public.list_my_sales()
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(x.j order by x.created_at desc), '[]'::jsonb) from (
    select o.created_at, jsonb_build_object(
      'code', o.order_number, 'created_at', o.created_at,
      'status', o.status, 'status_label', private.label('order', o.status),
      'buyer_name', case when o.status in ('paid','processing','dispatched','delivered') then o.buyer_name end,
      'buyer_phone', case when o.status in ('paid','processing','dispatched','delivered') then o.buyer_phone end,
      'region', o.shipping_data->>'region', 'commune', o.shipping_data->>'commune',
      'address', case when o.status in ('paid','processing','dispatched','delivered') then o.shipping_data->>'address' end,
      'notes', case when o.status in ('paid','processing','dispatched','delivered') then o.shipping_data->>'notes' end,
      'items', (select coalesce(jsonb_agg(jsonb_build_object('product_name', i.product_name_snapshot, 'quantity', i.quantity,
                  'unit_price', i.unit_price, 'line_total', i.line_total) order by i.product_name_snapshot), '[]'::jsonb)
                from private.order_items i where i.order_id = o.id and i.seller_id = sh.seller_id),
      'shipment', jsonb_build_object('status', sh.status, 'status_label', private.shipment_label(sh.status),
                  'shipping_cost', sh.shipping_cost, 'cost_pending', sh.cost_pending,
                  'courier', sh.courier, 'tracking_number', sh.tracking_number)) j
    from private.order_shipments sh join private.orders o on o.id = sh.order_id
    where sh.seller_id = private.current_seller_id()
    union all
    -- pedidos antiguos (antes de este cambio) que no tienen despacho registrado
    select o.created_at, jsonb_build_object(
      'code', o.order_number, 'created_at', o.created_at, 'status', o.status, 'status_label', private.label('order', o.status),
      'items', jsonb_agg(jsonb_build_object('product_name', i.product_name_snapshot, 'quantity', i.quantity,
                  'unit_price', i.unit_price, 'line_total', i.line_total)), 'shipment', null)
    from private.order_items i join private.orders o on o.id = i.order_id
    where i.seller_id = private.current_seller_id()
      and not exists (select 1 from private.order_shipments sh where sh.order_id = o.id and sh.seller_id = i.seller_id)
    group by o.id
  ) x;
$$;

create or replace function public.seller_update_shipment(p_code text, p_status text, p_courier text, p_tracking text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_seller uuid := private.current_seller_id(); o private.orders; sh private.order_shipments;
        v_courier text := nullif(trim(coalesce(p_courier, '')), ''); v_tracking text := nullif(trim(coalesce(p_tracking, '')), '');
begin
  if v_seller is null then raise exception 'Solo los vendedores aprobados pueden actualizar despachos.'; end if;
  select * into o from private.orders where order_number = upper(trim(coalesce(p_code, ''))) for update;
  select * into sh from private.order_shipments where order_id = o.id and seller_id = v_seller for update;
  if sh.id is null then raise exception 'No encontramos ese pedido entre tus ventas.'; end if;
  if o.status not in ('paid','processing','dispatched') then
    raise exception 'Solo puedes preparar o enviar pedidos pagados (este está «%»).', private.label('order', o.status);
  end if;
  if not ((sh.status in ('pending','preparing') and p_status in ('preparing','shipped'))
       or (sh.status = 'shipped' and p_status in ('shipped','delivered'))) then
    raise exception 'Ese cambio de estado no es posible desde «%».', private.shipment_label(sh.status);
  end if;
  if p_status = 'shipped' and (v_courier is null or v_tracking is null) then
    raise exception 'Para marcarlo como enviado, indica la empresa de transporte y el número de seguimiento.';
  end if;
  if char_length(coalesce(v_courier, '')) > 60 or char_length(coalesce(v_tracking, '')) > 80 then
    raise exception 'La empresa o el número de seguimiento son muy largos.';
  end if;
  update private.order_shipments set status = p_status,
         courier = coalesce(v_courier, courier), tracking_number = coalesce(v_tracking, tracking_number),
         shipped_at = case when p_status = 'shipped' then coalesce(shipped_at, now()) else shipped_at end,
         delivered_at = case when p_status = 'delivered' then now() else delivered_at end
   where id = sh.id;
  -- El pedido avanza solo cuando todos sus vendedores avanzan.
  if o.status = 'paid' then update private.orders set status = 'processing' where id = o.id; end if;
  if not exists (select 1 from private.order_shipments where order_id = o.id and status in ('pending','preparing')) then
    update private.orders set status = 'dispatched' where id = o.id and status in ('paid','processing');
  end if;
  if not exists (select 1 from private.order_shipments where order_id = o.id and status <> 'delivered') then
    update private.orders set status = 'delivered' where id = o.id and status = 'dispatched';
  end if;
  perform private.audit('shipment_' || p_status, 'order', o.id::text,
    jsonb_build_object('code', o.order_number, 'seller', v_seller, 'courier', v_courier, 'tracking', v_tracking));
  return jsonb_build_object('code', o.order_number, 'status', p_status, 'status_label', private.shipment_label(p_status));
end; $$;

-- 9. Al cancelar un pedido, sus despachos también quedan cancelados ---
create or replace function private.cancel_shipments_on_order_cancel()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status in ('cancelled','refunded') and old.status is distinct from new.status then
    update private.order_shipments set status = 'cancelled' where order_id = new.id and status <> 'delivered';
  end if;
  return new;
end; $$;
drop trigger if exists orders_cancel_shipments on private.orders;
create trigger orders_cancel_shipments after update of status on private.orders
  for each row execute function private.cancel_shipments_on_order_cancel();

-- 10. Panel del administrador: datos del comprador y despachos -------
create or replace function public.admin_order_detail(p_code text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare o private.orders;
begin
  if not private.is_admin() then raise exception 'Solo el administrador puede ver este pedido.'; end if;
  select * into o from private.orders where order_number = upper(trim(coalesce(p_code, '')));
  if o.id is null then raise exception 'No encontramos ese pedido.'; end if;
  return jsonb_build_object('code', o.order_number, 'status', o.status, 'status_label', private.label('order', o.status),
    'guest', o.is_guest, 'buyer_name', o.buyer_name, 'buyer_rut', o.buyer_rut, 'buyer_email', o.buyer_email,
    'buyer_phone', o.buyer_phone, 'shipping_data', o.shipping_data,
    'subtotal', o.subtotal, 'shipping', o.shipping_total, 'total', o.total,
    'shipments', private.order_shipments_json(o.id));
end; $$;

-- 10b. Lista de pedidos del administrador con invitado, RUT y despachos
create or replace function public.admin_list_orders(p_status text default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_admin() then raise exception 'Acceso solo para administradores.'; end if;
  if p_status is not null and p_status not in ('pending','paid','processing','dispatched','delivered','cancelled','refunded') then
    raise exception 'Estado no válido.';
  end if;
  return (
    select coalesce(jsonb_agg(x.o order by x.created_at desc), '[]'::jsonb)
    from (
      select o.created_at, jsonb_build_object(
        'id', o.id, 'code', o.order_number, 'created_at', o.created_at, 'updated_at', o.updated_at,
        'status', o.status, 'status_label', private.label('order', o.status),
        'payment_status', o.payment_status, 'total', o.total, 'subtotal', o.subtotal, 'shipping_total', o.shipping_total,
        'guest', o.is_guest, 'buyer_rut', o.buyer_rut,
        'buyer_name', coalesce(o.buyer_name, c.full_name), 'buyer_email', coalesce(o.buyer_email, c.email, u.email),
        'buyer_phone', coalesce(o.buyer_phone, c.phone), 'shipping_data', o.shipping_data,
        'shipments', private.order_shipments_json(o.id),
        'items', (select coalesce(jsonb_agg(jsonb_build_object(
                    'product_name', i.product_name_snapshot, 'quantity', i.quantity,
                    'unit_price', i.unit_price, 'line_total', i.line_total,
                    'seller_name', s.business_name) order by i.product_name_snapshot), '[]'::jsonb)
                  from private.order_items i left join private.sellers s on s.id = i.seller_id
                  where i.order_id = o.id)) as o
      from private.orders o
      left join private.customers c on c.user_id = o.customer_user_id
      left join auth.users u on u.id = o.customer_user_id
      where p_status is null or o.status = p_status
      order by o.created_at desc
      limit 300
    ) x);
end; $$;

-- 11. Perfil: el comprador guarda su RUT (único por cuenta) ----------
create or replace function public.save_my_rut(p_rut text)
returns text language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); v_rut text := private.normalize_rut(p_rut); v_cur text; v_owner uuid;
begin
  if v_uid is null then raise exception 'Inicia sesión para guardar tu RUT.'; end if;
  if v_rut is null then raise exception 'Revisa tu RUT: el dígito verificador no coincide.'; end if;
  select user_id into v_owner from private.customers where rut = v_rut;
  if v_owner is not null and v_owner <> v_uid then raise exception 'Ese RUT ya está asociado a otra cuenta de Paw Mart.'; end if;
  insert into private.customers (user_id, email) values (v_uid, (select auth.jwt() ->> 'email')) on conflict (user_id) do nothing;
  select rut into v_cur from private.customers where user_id = v_uid;
  if v_cur is not null and v_cur <> v_rut then
    raise exception 'Tu cuenta ya tiene un RUT registrado. Si necesitas cambiarlo, escríbenos desde el Centro de ayuda.';
  end if;
  update private.customers set rut = v_rut where user_id = v_uid;
  return v_rut;
end; $$;

create or replace function public.get_my_rut()
returns text language sql stable security definer set search_path = '' as $$
  select rut from private.customers where user_id = (select auth.uid());
$$;

-- 12. Permisos -------------------------------------------------------
revoke all on function private.normalize_rut(text) from public, anon, authenticated;
revoke all on function private.region_list() from public, anon, authenticated;
revoke all on function private.shipment_label(text) from public, anon, authenticated;
revoke all on function private.order_shipments_json(uuid) from public, anon, authenticated;
revoke all on function private.cancel_shipments_on_order_cancel() from public, anon, authenticated;
do $$ declare f text; begin
  foreach f in array array['list_regions()', 'quote_shipping(jsonb,text)', 'create_order_checkout(jsonb,jsonb)', 'track_order(text,text)',
    'list_my_orders()', 'get_my_shipping_settings()', 'save_my_shipping_settings(text[],numeric,numeric,text)',
    'list_my_sales()', 'seller_update_shipment(text,text,text,text)', 'admin_list_orders(text)', 'admin_order_detail(text)', 'save_my_rut(text)', 'get_my_rut()'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
grant execute on function public.list_regions() to anon;
grant execute on function public.quote_shipping(jsonb, text) to anon;
grant execute on function public.create_order_checkout(jsonb, jsonb) to anon;
grant execute on function public.track_order(text, text) to anon;
