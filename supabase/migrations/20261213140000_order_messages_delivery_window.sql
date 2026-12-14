-- Paw Mart · Horario de entrega y mensajes del pedido
-- - El comprador elige un horario de entrega en Talca al comprar.
-- - Cuando el administrador confirma el pago de un pedido con despacho en Talca,
--   Paw Mart deja un mensaje en el pedido: pago aprobado y horario de entrega.
--   Si el comprador tiene cuenta, además recibe un aviso en la campana.
-- - Cada pedido tiene su conversación: el comprador responde desde «Mis pedidos»
--   (o desde «Seguir mi pedido», con código y correo) y el administrador
--   responde desde el panel. No se envían correos.
-- - Códigos de retiro y entrega: cada vendedor ve un código que entrega al
--   repartidor al retirar; el comprador ve un código que entrega al recibir.
--   El administrador los ingresa en el panel: con todos los retiros el pedido
--   pasa a «en reparto», y con el código del comprador queda «entregado».

-- 1. Horario de entrega --------------------------------------------------
alter table private.orders add column if not exists delivery_window text;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'orders_delivery_window_check') then
    alter table private.orders add constraint orders_delivery_window_check
      check (delivery_window is null or delivery_window in ('12-16', '16-20', '12-20', 'acordar'));
  end if;
end $$;

create or replace function private.delivery_window_label(p text)
returns text language sql immutable set search_path = '' as $$
  select case p when '12-16' then 'Entre 12 y 16 h'
                when '16-20' then 'Entre 16 y 20 h'
                when '12-20' then 'Cualquier hora entre 12 y 20 h'
                when 'acordar' then 'Otro horario, por acordar'
         end;
$$;

-- 2. Mensajes del pedido ---------------------------------------------------
create table if not exists private.order_messages (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references private.orders(id) on delete cascade,
  author text not null check (author in ('buyer', 'admin')),
  kind text not null default 'text' check (kind in ('text', 'payment_approved', 'dispatched', 'delivered')),
  body text not null check (char_length(body) between 1 and 1000),
  created_at timestamptz not null default now(),
  read_by_buyer_at timestamptz,
  read_by_admin_at timestamptz
);
alter table private.order_messages enable row level security;
create index if not exists order_messages_order_idx on private.order_messages (order_id, created_at);
create index if not exists order_messages_unread_admin_idx on private.order_messages (order_id) where author = 'buyer' and read_by_admin_at is null;

-- Los avisos de la campana suman dos tipos nuevos.
do $$
declare c text;
begin
  for c in select conname from pg_constraint
            where conrelid = 'private.notifications'::regclass and contype = 'c' and pg_get_constraintdef(oid) like '%kind%' loop
    execute format('alter table private.notifications drop constraint %I', c);
  end loop;
  alter table private.notifications add constraint notifications_kind_check
    check (kind in ('price_drop','back_in_stock','rate_order','new_review','review_reply','review_hidden','payment_approved','order_message','order_dispatched'));
end $$;

create or replace function private.order_message_json(m private.order_messages)
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('id', m.id, 'author', m.author, 'kind', m.kind, 'body', m.body, 'created_at', m.created_at,
                            'read_by_buyer', m.read_by_buyer_at is not null, 'read_by_admin', m.read_by_admin_at is not null);
$$;

-- Pedido del comprador: con sesión, sus propios pedidos; sin sesión, código y correo.
create or replace function private.buyer_order(p_code text, p_email text)
returns private.orders language plpgsql stable security definer set search_path = '' as $$
declare o private.orders; v_uid uuid := (select auth.uid());
begin
  select * into o from private.orders where order_number = upper(trim(coalesce(p_code, '')));
  if o.id is null
     or not ((v_uid is not null and o.customer_user_id = v_uid)
             or (nullif(trim(coalesce(p_email, '')), '') is not null and lower(o.buyer_email) = lower(trim(p_email)))) then
    raise exception 'No encontramos un pedido con ese código y correo.';
  end if;
  return o;
end; $$;

