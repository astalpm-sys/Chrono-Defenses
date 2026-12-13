-- =====================================================================
-- Paw Mart · Conexión de la página web con la base de datos (Supabase)
-- Se apoya en las tablas del esquema "private" que ya existen
-- (migración initial_private_admin_and_marketplace_schema). No borra
-- tablas ni datos. La página solo usa la clave pública y entra a los
-- datos a través de las funciones "public.*" de abajo; las tablas
-- privadas siguen sin acceso directo desde internet.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Columnas y tabla que la tienda necesita
-- ---------------------------------------------------------------------
alter table private.products
  add column if not exists regular_price numeric(12,2) check (regular_price is null or regular_price >= 0),
  add column if not exists lot text check (lot is null or char_length(lot) <= 60),
  add column if not exists city text check (city is null or char_length(city) <= 60),
  add column if not exists product_type text check (product_type is null or char_length(product_type) <= 60),
  add column if not exists icon text not null default '📦' check (char_length(icon) <= 8),
  add column if not exists is_sponsored boolean not null default false;

alter table private.support_tickets
  add column if not exists contact_email text check (contact_email is null or char_length(contact_email) <= 254),
  add column if not exists contact_phone text check (contact_phone is null or char_length(contact_phone) <= 30),
  add column if not exists profile_type text check (profile_type is null or profile_type in ('Comprador','Vendedor'));

create table if not exists private.sponsored_requests (
  id uuid primary key default gen_random_uuid(),
  seller_id uuid not null references private.sellers(id) on delete cascade,
  product_id uuid not null references private.products(id) on delete cascade,
  days integer not null check (days in (3,7,14)),
  status text not null default 'pending' check (status in ('pending','approved','rejected','active','finished')),
  reviewed_by uuid references auth.users(id),
  reviewed_at timestamptz,
  created_at timestamptz not null default now()
);
alter table private.sponsored_requests enable row level security;
create unique index if not exists sponsored_requests_one_pending
  on private.sponsored_requests (product_id) where status = 'pending';

-- Un vendedor por cuenta y una postulación por cuenta.
create unique index if not exists sellers_one_per_user on private.sellers (user_id) where user_id is not null;
create unique index if not exists seller_applications_one_per_user on private.seller_applications (applicant_user_id) where applicant_user_id is not null;

-- Índices para las llaves foráneas (aviso de rendimiento de Supabase).
create index if not exists admin_users_created_by_idx on private.admin_users (created_by);
create index if not exists audit_log_actor_idx on private.audit_log (actor_user_id);
create index if not exists order_items_order_idx on private.order_items (order_id);
create index if not exists order_items_product_idx on private.order_items (product_id);
create index if not exists order_items_seller_idx on private.order_items (seller_id);
create index if not exists orders_customer_idx on private.orders (customer_user_id);
create index if not exists paw_points_created_by_idx on private.paw_points_ledger (created_by);
create index if not exists paw_points_customer_idx on private.paw_points_ledger (customer_user_id);
create index if not exists paw_points_order_idx on private.paw_points_ledger (related_order_id);
create index if not exists products_reviewed_by_idx on private.products (reviewed_by);
create index if not exists products_seller_idx on private.products (seller_id);
create index if not exists products_status_exp_idx on private.products (status, expiration_date);
create index if not exists promotions_created_by_idx on private.promotions (created_by);
create index if not exists seller_applications_reviewed_by_idx on private.seller_applications (reviewed_by);
create index if not exists support_tickets_assigned_idx on private.support_tickets (assigned_to);
create index if not exists support_tickets_customer_idx on private.support_tickets (customer_user_id);
create index if not exists sponsored_requests_seller_idx on private.sponsored_requests (seller_id);
create index if not exists sponsored_requests_reviewed_by_idx on private.sponsored_requests (reviewed_by);

-- ---------------------------------------------------------------------
-- 2. Funciones internas (no accesibles desde la web)
-- ---------------------------------------------------------------------
create or replace function private.touch_updated_at()
returns trigger language plpgsql set search_path = '' as $$
begin new.updated_at := now(); return new; end; $$;

