-- =====================================================================
-- Paw Mart · Reclamos con advertencias, boleta o factura por vendedor y
-- eliminación de cuenta desde el perfil.
-- Solo agrega tablas, espacios privados de archivos, reglas y funciones.
-- No borra ni reescribe datos existentes.
-- Decisiones de Ángelo: no hay contacto directo comprador-vendedor (todo
-- pasa por Paw Mart); devoluciones solo por producto dañado o equivocado,
-- respetando la Ley del Consumidor; el vendedor responde primero y Paw Mart
-- decide si no hay acuerdo; el vendedor recibe una advertencia y Ángelo
-- decide la suspensión; cada vendedor sube su boleta o factura al pedido;
-- la cuenta se elimina desde el perfil y los pedidos quedan sin datos
-- personales.
-- =====================================================================

-- 1. Espacios privados de archivos ------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('claim-photos', 'claim-photos', false, 5242880, array['image/jpeg','image/png','image/webp']),
       ('invoices', 'invoices', false, 5242880, array['image/jpeg','image/png','image/webp','application/pdf'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

-- 2. Tablas ------------------------------------------------------------
create table if not exists private.claims (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  order_id uuid not null references private.orders(id) on delete cascade,
  seller_id uuid references private.sellers(id) on delete set null,
  seller_name_snapshot text not null,
  customer_user_id uuid references auth.users(id) on delete set null,
  reason text not null check (reason in ('damaged','wrong','missing','other')),
  requested text not null check (requested in ('replacement','refund','other')),
  description text not null check (char_length(description) between 10 and 1500),
  photo_paths text[] not null default '{}' check (cardinality(photo_paths) <= 3),
  status text not null default 'open' check (status in
    ('open','seller_accepted','seller_rejected','escalated','resolved','decided_buyer','decided_seller','withdrawn')),
  seller_response text check (seller_response is null or char_length(seller_response) <= 1500),
  seller_responded_at timestamptz,
  buyer_escalation text check (buyer_escalation is null or char_length(buyer_escalation) <= 1500),
  escalated_at timestamptz,
  admin_decision text check (admin_decision is null or char_length(admin_decision) <= 1500),
  decided_by uuid references auth.users(id),
  decided_at timestamptz,
  closed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table private.claims enable row level security;
create unique index if not exists claims_one_active_per_seller on private.claims (order_id, seller_id)
  where status in ('open','seller_accepted','seller_rejected','escalated');
create index if not exists claims_order_idx on private.claims (order_id);
create index if not exists claims_seller_idx on private.claims (seller_id);
create index if not exists claims_customer_idx on private.claims (customer_user_id);
create index if not exists claims_decided_by_idx on private.claims (decided_by);
create index if not exists claims_status_idx on private.claims (status);
drop trigger if exists claims_touch on private.claims;
create trigger claims_touch before update on private.claims
  for each row execute function private.touch_updated_at();

create table if not exists private.seller_warnings (
  id uuid primary key default gen_random_uuid(),
  seller_id uuid not null references private.sellers(id) on delete cascade,
  claim_id uuid references private.claims(id) on delete set null,
  reason text not null check (char_length(reason) between 5 and 600),
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now()
);
alter table private.seller_warnings enable row level security;
create index if not exists seller_warnings_seller_idx on private.seller_warnings (seller_id);
create index if not exists seller_warnings_claim_idx on private.seller_warnings (claim_id);
create index if not exists seller_warnings_created_by_idx on private.seller_warnings (created_by);

create table if not exists private.order_invoices (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references private.orders(id) on delete cascade,
  seller_id uuid references private.sellers(id) on delete set null,
  doc_type text not null check (doc_type in ('boleta','factura')),
  doc_number text not null check (char_length(doc_number) between 1 and 40),
  file_path text not null,
  uploaded_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (order_id, seller_id)
);
alter table private.order_invoices enable row level security;
create index if not exists order_invoices_seller_idx on private.order_invoices (seller_id);
create index if not exists order_invoices_uploaded_by_idx on private.order_invoices (uploaded_by);
drop trigger if exists order_invoices_touch on private.order_invoices;
create trigger order_invoices_touch before update on private.order_invoices
  for each row execute function private.touch_updated_at();

-- 3. Textos ------------------------------------------------------------
create or replace function private.claim_label(p_status text)
returns text language sql immutable set search_path = '' as $$
  select case p_status
    when 'open' then 'Esperando respuesta del vendedor'
    when 'seller_accepted' then 'El vendedor propuso una solución'
    when 'seller_rejected' then 'El vendedor no aceptó el reclamo'
    when 'escalated' then 'En revisión por Paw Mart'
    when 'resolved' then 'Resuelto con acuerdo'
    when 'decided_buyer' then 'Paw Mart resolvió a favor del comprador'
    when 'decided_seller' then 'Paw Mart resolvió a favor del vendedor'
    when 'withdrawn' then 'Retirado por el comprador' end;
$$;

create or replace function private.claim_reason_label(p_reason text)
returns text language sql immutable set search_path = '' as $$
  select case p_reason when 'damaged' then 'Producto dañado o defectuoso' when 'wrong' then 'Producto distinto al pedido'
    when 'missing' then 'No llegó o falta un producto' when 'other' then 'Otro problema' end;
$$;

create or replace function private.claim_requested_label(p_req text)
returns text language sql immutable set search_path = '' as $$
  select case p_req when 'replacement' then 'Cambio del producto' when 'refund' then 'Devolución del dinero'
    when 'other' then 'Otra solución' end;
$$;

create or replace function private.claim_is_active(p_status text)
returns boolean language sql immutable set search_path = '' as $$
  select p_status in ('open','seller_accepted','seller_rejected','escalated');
$$;

-- 4. Reclamos: datos para cada vista -----------------------------------
create or replace function private.claim_json(c private.claims, p_view text)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', c.id, 'code', c.code, 'order_code', o.order_number,
    'order_status', o.status, 'order_status_label', private.label('order', o.status),
    'seller', c.seller_name_snapshot, 'reason', c.reason, 'reason_label', private.claim_reason_label(c.reason),
    'requested', c.requested, 'requested_label', private.claim_requested_label(c.requested),
    'description', c.description, 'photos', to_jsonb(c.photo_paths),
    'status', c.status, 'status_label', private.claim_label(c.status), 'active', private.claim_is_active(c.status),
    'seller_response', c.seller_response, 'seller_responded_at', c.seller_responded_at,
    'buyer_escalation', c.buyer_escalation, 'escalated_at', c.escalated_at,
    'admin_decision', c.admin_decision, 'decided_at', c.decided_at, 'closed_at', c.closed_at,
    'created_at', c.created_at,
    'days_open', floor(extract(epoch from (coalesce(c.closed_at, now()) - c.created_at)) / 86400)::int,
    'items', (select coalesce(jsonb_agg(jsonb_build_object('product_name', i.product_name_snapshot, 'quantity', i.quantity)
                order by i.product_name_snapshot), '[]'::jsonb)
              from private.order_items i where i.order_id = c.order_id and i.seller_id is not distinct from c.seller_id),
    'buyer_name', case when p_view in ('seller','admin') then o.buyer_name end,
    'buyer_email', case when p_view = 'admin' then o.buyer_email end,
    'buyer_phone', case when p_view = 'admin' then o.buyer_phone end,
    'guest', o.is_guest,
    'seller_id', case when p_view = 'admin' then c.seller_id end,
    'seller_status', case when p_view = 'admin' then (select s.status from private.sellers s where s.id = c.seller_id) end,
    'seller_warnings', case when p_view = 'admin' then (select count(*) from private.seller_warnings w where w.seller_id = c.seller_id) end,
    'warned', exists (select 1 from private.seller_warnings w where w.claim_id = c.id))
  from private.orders o where o.id = c.order_id;
$$;

-- ¿Es esta persona la compradora del pedido? (con cuenta, o invitada con su correo)
create or replace function private.claim_buyer_can(o private.orders, p_email text)
returns boolean language sql stable security definer set search_path = '' as $$
  select case
    when (select auth.uid()) is not null and o.customer_user_id = (select auth.uid()) then true
    when o.customer_user_id is null and nullif(trim(coalesce(p_email, '')), '') is not null
         and lower(o.buyer_email) = lower(trim(p_email)) then true
    else false end;
$$;

-- 5. Comprador: crear, ver y responder reclamos ------------------------
create or replace function public.create_claim(p_order_code text, p_data jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); o private.orders; v_seller uuid; v_seller_name text; v_n int;
        v_reason text := p_data->>'reason'; v_req text := p_data->>'requested';
        v_desc text := nullif(trim(coalesce(p_data->>'description', '')), ''); v_photos text[] := '{}';
        v_since timestamptz; v_code text; c private.claims;
begin
  select * into o from private.orders where order_number = upper(trim(coalesce(p_order_code, '')));
  if o.id is null or not private.claim_buyer_can(o, p_data->>'email') then
    raise exception 'No encontramos ese pedido. Revisa el código%.', case when v_uid is null then ' y el correo' else '' end;
  end if;
  if o.status not in ('paid','processing','dispatched','delivered') then
    raise exception 'Solo puedes reclamar por pedidos pagados (este está «%»).', private.label('order', o.status);
  end if;
  if v_reason is null or v_reason not in ('damaged','wrong','missing','other') then raise exception 'Elige el motivo del reclamo.'; end if;
  if v_req is null or v_req not in ('replacement','refund','other') then raise exception 'Elige qué solución pides.'; end if;
  if v_desc is null or char_length(v_desc) < 10 then raise exception 'Cuéntanos qué pasó (al menos 10 caracteres).'; end if;
  if char_length(v_desc) > 1500 then raise exception 'La descripción es muy larga (máximo 1.500 caracteres).'; end if;

  -- Vendedor del reclamo: el que eligió el comprador, o el único del pedido.
  select count(distinct i.seller_id) into v_n from private.order_items i where i.order_id = o.id;
  if nullif(trim(coalesce(p_data->>'seller', '')), '') is not null then
    select x.seller_id, x.name into v_seller, v_seller_name from (
      select sh.seller_id, sh.seller_name_snapshot as name from private.order_shipments sh
       where sh.order_id = o.id and sh.seller_name_snapshot = trim(p_data->>'seller')
      union
      select s.id, s.business_name from private.order_items i join private.sellers s on s.id = i.seller_id
       where i.order_id = o.id and s.business_name = trim(p_data->>'seller')) x limit 1;
  elsif v_n = 1 then
    select i.seller_id, coalesce(sh.seller_name_snapshot, s.business_name) into v_seller, v_seller_name
      from private.order_items i left join private.sellers s on s.id = i.seller_id
      left join private.order_shipments sh on sh.order_id = o.id and sh.seller_id = i.seller_id
     where i.order_id = o.id limit 1;
  end if;
  if v_seller_name is null then raise exception 'Elige el vendedor de los productos con problemas.'; end if;

  -- Plazo: garantía legal de 6 meses desde la entrega (o desde la compra).
  select coalesce(max(sh.delivered_at), o.created_at) into v_since
    from private.order_shipments sh where sh.order_id = o.id and sh.seller_id is not distinct from v_seller;
  if v_since < now() - interval '6 months' then
    raise exception 'Pasaron más de 6 meses desde la entrega. Escríbenos desde el Centro de ayuda.';
  end if;
  if exists (select 1 from private.claims x where x.order_id = o.id and x.seller_id is not distinct from v_seller
             and private.claim_is_active(x.status)) then
    raise exception 'Ya tienes un reclamo abierto por este pedido con %. Revísalo en «Mis pedidos».', v_seller_name;
  end if;
  if (select count(*) from private.claims x where x.order_id = o.id) >= 5 then
    raise exception 'Este pedido ya tiene varios reclamos. Escríbenos desde el Centro de ayuda.';
  end if;

  if jsonb_array_length(coalesce(p_data->'photo_paths', '[]'::jsonb)) > 0 then
    if v_uid is null then raise exception 'Para adjuntar fotos, inicia sesión.'; end if;
    v_photos := private.valid_private_files('claim-photos', p_data->'photo_paths', 0, 3);
  end if;

  v_code := private.random_code('RC-');
  insert into private.claims (code, order_id, seller_id, seller_name_snapshot, customer_user_id, reason, requested, description, photo_paths)
  values (v_code, o.id, v_seller, v_seller_name, o.customer_user_id, v_reason, v_req, v_desc, v_photos)
  returning * into c;
  perform private.audit('claim_created', 'claim', c.id::text, jsonb_build_object('code', v_code, 'order', o.order_number,
    'reason', v_reason, 'guest', v_uid is null));
  return private.claim_json(c, 'buyer');
end; $$;

create or replace function public.list_my_claims()
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(private.claim_json(c, 'buyer') order by c.created_at desc), '[]'::jsonb)
  from private.claims c join private.orders o on o.id = c.order_id
  where o.customer_user_id = (select auth.uid()) and (select auth.uid()) is not null;
$$;

-- Para compras como invitado: código del pedido y correo.
create or replace function public.list_order_claims_guest(p_order_code text, p_email text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare o private.orders;
begin
  select * into o from private.orders where order_number = upper(trim(coalesce(p_order_code, '')));
  if o.id is null or o.customer_user_id is not null or not private.claim_buyer_can(o, p_email) then
    raise exception 'No encontramos un pedido con ese código y correo.';
  end if;
  return (select coalesce(jsonb_agg(private.claim_json(c, 'buyer') order by c.created_at desc), '[]'::jsonb)
          from private.claims c where c.order_id = o.id);
end; $$;

create or replace function public.buyer_claim_action(p_claim_code text, p_action text, p_text text default null, p_email text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c private.claims; o private.orders; v_text text := nullif(trim(coalesce(p_text, '')), '');
begin
  select * into c from private.claims where code = upper(trim(coalesce(p_claim_code, ''))) for update;
  if c.id is not null then select * into o from private.orders where id = c.order_id; end if;
  if c.id is null or not private.claim_buyer_can(o, p_email) then raise exception 'No encontramos ese reclamo.'; end if;
  if not private.claim_is_active(c.status) then raise exception 'Este reclamo ya está cerrado.'; end if;
  if char_length(coalesce(v_text, '')) > 1500 then raise exception 'El texto es muy largo (máximo 1.500 caracteres).'; end if;
  if p_action = 'accept' then
    if c.status <> 'seller_accepted' then raise exception 'Aún no hay una solución del vendedor para aceptar.'; end if;
    update private.claims set status = 'resolved', closed_at = now() where id = c.id returning * into c;
  elsif p_action = 'escalate' then
    if c.status = 'escalated' then raise exception 'Paw Mart ya está revisando este reclamo.'; end if;
    if c.status = 'open' and c.created_at > now() - interval '3 days' then
      raise exception 'El vendedor tiene 3 días para responder. Si no responde, podrás pedir que Paw Mart decida.';
    end if;
    if v_text is null or char_length(v_text) < 5 then raise exception 'Cuéntanos por qué no estás de acuerdo.'; end if;
    update private.claims set status = 'escalated', buyer_escalation = v_text, escalated_at = now() where id = c.id returning * into c;
  elsif p_action = 'withdraw' then
    update private.claims set status = 'withdrawn', closed_at = now() where id = c.id returning * into c;
  else
    raise exception 'Acción no válida.';
  end if;
  perform private.audit('claim_buyer_' || p_action, 'claim', c.id::text, jsonb_build_object('code', c.code));
  return private.claim_json(c, 'buyer');
end; $$;

-- 6. Vendedor: ver y responder reclamos; ver sus advertencias ----------
create or replace function public.list_my_sale_claims()
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(private.claim_json(c, 'seller') order by c.created_at desc), '[]'::jsonb)
  from private.claims c where c.seller_id = private.current_seller_id();
$$;

create or replace function public.seller_respond_claim(p_claim_code text, p_decision text, p_text text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_seller uuid := private.current_seller_id(); c private.claims; v_text text := nullif(trim(coalesce(p_text, '')), '');
begin
  if v_seller is null then raise exception 'Solo los vendedores aprobados pueden responder reclamos.'; end if;
  select * into c from private.claims where code = upper(trim(coalesce(p_claim_code, ''))) and seller_id = v_seller for update;
  if c.id is null then raise exception 'No encontramos ese reclamo entre tus ventas.'; end if;
  if c.status <> 'open' then raise exception 'Este reclamo ya tiene respuesta («%»).', private.claim_label(c.status); end if;
  if p_decision not in ('accept','reject') then raise exception 'Respuesta no válida.'; end if;
  if v_text is null or char_length(v_text) < 5 then
    raise exception '%', case when p_decision = 'accept' then 'Explica la solución que ofreces (cambio, devolución u otra).'
                              else 'Explica por qué no aceptas el reclamo.' end;
  end if;
  if char_length(v_text) > 1500 then raise exception 'La respuesta es muy larga (máximo 1.500 caracteres).'; end if;
  update private.claims set status = case when p_decision = 'accept' then 'seller_accepted' else 'seller_rejected' end,
         seller_response = v_text, seller_responded_at = now()
   where id = c.id returning * into c;
  perform private.audit('claim_seller_' || p_decision, 'claim', c.id::text, jsonb_build_object('code', c.code));
  return private.claim_json(c, 'seller');
end; $$;

create or replace function public.list_my_warnings()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('seller_status', s.status,
    'warnings', (select coalesce(jsonb_agg(jsonb_build_object('reason', w.reason, 'created_at', w.created_at,
                   'claim_code', (select c.code from private.claims c where c.id = w.claim_id)) order by w.created_at desc), '[]'::jsonb)
                 from private.seller_warnings w where w.seller_id = s.id))
  from private.sellers s where s.user_id = (select auth.uid()) and (select auth.uid()) is not null
  order by s.created_at desc limit 1;
$$;

-- 7. Paw Mart: lista, decisión, advertencias y suspensión --------------
create or replace function public.admin_list_claims(p_filter text default 'active')
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_admin() then raise exception 'Acceso solo para administradores.'; end if;
  if coalesce(p_filter, 'all') not in ('active','escalated','closed','all') then raise exception 'Filtro no válido.'; end if;
  return (select coalesce(jsonb_agg(private.claim_json(c, 'admin')
            order by case c.status when 'escalated' then 0 when 'seller_rejected' then 1 when 'open' then 2 when 'seller_accepted' then 3 else 4 end,
                     c.created_at desc), '[]'::jsonb)
          from (select * from private.claims x
                where case coalesce(p_filter, 'all')
                        when 'active' then private.claim_is_active(x.status)
                        when 'escalated' then x.status in ('escalated','seller_rejected')
                        when 'closed' then not private.claim_is_active(x.status)
                        else true end
                order by x.created_at desc limit 300) c);
end; $$;

create or replace function public.admin_decide_claim(p_claim_id uuid, p_decision text, p_notes text, p_warn boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c private.claims; v_notes text := nullif(trim(coalesce(p_notes, '')), '');
begin
  if not private.is_admin() then raise exception 'Acceso solo para administradores.'; end if;
  if p_decision not in ('buyer','seller') then raise exception 'Decisión no válida.'; end if;
  if v_notes is null or char_length(v_notes) < 5 then raise exception 'Escribe tu decisión: la verán el comprador y el vendedor.'; end if;
  if char_length(v_notes) > 1500 then raise exception 'La decisión es muy larga (máximo 1.500 caracteres).'; end if;
  select * into c from private.claims where id = p_claim_id for update;
  if c.id is null then raise exception 'Reclamo no encontrado.'; end if;
  if not private.claim_is_active(c.status) then raise exception 'Este reclamo ya está cerrado.'; end if;
  update private.claims set status = case when p_decision = 'buyer' then 'decided_buyer' else 'decided_seller' end,
         admin_decision = v_notes, decided_by = (select auth.uid()), decided_at = now(), closed_at = now()
   where id = c.id returning * into c;
  if p_decision = 'buyer' and coalesce(p_warn, false) and c.seller_id is not null then
    insert into private.seller_warnings (seller_id, claim_id, reason, created_by)
    values (c.seller_id, c.id, left('Reclamo ' || c.code || ': ' || v_notes, 600), (select auth.uid()));
  end if;
  perform private.audit('claim_decided_' || p_decision, 'claim', c.id::text,
    jsonb_build_object('code', c.code, 'notes', v_notes, 'warning', p_decision = 'buyer' and coalesce(p_warn, false)));
  return private.claim_json(c, 'admin');
end; $$;

create or replace function public.admin_warn_seller(p_seller_id uuid, p_reason text)
returns text language plpgsql security definer set search_path = '' as $$
declare v_reason text := nullif(trim(coalesce(p_reason, '')), ''); s private.sellers;
begin
  if not private.is_admin() then raise exception 'Acceso solo para administradores.'; end if;
  if v_reason is null or char_length(v_reason) < 5 then raise exception 'Escribe el motivo de la advertencia (lo verá el vendedor).'; end if;
  if char_length(v_reason) > 600 then raise exception 'El motivo es muy largo (máximo 600 caracteres).'; end if;
  select * into s from private.sellers where id = p_seller_id;
  if s.id is null then raise exception 'Vendedor no encontrado.'; end if;
  insert into private.seller_warnings (seller_id, reason, created_by) values (s.id, v_reason, (select auth.uid()));
  perform private.audit('seller_warned', 'seller', s.id::text, jsonb_build_object('reason', v_reason));
  return 'Advertencia registrada para ' || s.business_name || '.';
end; $$;

create or replace function public.admin_set_seller_status(p_seller_id uuid, p_status text, p_notes text default null)
returns text language plpgsql security definer set search_path = '' as $$
declare s private.sellers; v_notes text := nullif(trim(coalesce(p_notes, '')), ''); v_app text;
begin
  if not private.is_admin() then raise exception 'Acceso solo para administradores.'; end if;
  if p_status not in ('active','suspended') then raise exception 'Estado no válido.'; end if;
  select * into s from private.sellers where id = p_seller_id for update;
  if s.id is null then raise exception 'Vendedor no encontrado.'; end if;
  if s.status = 'closed' then raise exception 'Esta tienda fue cerrada porque el vendedor eliminó su cuenta.'; end if;
  if p_status = 'suspended' and v_notes is null then raise exception 'Escribe el motivo de la suspensión.'; end if;
  if p_status = 'active' then
    select a.status into v_app from private.seller_applications a where a.id = s.application_id;
    if v_app is distinct from 'approved' then
      raise exception 'La solicitud de este vendedor no está aprobada. Revísala en «Solicitudes de vendedores».';
    end if;
  end if;
  update private.sellers set status = p_status where id = s.id;
  perform private.audit('seller_' || case when p_status = 'active' then 'reactivated' else 'suspended' end,
    'seller', s.id::text, jsonb_build_object('notes', v_notes));
  return case when p_status = 'active' then s.business_name || ' quedó activo: sus productos aprobados vuelven a la tienda.'
              else s.business_name || ' quedó suspendido: sus productos ya no se muestran y no puede vender.' end;
end; $$;

-- Gestión de vendedores: se agregan advertencias y reclamos.
create or replace function public.admin_list_sellers()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_admin() then raise exception 'Acceso solo para administradores.'; end if;
  return (select coalesce(jsonb_agg(private.verification_json(a) || jsonb_build_object(
      'seller_status', s.status, 'created_at', a.created_at,
      'products', (select count(*) from private.products p where p.seller_id = s.id),
      'rx_products', (select count(*) from private.products p where p.seller_id = s.id and p.requires_prescription),
      'seller_id', s.id,
      'warnings', (select count(*) from private.seller_warnings w where w.seller_id = s.id),
      'last_warning', (select jsonb_build_object('reason', w.reason, 'created_at', w.created_at) from private.seller_warnings w
                       where w.seller_id = s.id order by w.created_at desc limit 1),
      'active_claims', (select count(*) from private.claims c where c.seller_id = s.id and private.claim_is_active(c.status)),
      'claims', (select count(*) from private.claims c where c.seller_id = s.id))
    order by case a.verification_status when 'submitted' then 0 when 'incomplete' then 1 when 'rejected' then 2 else 3 end, a.created_at desc), '[]'::jsonb)
    from private.seller_applications a left join private.sellers s on s.application_id = a.id);
end; $$;

-- 8. Boleta o factura de cada vendedor ---------------------------------
create or replace function public.seller_save_invoice(p_order_code text, p_doc_type text, p_doc_number text, p_paths jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_seller uuid := private.current_seller_id(); o private.orders; v_files text[]; v_old text; v_num text := nullif(trim(coalesce(p_doc_number, '')), '');
begin
  if v_seller is null then raise exception 'Solo los vendedores aprobados pueden subir boletas o facturas.'; end if;
  select * into o from private.orders where order_number = upper(trim(coalesce(p_order_code, '')));
  if o.id is null or not exists (select 1 from private.order_items i where i.order_id = o.id and i.seller_id = v_seller) then
    raise exception 'No encontramos ese pedido entre tus ventas.';
  end if;
  if o.status not in ('paid','processing','dispatched','delivered') then
    raise exception 'Sube la boleta o factura cuando el pedido esté pagado (este está «%»).', private.label('order', o.status);
  end if;
  if p_doc_type not in ('boleta','factura') then raise exception 'Elige si es boleta o factura.'; end if;
  if v_num is null or char_length(v_num) > 40 then raise exception 'Escribe el número del documento.'; end if;
  v_files := private.valid_private_files('invoices', p_paths, 1, 1);
  select file_path into v_old from private.order_invoices where order_id = o.id and seller_id = v_seller;
  insert into private.order_invoices (order_id, seller_id, doc_type, doc_number, file_path, uploaded_by)
  values (o.id, v_seller, p_doc_type, v_num, v_files[1], (select auth.uid()))
  on conflict (order_id, seller_id) do update set doc_type = excluded.doc_type, doc_number = excluded.doc_number,
    file_path = excluded.file_path, uploaded_by = excluded.uploaded_by;
  perform private.audit('invoice_uploaded', 'order', o.id::text,
    jsonb_build_object('code', o.order_number, 'seller', v_seller, 'type', p_doc_type, 'number', v_num, 'replaced', v_old is not null));
  return jsonb_build_object('code', o.order_number, 'doc_type', p_doc_type, 'doc_number', v_num,
    'file', v_files[1], 'replaced_file', case when v_old is distinct from v_files[1] then v_old end);
end; $$;

create or replace function private.invoice_json(v private.order_invoices)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('code', o.order_number,
    'seller', coalesce((select sh.seller_name_snapshot from private.order_shipments sh where sh.order_id = v.order_id and sh.seller_id = v.seller_id limit 1),
                       (select s.business_name from private.sellers s where s.id = v.seller_id)),
    'doc_type', v.doc_type, 'doc_label', case v.doc_type when 'boleta' then 'Boleta' else 'Factura' end,
    'doc_number', v.doc_number, 'file', v.file_path, 'uploaded_at', v.updated_at)
  from private.orders o where o.id = v.order_id;
$$;

create or replace function public.list_my_sale_invoices()
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(private.invoice_json(v) order by v.updated_at desc), '[]'::jsonb)
  from private.order_invoices v where v.seller_id = private.current_seller_id();
$$;

create or replace function public.list_my_order_invoices()
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(private.invoice_json(v) order by v.updated_at desc), '[]'::jsonb)
  from private.order_invoices v join private.orders o on o.id = v.order_id
  where o.customer_user_id = (select auth.uid()) and (select auth.uid()) is not null;
$$;

create or replace function public.admin_list_invoices()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_admin() then raise exception 'Acceso solo para administradores.'; end if;
  return (select coalesce(jsonb_agg(private.invoice_json(v) order by v.updated_at desc), '[]'::jsonb)
          from (select * from private.order_invoices order by updated_at desc limit 1000) v);
end; $$;

-- Seguir mi pedido (invitado): también muestra documentos y reclamos.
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
    'invoices', (select coalesce(jsonb_agg(private.invoice_json(v) - 'file'), '[]'::jsonb) from private.order_invoices v where v.order_id = o.id),
    'claims', case when o.customer_user_id is null then
                (select coalesce(jsonb_agg(private.claim_json(c, 'buyer') - 'photos' order by c.created_at desc), '[]'::jsonb)
                 from private.claims c where c.order_id = o.id) else '[]'::jsonb end);
end; $$;

-- 9. Quién puede ver cada archivo y cuándo está en uso ----------------
create or replace function public.can_read_claim_file(p_name text)
returns boolean language sql stable security definer set search_path = '' as $$
  select (select auth.uid()) is not null and (
    (storage.foldername(p_name))[1] = (select auth.uid())::text
    or private.is_admin()
    or exists (select 1 from private.claims c where p_name = any(c.photo_paths) and c.seller_id = private.current_seller_id()));
$$;

create or replace function public.can_read_invoice_file(p_name text)
returns boolean language sql stable security definer set search_path = '' as $$
  select (select auth.uid()) is not null and (
    (storage.foldername(p_name))[1] = (select auth.uid())::text
    or private.is_admin()
    or exists (select 1 from private.order_invoices v join private.orders o on o.id = v.order_id
               where v.file_path = p_name and o.customer_user_id = (select auth.uid())));
$$;

create or replace function public.private_file_in_use(p_bucket text, p_name text)
returns boolean language sql stable security definer set search_path = '' as $$
  select case p_bucket
    when 'prescriptions' then exists (select 1 from private.order_prescriptions r where p_name = any(r.file_paths))
    when 'seller-documents' then exists (select 1 from private.seller_applications a
                                         where a.business_doc_path = p_name or a.sanitary_doc_path = p_name)
    when 'claim-photos' then exists (select 1 from private.claims c where p_name = any(c.photo_paths))
    when 'invoices' then exists (select 1 from private.order_invoices v where v.file_path = p_name)
    else true end;
$$;

drop policy if exists "paw_mart_claims_insert_own" on storage.objects;
drop policy if exists "paw_mart_claims_select" on storage.objects;
drop policy if exists "paw_mart_claims_delete_unused" on storage.objects;
drop policy if exists "paw_mart_invoices_insert_own" on storage.objects;
drop policy if exists "paw_mart_invoices_select" on storage.objects;
drop policy if exists "paw_mart_invoices_delete_unused" on storage.objects;

create policy "paw_mart_claims_insert_own" on storage.objects for insert to authenticated
  with check (bucket_id = 'claim-photos'
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and array_length(storage.foldername(name), 1) = 1
    and lower(storage.extension(name)) in ('jpg','jpeg','png','webp'));
create policy "paw_mart_claims_select" on storage.objects for select to authenticated
  using (bucket_id = 'claim-photos' and (select public.can_read_claim_file(name)));
create policy "paw_mart_claims_delete_unused" on storage.objects for delete to authenticated
  using (bucket_id = 'claim-photos' and (storage.foldername(name))[1] = (select auth.uid())::text
         and not (select public.private_file_in_use('claim-photos', name)));

create policy "paw_mart_invoices_insert_own" on storage.objects for insert to authenticated
  with check (bucket_id = 'invoices'
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and array_length(storage.foldername(name), 1) = 1
    and lower(storage.extension(name)) in ('jpg','jpeg','png','webp','pdf'));
create policy "paw_mart_invoices_select" on storage.objects for select to authenticated
  using (bucket_id = 'invoices' and (select public.can_read_invoice_file(name)));
create policy "paw_mart_invoices_delete_unused" on storage.objects for delete to authenticated
  using (bucket_id = 'invoices' and (storage.foldername(name))[1] = (select auth.uid())::text
         and not (select public.private_file_in_use('invoices', name)));

-- 10. Eliminar mi cuenta ------------------------------------------------
-- Revisa qué impide eliminar la cuenta (pedidos o reclamos en curso).
create or replace function private.account_deletion_blockers(p_uid uuid)
returns text[] language plpgsql stable security definer set search_path = '' as $$
declare v_out text[] := '{}'; v_n int; v_seller uuid;
begin
  if exists (select 1 from private.admin_users a where a.user_id = p_uid) then
    v_out := array_append(v_out, 'Las cuentas de administración de Paw Mart no se eliminan desde aquí.');
  end if;
  select count(*) into v_n from private.orders o where o.customer_user_id = p_uid and o.status in ('pending','paid','processing','dispatched');
  if v_n > 0 then v_out := array_append(v_out, format('Tienes %s pedido(s) en curso. Espera a que se entreguen o se cancelen.', v_n)); end if;
  select count(*) into v_n from private.claims c join private.orders o on o.id = c.order_id
   where o.customer_user_id = p_uid and private.claim_is_active(c.status);
  if v_n > 0 then v_out := array_append(v_out, format('Tienes %s reclamo(s) abierto(s) como comprador.', v_n)); end if;
  for v_seller in select s.id from private.sellers s where s.user_id = p_uid loop
    select count(distinct o.id) into v_n from private.order_items i join private.orders o on o.id = i.order_id
     where i.seller_id = v_seller and o.status in ('pending','paid','processing','dispatched');
    if v_n > 0 then v_out := array_append(v_out, format('Tu tienda tiene %s venta(s) en curso. Termina esos envíos primero.', v_n)); end if;
    select count(*) into v_n from private.claims c where c.seller_id = v_seller and private.claim_is_active(c.status);
    if v_n > 0 then v_out := array_append(v_out, format('Tu tienda tiene %s reclamo(s) abierto(s).', v_n)); end if;
  end loop;
  return v_out;
end; $$;

create or replace function public.get_my_account_deletion_check()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid());
begin
  if v_uid is null then raise exception 'Inicia sesión para revisar tu cuenta.'; end if;
  return jsonb_build_object('blockers', to_jsonb(private.account_deletion_blockers(v_uid)),
    'is_seller', exists (select 1 from private.sellers s where s.user_id = v_uid)
                 or exists (select 1 from private.seller_applications a where a.applicant_user_id = v_uid),
    'orders', (select count(*) from private.orders o where o.customer_user_id = v_uid));
end; $$;

create or replace function public.delete_my_account(p_confirm text)
returns text language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); v_blockers text[]; v_orders int; v_seller boolean;
begin
  if v_uid is null then raise exception 'Inicia sesión para eliminar tu cuenta.'; end if;
  if upper(trim(coalesce(p_confirm, ''))) <> 'ELIMINAR' then raise exception 'Escribe ELIMINAR para confirmar.'; end if;
  v_blockers := private.account_deletion_blockers(v_uid);
  if cardinality(v_blockers) > 0 then raise exception '%', array_to_string(v_blockers, ' '); end if;

  -- Pedidos: se conservan para el historial y los documentos de los
  -- vendedores, pero sin nombre, RUT, correo, teléfono ni dirección.
  update private.orders set buyer_name = 'Cuenta eliminada', buyer_rut = null, buyer_email = null, buyer_phone = null,
         shipping_data = jsonb_strip_nulls(jsonb_build_object('region', shipping_data->>'region', 'commune', shipping_data->>'commune'))
   where customer_user_id = v_uid;
  get diagnostics v_orders = row_count;
  update private.support_tickets set contact_email = null, contact_phone = null where customer_user_id = v_uid;
  delete from private.stock_alerts where user_id = v_uid;
  delete from private.customers where user_id = v_uid;

  -- Vendedor: la tienda se cierra y sus productos se archivan. Los datos
  -- tributarios de la tienda se conservan por las ventas ya realizadas.
  v_seller := exists (select 1 from private.sellers s where s.user_id = v_uid)
              or exists (select 1 from private.seller_applications a where a.applicant_user_id = v_uid);
  update private.products set status = 'archived', is_sponsored = false
   where seller_id in (select s.id from private.sellers s where s.user_id = v_uid) and status <> 'archived';
  update private.sellers set status = 'closed' where user_id = v_uid;
  update private.seller_applications set contact_name = 'Cuenta eliminada', phone = null,
         email = 'eliminada-' || id::text || '@pawmart.invalid',
         status = case when status in ('pending','under_review') then 'rejected' else status end,
         review_notes = case when status in ('pending','under_review') then 'Cuenta eliminada por su titular.' else review_notes end
   where applicant_user_id = v_uid;

  -- Acceso: se quita el correo y la clave, y se cierran las sesiones.
  update auth.users set email = 'eliminada-' || v_uid::text || '@pawmart.invalid', phone = null,
         encrypted_password = '', raw_user_meta_data = '{}'::jsonb,
         banned_until = '2999-12-31 00:00:00+00', updated_at = now()
   where id = v_uid;
  delete from auth.identities where user_id = v_uid;
  delete from auth.mfa_factors where user_id = v_uid;
  delete from auth.refresh_tokens where user_id = v_uid::text;
  delete from auth.sessions where user_id = v_uid;

  insert into private.audit_log (actor_user_id, actor_email, action, entity_type, entity_id, details)
  values (v_uid, null, 'account_deleted', 'account', v_uid::text, jsonb_build_object('orders_kept', v_orders, 'seller', v_seller));
  return 'Tu cuenta fue eliminada.';
