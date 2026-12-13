-- =====================================================================
-- Paw Mart · Arreglo provisorio de pago y despacho (hasta conectar Webpay).
-- Solo agrega tablas, columnas, espacios de archivos, reglas y funciones.
-- No borra ni reescribe datos.
-- Decisiones de Ángelo (13-12-2026):
--  - El comprador paga por transferencia directa a la cuenta de Paw Mart.
--    Los datos de la cuenta y la imagen del QR los escribe y sube Ángelo
--    en el panel («Datos para transferencia»); nadie más los define.
--  - Única opción de entrega: «Despacho en Talca» por $3.000. Paw Mart
--    retira el producto en la tienda vendedora (lo paga ahí) y lo entrega.
--  - El pedido queda «Pendiente de pago» hasta que Ángelo confirma en el
--    panel que llegó la transferencia.
--  - El comprador puede subir el comprobante (opcional).
--  - Al retirar, Paw Mart le paga al vendedor el precio de venta menos la
--    comisión de Paw Mart; el vendedor lo ve al publicar y en cada venta.
--  - Tarifas iniciales (se pueden cambiar en «Tarifas y planes»): 2 meses
--    gratis para cada vendedor; plan mensual $5.990; destacado (banner)
--    $9.990 por 30 días ($333 por día); comisión 10 % del precio de venta;
--    despacho $3.000 en todo Talca.
-- =====================================================================

-- 1. Configuración de pago y despacho (una sola fila) -----------------
create table if not exists private.payment_settings (
  id boolean primary key default true check (id),
  transfer_details text check (transfer_details is null or char_length(transfer_details) <= 800),
  qr_path text check (qr_path is null or char_length(qr_path) <= 200),
  local_delivery boolean not null default true,
  delivery_fee numeric(12,0) not null default 3000 check (delivery_fee >= 0 and delivery_fee <= 100000),
  delivery_commune text not null default 'Talca' check (char_length(delivery_commune) between 2 and 80),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id) on delete set null
);
alter table private.payment_settings enable row level security;
insert into private.payment_settings (id) values (true) on conflict (id) do nothing;

-- 2. Columnas nuevas del pedido ----------------------------------------
alter table private.orders add column if not exists delivery_mode text check (delivery_mode is null or delivery_mode in ('talca'));
alter table private.orders add column if not exists payment_method text check (payment_method is null or payment_method in ('transfer'));
alter table private.orders add column if not exists receipt_paths text[] not null default '{}';
alter table private.orders add column if not exists receipt_uploaded_at timestamptz;

-- 3. Espacios de archivos ------------------------------------------------
-- QR de pago: público (lo ve cualquiera en el checkout); solo el administrador lo sube o borra.
-- Comprobantes: privados; los ve el comprador dueño del pedido y el administrador.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('payment-qr', 'payment-qr', true, 2097152, array['image/jpeg','image/png','image/webp']),
       ('payment-receipts', 'payment-receipts', false, 5242880, array['image/jpeg','image/png','image/webp','application/pdf'])
on conflict (id) do update set public = excluded.public, file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

create or replace function public.can_manage_payment_qr()
returns boolean language sql stable security definer set search_path = '' as $$
  select (select auth.uid()) is not null and private.can_manage_finance();
$$;

create or replace function public.can_read_payment_receipt(p_name text)
returns boolean language sql stable security definer set search_path = '' as $$
  select (select auth.uid()) is not null and (
    (storage.foldername(p_name))[1] = (select auth.uid())::text or private.is_admin());
$$;

create or replace function public.payment_receipt_in_use(p_name text)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from private.orders o where p_name = any(o.receipt_paths));
$$;

drop policy if exists "paw_mart_qr_insert_admin" on storage.objects;
drop policy if exists "paw_mart_qr_delete_admin" on storage.objects;
drop policy if exists "paw_mart_receipts_insert_own" on storage.objects;
drop policy if exists "paw_mart_receipts_select" on storage.objects;
drop policy if exists "paw_mart_receipts_delete_unused" on storage.objects;