do $$ declare t text; begin
  foreach t in array array['admin_users','seller_applications','sellers','products','customers','orders','support_tickets'] loop
    execute format('drop trigger if exists touch_updated_at on private.%I', t);
    execute format('create trigger touch_updated_at before update on private.%I for each row execute function private.touch_updated_at()', t);
  end loop;
end $$;

create or replace function private.random_code(p_prefix text)
returns text language sql volatile set search_path = '' as $$
  select p_prefix || to_char(now() at time zone 'America/Santiago', 'YYYYMMDD') || '-'
         || upper(substr(md5(gen_random_uuid()::text), 1, 6));
$$;

create or replace function private.is_admin()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from private.admin_users a
                 where a.user_id = (select auth.uid()) and a.is_active);
$$;

create or replace function private.current_seller_id()
returns uuid language sql stable security definer set search_path = '' as $$
  select s.id from private.sellers s
  where s.user_id = (select auth.uid()) and s.status = 'active';
$$;

create or replace function private.audit(p_action text, p_entity_type text, p_entity_id text, p_details jsonb default '{}'::jsonb)
returns void language sql security definer set search_path = '' as $$
  insert into private.audit_log (actor_user_id, actor_email, action, entity_type, entity_id, details)
  values ((select auth.uid()), (select auth.jwt() ->> 'email'), p_action, p_entity_type, p_entity_id, coalesce(p_details, '{}'::jsonb));
$$;

-- Etiquetas en español para lo que ve el usuario.
create or replace function private.label(p_kind text, p_status text)
returns text language sql immutable set search_path = '' as $$
  select case p_kind
    when 'product' then case p_status when 'draft' then 'Borrador' when 'pending' then 'Pendiente de revisión'
      when 'approved' then 'Aprobado' when 'rejected' then 'Rechazado' when 'paused' then 'Pausado' when 'archived' then 'Archivado' end
    when 'application' then case p_status when 'pending' then 'Pendiente de revisión' when 'under_review' then 'En revisión'
      when 'approved' then 'Aprobado' when 'rejected' then 'Rechazado' when 'suspended' then 'Suspendido' end
    when 'order' then case p_status when 'pending' then 'Pendiente de pago' when 'paid' then 'Pagado' when 'processing' then 'En preparación'
      when 'dispatched' then 'Despachado' when 'delivered' then 'Entregado' when 'cancelled' then 'Cancelado' when 'refunded' then 'Reembolsado' end
    when 'ticket' then case p_status when 'open' then 'Recibido' when 'in_progress' then 'En revisión'
      when 'waiting_customer' then 'Esperando tu respuesta' when 'resolved' then 'Respondido' when 'closed' then 'Cerrado' end
    when 'sponsor' then case p_status when 'pending' then 'Pendiente de revisión y cotización' when 'approved' then 'Aprobada'
      when 'rejected' then 'Rechazada' when 'active' then 'Activa' when 'finished' then 'Finalizada' end
  end;
$$;

-- ---------------------------------------------------------------------
-- 3. Protección del superadministrador
-- Solo puede existir uno (índice admin_users_single_superadmin, ya
-- creado). Ninguna función web escribe en admin_users. Además, el
-- superadmin no se puede borrar, desactivar ni degradar, y nadie puede
-- pasar a superadmin si ya existe uno; todo cambio queda auditado.
-- ---------------------------------------------------------------------
create or replace function private.guard_admin_users()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op in ('UPDATE','DELETE') and old.role = 'superadmin' then
    if tg_op = 'DELETE' or new.role <> 'superadmin' or not new.is_active or new.user_id <> old.user_id then
      raise exception 'El superadministrador no se puede eliminar, desactivar ni cambiar.';
    end if;
  end if;
  if tg_op in ('INSERT','UPDATE') and new.role = 'superadmin'
     and exists (select 1 from private.admin_users a where a.role = 'superadmin' and a.user_id <> new.user_id) then
    raise exception 'Ya existe un superadministrador.';
  end if;
  insert into private.audit_log (actor_user_id, actor_email, action, entity_type, entity_id, details)
  values ((select auth.uid()), coalesce((select auth.jwt() ->> 'email'), current_user),
          'admin_users_' || lower(tg_op), 'admin_user',
          coalesce(new.user_id, old.user_id)::text,
          jsonb_build_object('old_role', case when tg_op <> 'INSERT' then old.role end,
                             'new_role', case when tg_op <> 'DELETE' then new.role end));
  return coalesce(new, old);