end; $$;

-- 11. Permisos -------------------------------------------------------
revoke all on function private.claim_label(text) from public, anon, authenticated;
revoke all on function private.claim_reason_label(text) from public, anon, authenticated;
revoke all on function private.claim_requested_label(text) from public, anon, authenticated;
revoke all on function private.claim_is_active(text) from public, anon, authenticated;
revoke all on function private.claim_json(private.claims, text) from public, anon, authenticated;
revoke all on function private.claim_buyer_can(private.orders, text) from public, anon, authenticated;
revoke all on function private.invoice_json(private.order_invoices) from public, anon, authenticated;
revoke all on function private.account_deletion_blockers(uuid) from public, anon, authenticated;
do $$ declare f text; begin
  foreach f in array array['list_my_claims()', 'list_my_sale_claims()', 'seller_respond_claim(text,text,text)', 'list_my_warnings()',
    'admin_list_claims(text)', 'admin_decide_claim(uuid,text,text,boolean)', 'admin_warn_seller(uuid,text)',
    'admin_set_seller_status(uuid,text,text)', 'admin_list_sellers()', 'seller_save_invoice(text,text,text,jsonb)',
    'list_my_sale_invoices()', 'list_my_order_invoices()', 'admin_list_invoices()', 'can_read_claim_file(text)',
    'can_read_invoice_file(text)', 'private_file_in_use(text,text)', 'get_my_account_deletion_check()', 'delete_my_account(text)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
  foreach f in array array['create_claim(text,jsonb)', 'list_order_claims_guest(text,text)',
    'buyer_claim_action(text,text,text,text)', 'track_order(text,text)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to anon, authenticated', f);
  end loop;
end $$;