create policy "paw_mart_qr_insert_admin" on storage.objects for insert to authenticated
  with check (bucket_id = 'payment-qr' and (select public.can_manage_payment_qr())
    and array_length(storage.foldername(name), 1) is null
    and lower(storage.extension(name)) in ('jpg','jpeg','png','webp'));
create policy "paw_mart_qr_delete_admin" on storage.objects for delete to authenticated
  using (bucket_id = 'payment-qr' and (select public.can_manage_payment_qr()));

create policy "paw_mart_receipts_insert_own" on storage.objects for insert to authenticated
  with check (bucket_id = 'payment-receipts'
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and array_length(storage.foldername(name), 1) = 1
    and lower(storage.extension(name)) in ('jpg','jpeg','png','webp','pdf'));
create policy "paw_mart_receipts_select" on storage.objects for select to authenticated
  using (bucket_id = 'payment-receipts' and (select public.can_read_payment_receipt(name)));
create policy "paw_mart_receipts_delete_unused" on storage.objects for delete to authenticated
  using (bucket_id = 'payment-receipts' and (storage.foldername(name))[1] = (select auth.uid())::text
         and not (select public.payment_receipt_in_use(name)));

-- 4. Lo que ve el comprador al pagar (con o sin sesión) ------------------
create or replace function public.get_checkout_payment_info()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('transfer_details', ps.transfer_details, 'qr_path', ps.qr_path,
    'local_delivery', ps.local_delivery, 'delivery_fee', ps.delivery_fee, 'delivery_commune', ps.delivery_commune)
  from private.payment_settings ps where ps.id;
$$;

-- 5. Panel: «Datos para transferencia» ----------------------------------
create or replace function public.admin_get_payment_settings()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare ps private.payment_settings;
begin
  if not private.can_manage_finance() then raise exception 'Acceso solo para el superadministrador o finanzas.'; end if;
  select * into ps from private.payment_settings where id;
  return jsonb_build_object('transfer_details', ps.transfer_details, 'qr_path', ps.qr_path,
    'local_delivery', ps.local_delivery, 'delivery_fee', ps.delivery_fee, 'delivery_commune', ps.delivery_commune,
    'updated_at', ps.updated_at,
    'commission_percent', (select r.commission_percent from private.revenue_settings r where r.id));
end; $$;