end; $$;
drop trigger if exists guard_admin_users on private.admin_users;
create trigger guard_admin_users before insert or update or delete on private.admin_users
  for each row execute function private.guard_admin_users();

-- El registro de auditoría no se edita ni se borra.
create or replace function private.audit_log_append_only()
returns trigger language plpgsql set search_path = '' as $$
begin raise exception 'El registro de auditoría no se puede modificar.'; end; $$;
drop trigger if exists audit_log_append_only on private.audit_log;
create trigger audit_log_append_only before update or delete on private.audit_log
  for each row execute function private.audit_log_append_only();

-- ---------------------------------------------------------------------
-- 4. Alta automática al registrarse en la página
-- Comprador -> fila en customers. Vendedor -> además una postulación
-- pendiente. Nunca da permisos de administración.
-- ---------------------------------------------------------------------
create or replace function private.handle_new_user()
returns trigger language plpgsql security definer set search_path = '' as $$
declare m jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
begin
  insert into private.customers (user_id, full_name, email, phone)
  values (new.id, left(nullif(trim(m->>'full_name'), ''), 100), lower(new.email), left(nullif(trim(m->>'phone'), ''), 30))
  on conflict (user_id) do nothing;

  if m->>'role' = 'seller' and nullif(trim(m->>'business'), '') is not null then
    insert into private.seller_applications (applicant_user_id, business_name, contact_name, email, phone, tax_identifier, application_data)
    values (new.id, left(trim(m->>'business'), 120),
            left(coalesce(nullif(trim(m->>'full_name'), ''), trim(m->>'business')), 100),
            lower(new.email), left(nullif(trim(m->>'phone'), ''), 30), left(nullif(trim(m->>'rut'), ''), 20),
            jsonb_build_object('address', left(coalesce(m->>'address', ''), 180),
                               'business_type', left(coalesce(m->>'business_type', ''), 80),
                               'description', left(coalesce(m->>'description', ''), 600)));
  end if;
  return new;
end; $$;
drop trigger if exists on_auth_user_created_paw_mart on auth.users;
create trigger on_auth_user_created_paw_mart after insert on auth.users
  for each row execute function private.handle_new_user();

-- ---------------------------------------------------------------------
-- 5. Funciones que usa la página (API pública)
-- ---------------------------------------------------------------------

-- Catálogo: productos aprobados, con stock y no vencidos.
create or replace function public.list_products()
returns table (id uuid, name text, brand text, city text, category text, species text, product_type text,
               life_stage text, price numeric, regular_price numeric, expiry date, lot text, stock integer,
               icon text, status text, sponsored boolean, created_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select p.id, p.name, p.brand, p.city, p.category, p.species[1], p.product_type, p.life_stage, p.price,
         p.regular_price, p.expiration_date, p.lot, p.stock, p.icon, private.label('product', p.status),
         p.is_sponsored, p.created_at
  from private.products p join private.sellers s on s.id = p.seller_id and s.status = 'active'
  where p.status = 'approved' and p.stock > 0
    and (p.expiration_date is null or p.expiration_date >= (now() at time zone 'America/Santiago')::date)
  order by p.is_sponsored desc, p.created_at desc;
$$;

-- Perfil de quien inició sesión.
create or replace function public.get_my_profile()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); c private.customers; a private.seller_applications; v_role text;
begin
  if v_uid is null then return null; end if;
  select * into c from private.customers where user_id = v_uid;
  select * into a from private.seller_applications where applicant_user_id = v_uid order by created_at desc limit 1;
  v_role := case when private.is_admin() then 'admin'
                 when a.id is not null or private.current_seller_id() is not null then 'seller'
                 else 'buyer' end;
  return jsonb_build_object(
    'id', v_uid, 'role', v_role,
    'email', coalesce(c.email, (select auth.jwt() ->> 'email')),
    'full_name', c.full_name, 'phone', c.phone,
    'application', case when a.id is null then null else jsonb_build_object(
      'business', a.business_name, 'contact_name', a.contact_name, 'rut', a.tax_identifier,
      'phone', a.phone, 'address', a.application_data->>'address',
      'business_type', a.application_data->>'business_type',
      'description', a.application_data->>'description',
      'status', case when a.status = 'approved' and private.current_seller_id() is null
                     then 'Suspendido' else private.label('application', a.status) end) end);