create or replace function public.list_order_messages(p_code text, p_email text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare o private.orders := private.buyer_order(p_code, p_email); r jsonb;
begin
  select coalesce(jsonb_agg(private.order_message_json(m) order by m.created_at), '[]'::jsonb) into r
    from private.order_messages m where m.order_id = o.id;
  update private.order_messages set read_by_buyer_at = now()
   where order_id = o.id and author = 'admin' and read_by_buyer_at is null;
  update private.notifications set read_at = now()
   where order_id = o.id and user_id = o.customer_user_id and kind in ('payment_approved','order_message') and read_at is null
     and o.customer_user_id = (select auth.uid());
  return r;
end; $$;

create or replace function public.send_order_message(p_code text, p_body text, p_email text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare o private.orders := private.buyer_order(p_code, p_email); v_body text := trim(coalesce(p_body, '')); m private.order_messages;
begin
  if v_body = '' then raise exception 'Escribe tu mensaje.'; end if;
  if char_length(v_body) > 1000 then raise exception 'El mensaje puede tener hasta 1.000 caracteres.'; end if;
  if (select count(*) from private.order_messages x where x.order_id = o.id and x.author = 'buyer'
        and x.created_at > now() - interval '1 hour') >= 15 then
    raise exception 'Enviaste muchos mensajes seguidos. Inténtalo más tarde.';
  end if;
  insert into private.order_messages (order_id, author, body) values (o.id, 'buyer', v_body) returning * into m;
  return private.order_message_json(m);
end; $$;

create or replace function public.admin_list_order_messages(p_order_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r jsonb;
begin
  if not private.is_admin() then raise exception 'Acceso solo para administradores.'; end if;
  select coalesce(jsonb_agg(private.order_message_json(m) order by m.created_at), '[]'::jsonb) into r
    from private.order_messages m where m.order_id = p_order_id;
  update private.order_messages set read_by_admin_at = now()
   where order_id = p_order_id and author = 'buyer' and read_by_admin_at is null;
  return r;
end; $$;

create or replace function public.admin_send_order_message(p_order_id uuid, p_body text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare o private.orders; v_body text := trim(coalesce(p_body, '')); m private.order_messages;
begin
  if not private.is_admin() then raise exception 'Acceso solo para administradores.'; end if;
  select * into o from private.orders where id = p_order_id;
  if o.id is null then raise exception 'Pedido no encontrado.'; end if;
  if v_body = '' then raise exception 'Escribe el mensaje.'; end if;
  if char_length(v_body) > 1000 then raise exception 'El mensaje puede tener hasta 1.000 caracteres.'; end if;
  insert into private.order_messages (order_id, author, body, read_by_admin_at) values (o.id, 'admin', v_body, now()) returning * into m;
  update private.order_messages set read_by_admin_at = now()
   where order_id = o.id and author = 'buyer' and read_by_admin_at is null;
  if o.customer_user_id is not null and not coalesce(o.is_guest, false) then
    perform private.notify(o.customer_user_id, 'order_message', 'Paw Mart te escribió sobre el pedido ' || o.order_number,
      left(v_body, 300) || case when char_length(v_body) > 300 then '…' else '' end || ' Puedes responder en «Mis pedidos».', null, o.id);
  end if;
  perform private.audit('order_message', 'order', o.id::text, jsonb_build_object('code', o.order_number));
  return private.order_message_json(m);
end; $$;

-- 3. Pago aprobado: mensaje en el pedido y aviso en la campana -------------
create or replace function private.order_payment_approved_message()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_body text; v_when text;
begin
  if new.delivery_mode is distinct from 'talca' then return null; end if;
  -- Códigos de retiro (uno por tienda) y de entrega (comprador).
  update private.orders set delivery_code = coalesce(delivery_code, private.six_digit_code()) where id = new.id;
  update private.order_shipments set pickup_code = private.six_digit_code() where order_id = new.id and pickup_code is null;
  if exists (select 1 from private.order_messages m where m.order_id = new.id and m.kind = 'payment_approved') then return null; end if;
  v_when := case new.delivery_window
    when '12-16' then 'Tu entrega se realizará durante el día, entre las 12 y las 16 h (el horario que elegiste), o según lo que acordemos.'
    when '16-20' then 'Tu entrega se realizará durante el día, entre las 16 y las 20 h (el horario que elegiste), o según lo que acordemos.'
    when 'acordar' then 'Elegiste acordar el horario: respóndenos aquí cuándo te acomoda recibirlo y lo coordinamos.'
    else 'Tu entrega se realizará durante el día, entre las 12 y las 20 h, o según lo que acordemos.' end;
  v_body := 'Aprobamos tu pago del pedido ' || new.order_number || '. ' || v_when ||
            case when new.delivery_window = 'acordar' then ''
                 else ' Si necesitas otro horario o tienes alguna indicación, responde en este mismo pedido.' end ||
            ' Cuando recibas tu pedido, dale al repartidor tu código de entrega, que aparece en este pedido.';
  insert into private.order_messages (order_id, author, kind, body, read_by_admin_at)
  values (new.id, 'admin', 'payment_approved', v_body, now());
  if new.customer_user_id is not null and not coalesce(new.is_guest, false) then
    perform private.notify(new.customer_user_id, 'payment_approved', 'Aprobamos tu pago del pedido ' || new.order_number,
      v_when || case when new.delivery_window = 'acordar' then ' Responde en el pedido, en «Mis pedidos».'
                     else ' Si necesitas otro horario, responde en el pedido, en «Mis pedidos».' end, null, new.id);
  end if;
  return null;
end; $$;
drop trigger if exists orders_payment_approved_message on private.orders;
create trigger orders_payment_approved_message after update of status on private.orders
  for each row when (new.status = 'paid' and old.status = 'pending')
  execute function private.order_payment_approved_message();

-- Para el futuro envío de correos: los avisos de pedidos siguen la preferencia «pedidos».
create or replace function private.email_queue(p_limit integer default 100)
returns table (id uuid, email text, kind text, title text, body text, created_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select n.id, u.email::text, n.kind, n.title, n.body, n.created_at
  from private.notifications n join auth.users u on u.id = n.user_id
  left join private.notification_settings s on s.user_id = n.user_id
  where n.email_status = 'waiting' and u.email is not null and u.email not like '%@pawmart.invalid'
    and case n.kind when 'price_drop' then coalesce(s.email_price_drop, true)
                    when 'back_in_stock' then coalesce(s.email_back_in_stock, true)
                    when 'rate_order' then coalesce(s.email_orders, true)
                    when 'payment_approved' then coalesce(s.email_orders, true)
                    when 'order_message' then coalesce(s.email_orders, true)
                    when 'order_dispatched' then coalesce(s.email_orders, true)
                    else coalesce(s.email_reviews, true) end
  order by n.created_at limit p_limit;
$$;


-- 3b. Códigos de retiro y de entrega --------------------------------------
alter table private.order_shipments add column if not exists pickup_code text;
alter table private.order_shipments add column if not exists picked_up_at timestamptz;
alter table private.orders add column if not exists delivery_code text;
alter table private.orders add column if not exists code_attempts integer not null default 0;
alter table private.orders add column if not exists code_attempt_at timestamptz;

create or replace function private.six_digit_code()
returns text language sql volatile set search_path = '' as $$
  select lpad((floor(random() * 1000000))::int::text, 6, '0');
$$;

-- Intentos fallidos: tras 5 seguidos, hay que esperar 15 minutos.
create or replace function private.code_locked(o private.orders)
returns boolean language sql stable set search_path = '' as $$
  select o.code_attempts >= 5 and o.code_attempt_at > now() - interval '15 minutes';
$$;

create or replace function public.admin_confirm_pickup(p_order_id uuid, p_seller_id uuid, p_code text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare o private.orders; sh private.order_shipments; v_left integer;
begin
  if not private.is_admin() then raise exception 'Acceso solo para administradores.'; end if;
  select * into o from private.orders where id = p_order_id for update;
  if o.id is null or o.delivery_mode is distinct from 'talca' then raise exception 'Pedido no encontrado.'; end if;
  if o.status not in ('paid', 'processing') then
    raise exception 'El retiro se confirma después de confirmar el pago y antes del reparto (el pedido está «%»).', private.label('order', o.status);
  end if;
  select * into sh from private.order_shipments where order_id = o.id and seller_id = p_seller_id for update;
  if sh.id is null or sh.status = 'cancelled' then raise exception 'Esa tienda no tiene productos en este pedido.'; end if;
  if sh.picked_up_at is not null then raise exception 'Ese retiro ya estaba confirmado.'; end if;
  if private.code_locked(o) then
    return jsonb_build_object('ok', false, 'error', 'Hubo 5 códigos incorrectos seguidos en este pedido. Espera 15 minutos y vuelve a intentarlo.');
  end if;
  if sh.pickup_code is null or regexp_replace(coalesce(p_code, ''), '\D', '', 'g') <> sh.pickup_code then
    update private.orders set code_attempts = case when code_attempt_at > now() - interval '15 minutes' then code_attempts + 1 else 1 end,
           code_attempt_at = now() where id = o.id;
    perform private.audit('order_pickup_code_wrong', 'order', o.id::text, jsonb_build_object('code', o.order_number, 'seller', p_seller_id));
    return jsonb_build_object('ok', false, 'error', 'El código no coincide. Pídele a la tienda el código de retiro que ve en «Mis ventas».');
  end if;
  update private.orders set code_attempts = 0, code_attempt_at = null where id = o.id;
  update private.order_shipments set picked_up_at = now(), status = 'shipped', shipped_at = coalesce(shipped_at, now()),
         courier = coalesce(courier, 'Paw Mart (despacho Talca)') where id = sh.id;
  select count(*) into v_left from private.order_shipments
   where order_id = o.id and status <> 'cancelled' and picked_up_at is null;
  if v_left = 0 then
    update private.orders set status = 'dispatched' where id = o.id;
  elsif o.status = 'paid' then
    update private.orders set status = 'processing' where id = o.id;
  end if;
  perform private.audit('order_pickup_confirmed', 'order', o.id::text,
    jsonb_build_object('code', o.order_number, 'seller', p_seller_id, 'left', v_left));
  return jsonb_build_object('ok', true, 'left', v_left, 'status', case when v_left = 0 then 'dispatched' else 'processing' end);
end; $$;

create or replace function public.admin_confirm_delivery(p_order_id uuid, p_code text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare o private.orders;
begin
  if not private.is_admin() then raise exception 'Acceso solo para administradores.'; end if;
  select * into o from private.orders where id = p_order_id for update;
  if o.id is null or o.delivery_mode is distinct from 'talca' then raise exception 'Pedido no encontrado.'; end if;
  if o.status <> 'dispatched' then
    raise exception 'La entrega se confirma cuando el pedido está en reparto (ahora está «%»).', private.label('order', o.status);
  end if;
  if private.code_locked(o) then
    return jsonb_build_object('ok', false, 'error', 'Hubo 5 códigos incorrectos seguidos en este pedido. Espera 15 minutos y vuelve a intentarlo.');
  end if;
  if o.delivery_code is null or regexp_replace(coalesce(p_code, ''), '\D', '', 'g') <> o.delivery_code then
    update private.orders set code_attempts = case when code_attempt_at > now() - interval '15 minutes' then code_attempts + 1 else 1 end,
           code_attempt_at = now() where id = o.id;
    perform private.audit('order_delivery_code_wrong', 'order', o.id::text, jsonb_build_object('code', o.order_number));
    return jsonb_build_object('ok', false, 'error', 'El código no coincide. Pídele al comprador el código de entrega que ve en su pedido.');
  end if;
  update private.orders set status = 'delivered', code_attempts = 0, code_attempt_at = null where id = o.id;
  perform private.audit('order_delivered', 'order', o.id::text, jsonb_build_object('code', o.order_number, 'with_code', true));
  return jsonb_build_object('ok', true, 'status', 'delivered');
end; $$;

-- Mensajes al comprador cuando su pedido sale a reparto y cuando se entrega.
create or replace function private.order_talca_progress_message()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_kind text; v_body text;
begin
  if new.delivery_mode is distinct from 'talca' then return null; end if;
  v_kind := case new.status when 'dispatched' then 'dispatched' when 'delivered' then 'delivered' end;
  if v_kind is null or exists (select 1 from private.order_messages m where m.order_id = new.id and m.kind = v_kind) then return null; end if;
  v_body := case v_kind
    when 'dispatched' then 'Tu pedido ya fue retirado y se encuentra en reparto según lo acordado. Al recibirlo, dale al repartidor tu código de entrega, que aparece en este pedido.'
    else 'Entregamos tu pedido ' || new.order_number || '. ¡Gracias por comprar en Paw Mart!' end;
  insert into private.order_messages (order_id, author, kind, body, read_by_admin_at) values (new.id, 'admin', v_kind, v_body, now());
  if v_kind = 'dispatched' and new.customer_user_id is not null and not coalesce(new.is_guest, false) then
    perform private.notify(new.customer_user_id, 'order_dispatched', 'Tu pedido ' || new.order_number || ' va en camino',
      'Ya fue retirado y se encuentra en reparto según lo acordado. Al recibirlo, dale al repartidor tu código de entrega, que ves en «Mis pedidos».', null, new.id);
  end if;
  return null;
end; $$;
drop trigger if exists orders_talca_progress_message on private.orders;
create trigger orders_talca_progress_message after update of status on private.orders
  for each row when (new.status in ('dispatched', 'delivered') and old.status is distinct from new.status)
  execute function private.order_talca_progress_message();

-- En Talca, el retiro y la entrega se confirman solo con los códigos.
create or replace function public.admin_set_order_status(p_order_id uuid, p_status text, p_notes text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_from text; v_code text; it record; v_stock int; v_mode text;
begin
  if not private.is_admin() then raise exception 'Acceso solo para administradores.'; end if;
  select status, order_number, delivery_mode into v_from, v_code, v_mode from private.orders where id = p_order_id for update;
  if v_from is null then raise exception 'Pedido no encontrado.'; end if;
  if not ((v_from = 'pending'    and p_status in ('paid','cancelled'))
       or (v_from = 'paid'       and p_status in ('processing','cancelled'))
       or (v_from = 'processing' and p_status in ('dispatched','cancelled'))
       or (v_from = 'dispatched' and p_status = 'delivered')) then
    raise exception 'Ese cambio no es posible: el pedido está «%».', private.label('order', v_from);
  end if;
  if v_mode = 'talca' and p_status in ('processing', 'dispatched', 'delivered') then
    raise exception 'En los pedidos con despacho en Talca, el retiro y la entrega se confirman con los códigos de la tienda y del comprador.';
  end if;

  if p_status = 'paid' then
    -- Descuenta el stock; si algún producto no alcanza, no cambia nada.
    for it in select i.product_id, i.product_name_snapshot, sum(i.quantity)::int as qty
              from private.order_items i where i.order_id = p_order_id and i.product_id is not null
              group by 1, 2 order by 1 loop
      select stock into v_stock from private.products where id = it.product_id for update;
      if v_stock is null or v_stock < it.qty then
        raise exception 'No hay stock suficiente de % para este pedido.', it.product_name_snapshot;
      end if;
      update private.products set stock = stock - it.qty where id = it.product_id;
    end loop;
    update private.orders set status = 'paid', payment_status = 'paid' where id = p_order_id;
  elsif p_status = 'cancelled' and v_from in ('paid','processing') then
    -- Devuelve el stock que se había descontado al marcarlo pagado.
    for it in select i.product_id, sum(i.quantity)::int as qty
              from private.order_items i where i.order_id = p_order_id and i.product_id is not null
              group by 1 order by 1 loop
      update private.products set stock = stock + it.qty where id = it.product_id;
    end loop;
    update private.orders set status = 'cancelled' where id = p_order_id;
  else
    update private.orders set status = p_status where id = p_order_id;
  end if;

  perform private.audit('order_' || p_status, 'order', p_order_id::text,
    jsonb_build_object('code', v_code, 'from', v_from, 'notes', nullif(trim(coalesce(p_notes, '')), '')));
  return jsonb_build_object('code', v_code, 'status', p_status, 'status_label', private.label('order', p_status));
end; $$;

-- 4. Checkout y listados con horario, mensajes y códigos -------------------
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
        v_window text := nullif(trim(coalesce(p_buyer->>'delivery_window', '')), '');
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
  -- Horario de entrega en Talca: lo elige el comprador; si no llega (página antigua), queda «entre 12 y 20 h».
  if v_local then
    v_window := coalesce(v_window, '12-20');
    if v_window not in ('12-16', '16-20', '12-20', 'acordar') then raise exception 'Elige un horario de entrega.'; end if;
  else
    v_window := null;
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
                              delivery_mode, payment_method, delivery_window)
  values (v_uid, v_code, v_rut, v_name, v_email, v_phone, v_uid is null,
          jsonb_build_object('region', v_region, 'commune', v_commune, 'address', v_address, 'notes', v_notes),
          case when v_local then 'talca' end, case when v_local then 'transfer' end, v_window)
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
    'guest', v_uid is null, 'prescription', v_has_rx, 'delivery_mode', case when v_local then 'talca' end,
    'delivery_window', v_window, 'delivery_window_label', private.delivery_window_label(v_window));
end; $$;

create or replace function public.list_my_orders()
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'code', o.order_number, 'status', private.label('order', o.status), 'status_code', o.status, 'total', o.total,
           'subtotal', o.subtotal, 'shipping', o.shipping_total, 'created_at', o.created_at,
           'region', o.shipping_data->>'region', 'commune', o.shipping_data->>'commune', 'address', o.shipping_data->>'address',
           'delivery_mode', o.delivery_mode, 'payment_method', o.payment_method,
           'delivery_window', o.delivery_window, 'delivery_window_label', private.delivery_window_label(o.delivery_window),
           'messages_count', (select count(*) from private.order_messages m where m.order_id = o.id),
           'messages_unread', (select count(*) from private.order_messages m where m.order_id = o.id and m.author = 'admin' and m.read_by_buyer_at is null),
           'delivery_code', case when o.delivery_mode = 'talca' and o.status in ('paid','processing','dispatched') then o.delivery_code end,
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
    'delivery_window', o.delivery_window, 'delivery_window_label', private.delivery_window_label(o.delivery_window),
    'messages_count', (select count(*) from private.order_messages m where m.order_id = o.id),
    'messages_unread', (select count(*) from private.order_messages m where m.order_id = o.id and m.author = 'admin' and m.read_by_buyer_at is null),
    'delivery_code', case when o.delivery_mode = 'talca' and o.status in ('paid','processing','dispatched') then o.delivery_code end,
    'invoices', (select coalesce(jsonb_agg(private.invoice_json(v) - 'file'), '[]'::jsonb) from private.order_invoices v where v.order_id = o.id),
    'claims', case when o.customer_user_id is null then
                (select coalesce(jsonb_agg(private.claim_json(c, 'buyer') - 'photos' order by c.created_at desc), '[]'::jsonb)
                 from private.claims c where c.order_id = o.id) else '[]'::jsonb end);
end; $$;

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
        'delivery_window', o.delivery_window, 'delivery_window_label', private.delivery_window_label(o.delivery_window),
        'messages_count', (select count(*) from private.order_messages m where m.order_id = o.id),
        'messages_unread', (select count(*) from private.order_messages m where m.order_id = o.id and m.author = 'buyer' and m.read_by_admin_at is null),
        'receipt_paths', to_jsonb(o.receipt_paths), 'receipt_uploaded_at', o.receipt_uploaded_at,
        'shipments', private.order_shipments_json(o.id),
        'payouts', (select coalesce(jsonb_agg(private.seller_payout_json(o.id, sx.seller_id)
                       || jsonb_build_object('seller', coalesce(sl.business_name, sx.seller_name_snapshot),
                       'seller_id', sx.seller_id, 'picked_up_at', sx.picked_up_at, 'shipment_status', sx.status) order by sx.seller_name_snapshot), '[]'::jsonb)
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

create or replace function public.list_my_sales()
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(x.j order by x.created_at desc), '[]'::jsonb) from (
    select o.created_at, jsonb_build_object(
      'code', o.order_number, 'created_at', o.created_at,
      'status', o.status, 'status_label', private.label('order', o.status),
      'delivery_mode', o.delivery_mode, 'payout', private.seller_payout_json(o.id, sh.seller_id),
      'pickup_code', case when o.delivery_mode = 'talca' and o.status in ('paid','processing') and sh.picked_up_at is null then sh.pickup_code end,
      'picked_up_at', sh.picked_up_at,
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

-- 5. Permisos -------------------------------------------------------------
do $$
declare f text;
begin
  foreach f in array array['admin_list_order_messages(uuid)', 'admin_send_order_message(uuid,text)', 'list_my_orders()', 'admin_list_orders(text)',
                           'admin_confirm_pickup(uuid,uuid,text)', 'admin_confirm_delivery(uuid,text)', 'admin_set_order_status(uuid,text,text)', 'list_my_sales()'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
  foreach f in array array['list_order_messages(text,text)', 'send_order_message(text,text,text)', 'create_order_checkout(jsonb,jsonb)', 'track_order(text,text)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to anon, authenticated', f);
  end loop;
  foreach f in array array['delivery_window_label(text)', 'order_message_json(private.order_messages)', 'buyer_order(text,text)',
                           'order_payment_approved_message()', 'email_queue(integer)', 'six_digit_code()', 'code_locked(private.orders)',
                           'order_talca_progress_message()'] loop
    execute format('revoke all on function private.%s from public, anon, authenticated', f);
  end loop;
end $$;