-- p: {transfer_details, qr_path, delivery_fee, local_delivery}
create or replace function public.admin_save_payment_settings(p jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_details text := nullif(trim(coalesce(p->>'transfer_details', '')), '');
        v_qr text := nullif(trim(coalesce(p->>'qr_path', '')), ''); v_fee numeric; v_local boolean;
begin
  if not private.can_manage_finance() then raise exception 'Acceso solo para el superadministrador o finanzas.'; end if;
  if char_length(v_details) > 800 then raise exception 'Los datos para transferencia son muy largos (máximo 800 caracteres).'; end if;
  begin v_fee := nullif(trim(coalesce(p->>'delivery_fee', '')), '')::numeric;
  exception when others then raise exception 'Revisa el costo de despacho: usa solo dígitos.'; end;
  if v_fee is null or v_fee < 0 or v_fee > 100000 or v_fee <> round(v_fee) then
    raise exception 'El costo de despacho debe ser un monto entero entre $0 y $100.000.';
  end if;
  if v_qr is not null and (v_qr !~ '^[A-Za-z0-9_-]{1,80}\.(jpg|jpeg|png|webp)$'
       or not exists (select 1 from storage.objects o where o.bucket_id = 'payment-qr' and o.name = v_qr)) then
    raise exception 'La imagen del QR no es válida. Vuelve a subirla.';
  end if;
  v_local := coalesce((p->>'local_delivery')::boolean, true);
  update private.payment_settings set transfer_details = v_details, qr_path = v_qr, delivery_fee = v_fee,
         local_delivery = v_local, updated_at = now(), updated_by = (select auth.uid()) where id;
  perform private.audit('payment_settings_saved', 'settings', 'payment',
    jsonb_build_object('has_details', v_details is not null, 'qr', v_qr, 'delivery_fee', v_fee, 'local_delivery', v_local));
  return public.admin_get_payment_settings();
end; $$;

-- 6. Cotización en la canasta: despacho Talca a precio fijo -------------
create or replace function public.quote_shipping(p_items jsonb, p_region text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_out jsonb := '[]'::jsonb; v_ship numeric := 0; v_sub numeric := 0; r record; v_ok boolean := true;
        ps private.payment_settings;
begin
  select * into ps from private.payment_settings where id;
  if coalesce(ps.local_delivery, false) then
    if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 or jsonb_array_length(p_items) > 50 then
      raise exception 'Tu canasta está vacía.';
    end if;
    for r in
      select s.business_name, sum(p.price * least(greatest((e->>'quantity')::int, 1), 99)) as subtotal
        from jsonb_array_elements(p_items) e
        join private.products p on p.id = (e->>'product_id')::uuid and p.status = 'approved'
        join private.sellers s on s.id = p.seller_id and s.status = 'active'
       group by s.id
    loop
      v_sub := v_sub + r.subtotal;
      v_out := v_out || jsonb_build_object('seller', r.business_name, 'subtotal', r.subtotal, 'ships', true,
        'shipping_cost', 0, 'cost_pending', false);
    end loop;
    return jsonb_build_object('sellers', v_out, 'subtotal', v_sub, 'shipping', ps.delivery_fee,
      'total', v_sub + ps.delivery_fee, 'all_ship', true, 'delivery_mode', 'talca', 'delivery_commune', ps.delivery_commune);
  end if;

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

-- 7. Crear pedido (misma función de antes, con el despacho Talca) -------
create or replace function public.create_order_checkout(p_items jsonb, p_buyer jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); v_my_seller uuid := private.current_seller_id();
        v_rut text := private.normalize_rut(p_buyer->>'rut');
        v_name text := nullif(trim(p_buyer->>'name'), ''); v_email text := lower(trim(coalesce(p_buyer->>'email', '')));
        v_phone text := nullif(trim(p_buyer->>'phone'), ''); v_region text := p_buyer->>'region';
        v_commune text := nullif(trim(p_buyer->>'commune'), ''); v_address text := nullif(trim(p_buyer->>'address'), '');
        v_notes text := nullif(trim(coalesce(p_buyer->>'notes', '')), '');
        v_order uuid; v_code text; v_sub numeric := 0; v_ship numeric := 0; it record; p private.products; s record; v_owner uuid;
        v_has_rx boolean := false; v_rx_files text[];
        ps private.payment_settings; v_local boolean;
begin
  if v_rut is null then raise exception 'Revisa tu RUT: el dígito verificador no coincide.'; end if;
  if v_name is null or char_length(v_name) > 120 then raise exception 'Escribe tu nombre completo.'; end if;
  if v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or char_length(v_email) > 254 then raise exception 'Revisa tu correo electrónico.'; end if;
  if v_phone is null or char_length(v_phone) > 30 then raise exception 'Escribe un teléfono de contacto.'; end if;
  if v_region is null or not (v_region = any(private.region_list())) then raise exception 'Elige una región de despacho.'; end if;
  if v_commune is null or char_length(v_commune) > 80 then raise exception 'Escribe tu comuna.'; end if;
  if v_address is null or char_length(v_address) > 200 then raise exception 'Escribe la dirección de despacho.'; end if;
  if char_length(coalesce(v_notes, '')) > 300 then raise exception 'La nota de despacho es muy larga.'; end if;
  select * into ps from private.payment_settings where id;
  v_local := coalesce(ps.local_delivery, false);
  if v_local and (v_region <> 'Maule' or lower(trim(v_commune)) <> lower(ps.delivery_commune)) then
    raise exception 'Por ahora solo despachamos en %, región del Maule.', ps.delivery_commune;
  end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 or jsonb_array_length(p_items) > 50 then
    raise exception 'Tu canasta está vacía.';
  end if;

  -- Productos con receta: se necesita cuenta y entre 1 y 3 archivos de receta.
  select exists (select 1 from jsonb_array_elements(p_items) e
                 join private.products pr on pr.id = (e->>'product_id')::uuid and pr.requires_prescription) into v_has_rx;
  if v_has_rx then
    if v_uid is null then
      raise exception 'Tu canasta tiene productos que requieren receta. Inicia sesión o crea tu cuenta para subir la receta de forma privada.';
    end if;
    if jsonb_array_length(coalesce(p_buyer->'prescription_paths', '[]'::jsonb)) = 0 then
      raise exception 'Sube la receta médica veterinaria para los productos que la requieren.';
    end if;
    v_rx_files := private.valid_private_files('prescriptions', p_buyer->'prescription_paths', 1, 3);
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
  insert into private.orders (customer_user_id, order_number, buyer_rut, buyer_name, buyer_email, buyer_phone, is_guest, shipping_data,
                              delivery_mode, payment_method)
  values (v_uid, v_code, v_rut, v_name, v_email, v_phone, v_uid is null,
          jsonb_build_object('region', v_region, 'commune', v_commune, 'address', v_address, 'notes', v_notes),
          case when v_local then 'talca' end, case when v_local then 'transfer' end)
  returning id into v_order;

  for it in select (e->>'product_id')::uuid as product_id, sum((e->>'quantity')::int)::int as qty
            from jsonb_array_elements(p_items) e group by 1 loop
    if it.qty is null or it.qty < 1 or it.qty > 99 then raise exception 'Cantidad no válida.'; end if;
    select pr.* into p from private.products pr join private.sellers sl on sl.id = pr.seller_id and sl.status = 'active'
     where pr.id = it.product_id and pr.status = 'approved'
       and (pr.expiration_date is null or pr.expiration_date >= (now() at time zone 'America/Santiago')::date)
       and (not pr.requires_prescription or private.seller_can_sell_rx(pr.seller_id));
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
    if not v_local and s.shipping_configured and not (v_region = any(s.shipping_regions)) then
      raise exception '% no despacha a la región %. Quita sus productos o elige otra dirección.', s.business_name, v_region;
    end if;
    insert into private.order_shipments (order_id, seller_id, seller_name_snapshot, shipping_cost, cost_pending)
    values (v_order, s.id, s.business_name,
            case when v_local or not s.shipping_configured then 0
                 when s.free_shipping_over is not null and s.subtotal >= s.free_shipping_over then 0
                 else s.shipping_cost end,
            not v_local and not s.shipping_configured);
  end loop;

  if v_has_rx then
    insert into private.order_prescriptions (order_id, seller_id, file_paths)
    select distinct v_order, i.seller_id, v_rx_files
      from private.order_items i join private.products pr on pr.id = i.product_id and pr.requires_prescription
     where i.order_id = v_order;
  end if;

  if v_local then
    v_ship := ps.delivery_fee;   -- un solo cargo por pedido: Paw Mart retira y entrega en Talca
  else
    select coalesce(sum(shipping_cost), 0) into v_ship from private.order_shipments where order_id = v_order;
  end if;
  update private.orders set subtotal = v_sub, shipping_total = v_ship, total = v_sub + v_ship where id = v_order;
  perform private.audit('order_created', 'order', v_order::text,
    jsonb_build_object('code', v_code, 'guest', v_uid is null, 'prescription', v_has_rx, 'local', v_local));
  return jsonb_build_object('code', v_code, 'subtotal', v_sub, 'shipping', v_ship, 'total', v_sub + v_ship,
    'guest', v_uid is null, 'prescription', v_has_rx, 'delivery_mode', case when v_local then 'talca' end);
end; $$;


-- 8. Comprobante de transferencia (opcional, comprador con sesión) ------
create or replace function public.attach_order_receipt(p_code text, p_paths jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); o private.orders; v_files text[];
begin
  if v_uid is null then raise exception 'Inicia sesión para subir el comprobante.'; end if;
  select * into o from private.orders where order_number = upper(trim(coalesce(p_code, ''))) and customer_user_id = v_uid for update;
  if o.id is null then raise exception 'No encontramos ese pedido entre tus compras.'; end if;
  if o.status <> 'pending' then raise exception 'Este pedido ya no está pendiente de pago.'; end if;
  v_files := private.valid_private_files('payment-receipts', p_paths, 1, 2);
  update private.orders set receipt_paths = v_files, receipt_uploaded_at = now() where id = o.id;
  perform private.audit('order_receipt_uploaded', 'order', o.id::text, jsonb_build_object('code', o.order_number, 'files', cardinality(v_files)));
  return jsonb_build_object('code', o.order_number, 'files', to_jsonb(v_files));
end; $$;

-- 9. Comisión: en el despacho Talca se descuenta al pagarle al vendedor ---
create or replace function private.order_commission_charges()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_rate numeric; it record; v_amount numeric; v_local boolean := new.delivery_mode = 'talca';
begin
  if new.status = 'paid' and old.status is distinct from 'paid' then
    select commission_percent into v_rate from private.revenue_settings where id;
    if v_rate is not null and v_rate > 0 then
      for it in select i.seller_id, sum(i.line_total) as base from private.order_items i
                where i.order_id = new.id and i.seller_id is not null group by 1 loop
        v_amount := round(it.base * v_rate / 100);
        insert into private.seller_charges (seller_id, kind, description, amount, order_id, base_amount, rate, status, paid_at, note)
        values (it.seller_id, 'commission',
                'Comisión ' || rtrim(rtrim(v_rate::text, '0'), '.') || '% del pedido ' || coalesce(new.order_number, ''),
                v_amount, new.id, it.base, v_rate,
                case when v_local then 'paid' else 'pending' end,
                case when v_local then now() end,
                case when v_local then 'Se descuenta del pago que Paw Mart te hace al retirar el producto.' end)
        on conflict (order_id, seller_id) where kind = 'commission' do nothing;
      end loop;
    end if;
  elsif new.status in ('cancelled','refunded') and old.status is distinct from new.status then
    update private.seller_charges set status = 'cancelled', cancelled_at = now(),
           note = 'Pedido ' || private.label('order', new.status) || '.'
     where order_id = new.id and kind = 'commission'
       and (status = 'pending' or (v_local and status = 'paid'));
  end if;
  return new;
end; $$;

-- 10. Despacho Talca: el estado del pedido mueve el de sus despachos ------
create or replace function private.sync_local_delivery_shipments()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_to text;
begin
  if new.delivery_mode is distinct from 'talca' or new.status is not distinct from old.status then return new; end if;
  v_to := case new.status when 'paid' then 'preparing' when 'processing' then 'preparing'
                          when 'dispatched' then 'shipped' when 'delivered' then 'delivered' end;
  if v_to is not null then
    update private.order_shipments set status = v_to,
           courier = coalesce(courier, 'Paw Mart (despacho Talca)'),
           shipped_at = case when v_to in ('shipped','delivered') then coalesce(shipped_at, now()) else shipped_at end,
           delivered_at = case when v_to = 'delivered' then coalesce(delivered_at, now()) else delivered_at end
     where order_id = new.id and status not in ('cancelled', v_to)
       and (v_to <> 'preparing' or status = 'pending');
  end if;
  return new;
end; $$;
drop trigger if exists orders_sync_local_delivery on private.orders;
create trigger orders_sync_local_delivery after update of status on private.orders
  for each row execute function private.sync_local_delivery_shipments();

-- Monto que recibe el vendedor por sus productos de un pedido.
create or replace function private.seller_payout_json(p_order uuid, p_seller uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  with b as (select coalesce(sum(i.line_total), 0) as base from private.order_items i where i.order_id = p_order and i.seller_id = p_seller),
       c as (select ch.rate, ch.amount from private.seller_charges ch
             where ch.order_id = p_order and ch.seller_id = p_seller and ch.kind = 'commission' and ch.status <> 'cancelled'),
       s as (select r.commission_percent as rate from private.revenue_settings r where r.id)
  select jsonb_build_object('base', b.base,
    'commission_percent', coalesce((select rate from c), (select rate from s)),
    'commission', coalesce((select amount from c), round(b.base * (select rate from s) / 100)),
    'payout', case when coalesce((select rate from c), (select rate from s)) is null then null
                   else b.base - coalesce((select amount from c), round(b.base * (select rate from s) / 100)) end)
  from b;
$$;

-- Condiciones de venta que ve el vendedor al publicar.
create or replace function public.get_seller_sale_terms()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'commission_percent', (select r.commission_percent from private.revenue_settings r where r.id),
    'local_delivery', ps.local_delivery, 'delivery_commune', ps.delivery_commune)
  from private.payment_settings ps where ps.id;
$$;

-- 11. Listas con el despacho Talca y el pago por transferencia ---------
create or replace function public.list_my_orders()
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'code', o.order_number, 'status', private.label('order', o.status), 'status_code', o.status, 'total', o.total,
           'subtotal', o.subtotal, 'shipping', o.shipping_total, 'created_at', o.created_at,
           'region', o.shipping_data->>'region', 'commune', o.shipping_data->>'commune', 'address', o.shipping_data->>'address',
           'delivery_mode', o.delivery_mode, 'payment_method', o.payment_method,
           'receipt_paths', to_jsonb(o.receipt_paths), 'receipt_uploaded_at', o.receipt_uploaded_at,
           'items', (select coalesce(jsonb_agg(jsonb_build_object('product_name', i.product_name_snapshot,
                       'quantity', i.quantity, 'unit_price', i.unit_price)), '[]'::jsonb)
                     from private.order_items i where i.order_id = o.id),
           'shipments', private.order_shipments_json(o.id))
         order by o.created_at desc), '[]'::jsonb)
  from private.orders o where o.customer_user_id = (select auth.uid());