end; $$;

create or replace function public.update_my_buyer_profile(p_full_name text, p_phone text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid());
begin
  if v_uid is null then raise exception 'Inicia sesión para continuar.'; end if;
  if nullif(trim(p_full_name), '') is null or char_length(p_full_name) > 100 or char_length(coalesce(p_phone,'')) > 30 then
    raise exception 'Revisa tu nombre y teléfono.';
  end if;
  insert into private.customers (user_id, full_name, phone, email)
  values (v_uid, trim(p_full_name), nullif(trim(p_phone), ''), lower((select auth.jwt() ->> 'email')))
  on conflict (user_id) do update set full_name = excluded.full_name, phone = excluded.phone;
end; $$;

create or replace function public.update_my_seller_profile(p_business text, p_contact_name text, p_phone text,
  p_address text, p_business_type text, p_description text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid());
begin
  if v_uid is null then raise exception 'Inicia sesión para continuar.'; end if;
  if nullif(trim(p_business),'') is null or nullif(trim(p_contact_name),'') is null
     or char_length(p_business) > 120 or char_length(p_contact_name) > 100 or char_length(coalesce(p_phone,'')) > 30
     or char_length(coalesce(p_address,'')) > 180 or char_length(coalesce(p_business_type,'')) > 80
     or char_length(coalesce(p_description,'')) > 600 then
    raise exception 'Revisa los datos comerciales.';
  end if;
  update private.seller_applications
     set business_name = trim(p_business), contact_name = trim(p_contact_name), phone = nullif(trim(p_phone),''),
         application_data = application_data || jsonb_build_object('address', coalesce(p_address,''),
           'business_type', coalesce(p_business_type,''), 'description', coalesce(p_description,''))
   where applicant_user_id = v_uid;
  if not found then raise exception 'No encontramos tu postulación de vendedor.'; end if;
  update private.sellers set business_name = trim(p_business) where user_id = v_uid;
end; $$;

-- Productos del vendedor.
create or replace function public.list_my_products()
returns table (id uuid, name text, brand text, city text, category text, species text, product_type text,
               life_stage text, price numeric, regular_price numeric, expiry date, lot text, stock integer,
               icon text, status text, sponsored boolean, updated_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select p.id, p.name, p.brand, p.city, p.category, p.species[1], p.product_type, p.life_stage, p.price,
         p.regular_price, p.expiration_date, p.lot, p.stock, p.icon, private.label('product', p.status),
         p.is_sponsored, p.updated_at
  from private.products p
  where p.seller_id = private.current_seller_id()
  order by p.updated_at desc;
$$;

-- Crear o editar un producto: siempre queda pendiente de revisión.
create or replace function public.save_my_product(p_id uuid, p_product jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_seller uuid := private.current_seller_id(); v_id uuid; v_price numeric; v_regular numeric; v_exp date;
        v_cat text := p_product->>'category';
begin
  if v_seller is null then raise exception 'Solo los vendedores aprobados pueden publicar productos.'; end if;
  v_price := (p_product->>'price')::numeric; v_regular := (p_product->>'regular_price')::numeric;
  v_exp := (p_product->>'expiry')::date;
  if nullif(trim(p_product->>'name'),'') is null or char_length(p_product->>'name') > 120
     or nullif(trim(p_product->>'brand'),'') is null or char_length(p_product->>'brand') > 80
     or v_cat not in ('Perros','Gatos','No convencionales','Insumos clínicos')
     or nullif(trim(p_product->>'lot'),'') is null
     or char_length(coalesce(p_product->>'city','')) > 60 or char_length(coalesce(p_product->>'product_type','')) > 60
     or char_length(coalesce(p_product->>'life_stage','')) > 40 then
    raise exception 'Revisa los datos del producto.';
  end if;
  if v_price is null or v_price <= 0 or v_regular is null or v_regular <= v_price then
    raise exception 'El precio normal debe ser mayor que el precio de oferta.';
  end if;
  if v_exp is null or v_exp < (now() at time zone 'America/Santiago')::date then
    raise exception 'No se puede enviar un producto vencido.';
  end if;
  if coalesce((p_product->>'stock')::int, -1) < 0 then raise exception 'Revisa el stock.'; end if;

  if p_id is null then
    insert into private.products (seller_id, name, brand, city, category, species, product_type, life_stage,
      price, regular_price, discount_percent, expiration_date, lot, stock, status)
    values (v_seller, trim(p_product->>'name'), trim(p_product->>'brand'), nullif(trim(p_product->>'city'),''), v_cat,
      case when v_cat in ('Perros','Gatos') then array[v_cat] end, p_product->>'product_type', p_product->>'life_stage',
      v_price, v_regular, round((1 - v_price / v_regular) * 100, 2), v_exp, trim(p_product->>'lot'),
      (p_product->>'stock')::int, 'pending')
    returning id into v_id;
  else
    update private.products set name = trim(p_product->>'name'), brand = trim(p_product->>'brand'),
      city = nullif(trim(p_product->>'city'),''), category = v_cat,
      species = case when v_cat in ('Perros','Gatos') then array[v_cat] end,
      product_type = p_product->>'product_type', life_stage = p_product->>'life_stage',
      price = v_price, regular_price = v_regular, discount_percent = round((1 - v_price / v_regular) * 100, 2),
      expiration_date = v_exp, lot = trim(p_product->>'lot'), stock = (p_product->>'stock')::int,
      status = 'pending', is_sponsored = false, reviewed_by = null, reviewed_at = null
    where id = p_id and seller_id = v_seller
    returning id into v_id;
    if v_id is null then raise exception 'No encontramos ese producto entre tus publicaciones.'; end if;
  end if;
  return v_id;
end; $$;

-- Solicitudes de banner patrocinado (no cobran nada).
create or replace function public.request_sponsorship(p_product_id uuid, p_days integer)
returns void language plpgsql security definer set search_path = '' as $$
declare v_seller uuid := private.current_seller_id();
begin
  if v_seller is null then raise exception 'Solo los vendedores aprobados pueden solicitar promoción.'; end if;
  if p_days not in (3,7,14) then raise exception 'Elige 3, 7 o 14 días.'; end if;
  if not exists (select 1 from private.products where id = p_product_id and seller_id = v_seller and status = 'approved') then
    raise exception 'Selecciona una de tus publicaciones aprobadas.';
  end if;
  if exists (select 1 from private.sponsored_requests where product_id = p_product_id and status = 'pending') then
    raise exception 'Ya existe una solicitud pendiente para este producto.';
  end if;
  insert into private.sponsored_requests (seller_id, product_id, days) values (v_seller, p_product_id, p_days);
end; $$;

create or replace function public.list_my_sponsorship_requests()
returns table (id uuid, product_id uuid, days integer, status text, created_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select r.id, r.product_id, r.days, private.label('sponsor', r.status), r.created_at
  from private.sponsored_requests r where r.seller_id = private.current_seller_id()
  order by r.created_at desc;
$$;

-- Pedido: precios y stock se toman de la base, nunca del navegador.
-- Todavía no hay pago: queda "Pendiente de pago" y no descuenta stock.
create or replace function public.create_order(p_items jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); v_order uuid; v_code text; v_total numeric := 0; it record; p private.products;
begin
  if v_uid is null then raise exception 'Inicia sesión para registrar tu pedido.'; end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 or jsonb_array_length(p_items) > 50 then
    raise exception 'Tu canasta está vacía.';
  end if;
  if (select count(*) from private.orders where customer_user_id = v_uid and created_at > now() - interval '1 hour') >= 20 then
    raise exception 'Registraste muchos pedidos seguidos. Inténtalo más tarde.';
  end if;
  v_code := private.random_code('PM-');
  insert into private.orders (customer_user_id, order_number) values (v_uid, v_code) returning id into v_order;
  for it in select (e->>'product_id')::uuid as product_id, sum((e->>'quantity')::int)::int as qty
            from jsonb_array_elements(p_items) e group by 1 loop
    if it.qty is null or it.qty < 1 or it.qty > 99 then raise exception 'Cantidad no válida.'; end if;
    select pr.* into p from private.products pr join private.sellers s on s.id = pr.seller_id and s.status = 'active'
     where pr.id = it.product_id and pr.status = 'approved'
       and (pr.expiration_date is null or pr.expiration_date >= (now() at time zone 'America/Santiago')::date);
    if p.id is null then raise exception 'Uno de los productos ya no está disponible. Actualiza la página.'; end if;
    if p.stock < it.qty then raise exception 'No hay stock suficiente de %.', p.name; end if;
    insert into private.order_items (order_id, product_id, seller_id, product_name_snapshot, quantity, unit_price, line_total)
    values (v_order, p.id, p.seller_id, p.name, it.qty, p.price, p.price * it.qty);
    v_total := v_total + p.price * it.qty;
    p := null;
  end loop;
  update private.orders set subtotal = v_total, total = v_total where id = v_order;
  return jsonb_build_object('code', v_code, 'total', v_total);
end; $$;

create or replace function public.list_my_orders()
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'code', o.order_number, 'status', private.label('order', o.status), 'total', o.total,
           'created_at', o.created_at,
           'items', (select coalesce(jsonb_agg(jsonb_build_object('product_name', i.product_name_snapshot,
                       'quantity', i.quantity, 'unit_price', i.unit_price)), '[]'::jsonb)
                     from private.order_items i where i.order_id = o.id))
         order by o.created_at desc), '[]'::jsonb)
  from private.orders o where o.customer_user_id = (select auth.uid());