$$;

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
    'shipments', private.order_shipments_json(o.id),
    'status_code', o.status, 'guest', o.customer_user_id is null,
    'delivery_mode', o.delivery_mode, 'payment_method', o.payment_method,
    'invoices', (select coalesce(jsonb_agg(private.invoice_json(v) - 'file'), '[]'::jsonb) from private.order_invoices v where v.order_id = o.id),
    'claims', case when o.customer_user_id is null then
                (select coalesce(jsonb_agg(private.claim_json(c, 'buyer') - 'photos' order by c.created_at desc), '[]'::jsonb)
                 from private.claims c where c.order_id = o.id) else '[]'::jsonb end);
end; $$;

create or replace function public.list_my_sales()
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(x.j order by x.created_at desc), '[]'::jsonb) from (
    select o.created_at, jsonb_build_object(
      'code', o.order_number, 'created_at', o.created_at,
      'status', o.status, 'status_label', private.label('order', o.status),
      'delivery_mode', o.delivery_mode, 'payout', private.seller_payout_json(o.id, sh.seller_id),
      'buyer_name', case when o.status in ('paid','processing','dispatched','delivered') and o.delivery_mode is null then o.buyer_name end,
      'buyer_phone', case when o.status in ('paid','processing','dispatched','delivered') and o.delivery_mode is null then o.buyer_phone end,
      'region', o.shipping_data->>'region', 'commune', o.shipping_data->>'commune',
      'address', case when o.status in ('paid','processing','dispatched','delivered') and o.delivery_mode is null then o.shipping_data->>'address' end,
      'notes', case when o.status in ('paid','processing','dispatched','delivered') and o.delivery_mode is null then o.shipping_data->>'notes' end,
      'items', (select coalesce(jsonb_agg(jsonb_build_object('product_name', i.product_name_snapshot, 'quantity', i.quantity,
                  'unit_price', i.unit_price, 'line_total', i.line_total) order by i.product_name_snapshot), '[]'::jsonb)
                from private.order_items i where i.order_id = o.id and i.seller_id = sh.seller_id),
      'shipment', jsonb_build_object('status', sh.status, 'status_label', private.shipment_label(sh.status),
                  'shipping_cost', sh.shipping_cost, 'cost_pending', sh.cost_pending,
                  'courier', sh.courier, 'tracking_number', sh.tracking_number)) j
    from private.order_shipments sh join private.orders o on o.id = sh.order_id
    where sh.seller_id = private.current_seller_id()
    union all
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
        'delivery_mode', o.delivery_mode, 'payment_method', o.payment_method,
        'receipt_paths', to_jsonb(o.receipt_paths), 'receipt_uploaded_at', o.receipt_uploaded_at,
        'shipments', private.order_shipments_json(o.id),
        'payouts', (select coalesce(jsonb_agg(private.seller_payout_json(o.id, sx.seller_id)
                       || jsonb_build_object('seller', coalesce(sl.business_name, sx.seller_name_snapshot)) order by sx.seller_name_snapshot), '[]'::jsonb)
                    from private.order_shipments sx left join private.sellers sl on sl.id = sx.seller_id
                    where sx.order_id = o.id and o.delivery_mode = 'talca'),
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

-- 11b. Tarifas iniciales que fijó Ángelo (editables en el panel) ----------
update private.revenue_settings set commission_percent = 10, featured_price_per_day = 333, updated_at = now() where id;
update private.subscription_plans set price = 5990, updated_at = now(),
       description = 'Vende en Paw Mart durante un mes. Los vendedores nuevos parten con 2 meses gratis.'
 where code = 'monthly';
update private.payment_settings set delivery_fee = 3000, delivery_commune = 'Talca', local_delivery = true, updated_at = now() where id;

-- 2 meses gratis: cada vendedor que queda activo por primera vez recibe un plan sin costo.
create or replace function private.grant_free_trial()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status = 'active' and (tg_op = 'INSERT' or old.status is distinct from 'active')
     and not exists (select 1 from private.seller_subscriptions s where s.seller_id = new.id) then
    insert into private.seller_subscriptions (seller_id, plan_code, plan_name, months, price, status, granted, starts_at, ends_at)
    values (new.id, 'monthly', '2 meses gratis', 2, 0, 'active', true, now(), now() + interval '2 months');
    perform private.audit('seller_free_trial', 'seller', new.id::text, jsonb_build_object('months', 2));
  end if;
  return new;
end; $$;
drop trigger if exists sellers_free_trial on private.sellers;
create trigger sellers_free_trial after insert or update of status on private.sellers
  for each row execute function private.grant_free_trial();

-- Vendedores activos que aún no tienen ningún plan: también reciben sus 2 meses gratis.
insert into private.seller_subscriptions (seller_id, plan_code, plan_name, months, price, status, granted, starts_at, ends_at)
select s.id, 'monthly', '2 meses gratis', 2, 0, 'active', true, now(), now() + interval '2 months'
  from private.sellers s
 where s.status = 'active' and not exists (select 1 from private.seller_subscriptions x where x.seller_id = s.id);

-- 12. Permisos -------------------------------------------------------------
do $$
declare f text;
begin
  foreach f in array array['admin_get_payment_settings()', 'admin_save_payment_settings(jsonb)', 'attach_order_receipt(text,jsonb)',
                           'get_seller_sale_terms()', 'list_my_orders()', 'list_my_sales()', 'admin_list_orders(text)',
                           'can_manage_payment_qr()', 'can_read_payment_receipt(text)', 'payment_receipt_in_use(text)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
  foreach f in array array['get_checkout_payment_info()', 'quote_shipping(jsonb,text)', 'create_order_checkout(jsonb,jsonb)', 'track_order(text,text)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to anon, authenticated', f);
  end loop;
  foreach f in array array['order_commission_charges()', 'sync_local_delivery_shipments()', 'seller_payout_json(uuid,uuid)', 'grant_free_trial()'] loop
    execute format('revoke all on function private.%s from public, anon, authenticated', f);
  end loop;
end $$;