$$;

-- Centro de ayuda (también sin sesión).
create or replace function public.create_support_case(p_profile_type text, p_email text, p_phone text, p_subject text, p_message text)
returns text language plpgsql security definer set search_path = '' as $$
declare v_code text; v_email text := lower(trim(p_email));
begin
  if p_profile_type not in ('Comprador','Vendedor') or v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or char_length(v_email) > 254
     or nullif(trim(p_subject),'') is null or char_length(p_subject) > 80
     or nullif(trim(p_message),'') is null or char_length(p_message) > 3000 or char_length(coalesce(p_phone,'')) > 30 then
    raise exception 'Revisa los datos de tu consulta.';
  end if;
  if (select count(*) from private.support_tickets where contact_email = v_email and created_at > now() - interval '1 hour') >= 5 then
    raise exception 'Ya enviaste varias consultas con este correo. Espera un momento antes de enviar otra.';
  end if;
  v_code := private.random_code('PM-');
  insert into private.support_tickets (customer_user_id, ticket_number, subject, message, contact_email, contact_phone, profile_type)
  values ((select auth.uid()), v_code, trim(p_subject), trim(p_message), v_email, nullif(trim(p_phone),''), p_profile_type);
  return v_code;
end; $$;

create or replace function public.list_my_support_cases()
returns table (code text, status text, subject text, message text, created_at timestamptz, profile_type text)
language sql stable security definer set search_path = '' as $$
  select t.ticket_number, private.label('ticket', t.status), t.subject, t.message, t.created_at, t.profile_type
  from private.support_tickets t where t.customer_user_id = (select auth.uid())
  order by t.created_at desc;
$$;

-- Seguimiento con código + el mismo correo.
create or replace function public.track_support_case(p_code text, p_email text)
returns table (code text, status text, subject text, message text, created_at timestamptz, profile_type text)
language sql stable security definer set search_path = '' as $$
  select t.ticket_number, private.label('ticket', t.status), t.subject, t.message, t.created_at, t.profile_type
  from private.support_tickets t
  where t.ticket_number = upper(trim(p_code)) and t.contact_email = lower(trim(p_email));
$$;

-- ---------------------------------------------------------------------
-- 6. Revisión por administradores (quedan en la auditoría)
-- ---------------------------------------------------------------------
create or replace function public.admin_review_seller_application(p_application_id uuid, p_decision text, p_notes text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare a private.seller_applications;
begin
  if not private.is_admin() then raise exception 'Acceso solo para administradores.'; end if;
  if p_decision not in ('approved','rejected','under_review','suspended') then raise exception 'Decisión no válida.'; end if;
  update private.seller_applications set status = p_decision, reviewed_by = (select auth.uid()), reviewed_at = now(),
         review_notes = p_notes where id = p_application_id returning * into a;
  if a.id is null then raise exception 'Postulación no encontrada.'; end if;
  if p_decision = 'approved' then
    insert into private.sellers (user_id, application_id, business_name, status)
    values (a.applicant_user_id, a.id, a.business_name, 'active')
    on conflict (application_id) do update set status = 'active', business_name = excluded.business_name;
  elsif p_decision in ('rejected','suspended') then
    update private.sellers set status = 'suspended' where application_id = a.id;
  end if;
  perform private.audit('seller_application_' || p_decision, 'seller_application', a.id::text, jsonb_build_object('notes', p_notes));
end; $$;

create or replace function public.admin_review_product(p_product_id uuid, p_decision text, p_notes text default null)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_admin() then raise exception 'Acceso solo para administradores.'; end if;
  if p_decision not in ('approved','rejected','paused','archived') then raise exception 'Decisión no válida.'; end if;
  update private.products set status = p_decision, reviewed_by = (select auth.uid()), reviewed_at = now(), review_notes = p_notes
   where id = p_product_id;
  if not found then raise exception 'Producto no encontrado.'; end if;
  perform private.audit('product_' || p_decision, 'product', p_product_id::text, jsonb_build_object('notes', p_notes));
end; $$;

create or replace function public.admin_list_pending()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_admin() then raise exception 'Acceso solo para administradores.'; end if;
  return jsonb_build_object(
    'seller_applications', (select coalesce(jsonb_agg(to_jsonb(a) order by a.created_at), '[]'::jsonb)
                            from private.seller_applications a where a.status in ('pending','under_review')),
    'products', (select coalesce(jsonb_agg(to_jsonb(p) order by p.updated_at), '[]'::jsonb)
                 from private.products p where p.status = 'pending'),
    'sponsored_requests', (select coalesce(jsonb_agg(to_jsonb(r) order by r.created_at), '[]'::jsonb)
                           from private.sponsored_requests r where r.status = 'pending'));
end; $$;

-- ---------------------------------------------------------------------
-- 7. Permisos: nada privado para el público; solo estas funciones.
-- ---------------------------------------------------------------------
revoke all on schema private from public, anon, authenticated;
revoke all on all functions in schema private from public, anon, authenticated;
alter default privileges in schema public revoke execute on functions from public;

do $$ declare f text; begin
  foreach f in array array[
    'list_products()', 'get_my_profile()', 'update_my_buyer_profile(text,text)',
    'update_my_seller_profile(text,text,text,text,text,text)', 'list_my_products()', 'save_my_product(uuid,jsonb)',
    'request_sponsorship(uuid,integer)', 'list_my_sponsorship_requests()', 'create_order(jsonb)', 'list_my_orders()',
    'create_support_case(text,text,text,text,text)', 'list_my_support_cases()', 'track_support_case(text,text)',
    'admin_review_seller_application(uuid,text,text)', 'admin_review_product(uuid,text,text)', 'admin_list_pending()'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
grant execute on function public.list_products() to anon;
grant execute on function public.create_support_case(text,text,text,text,text) to anon;
grant execute on function public.track_support_case(text,text) to anon;
