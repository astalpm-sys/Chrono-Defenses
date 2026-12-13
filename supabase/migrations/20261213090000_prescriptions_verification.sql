-- =====================================================================
-- Paw Mart · Recetas médicas veterinarias y verificación de vendedores.
-- Solo agrega tablas, columnas, espacios privados de archivos, reglas y
-- funciones. No borra ni reescribe datos.
-- Decisiones de Ángelo: se venden medicamentos con receta; el comprador
-- sube su receta a un espacio privado; la valida el equipo de Paw Mart
-- (veterinarios) o el vendedor antes del envío. Cada vendedor elige si es
-- empresa o persona natural y entrega datos, RUT, documento comercial y,
-- si vende medicamentos, su autorización sanitaria. Él aprueba.
-- =====================================================================

-- 1. Espacios privados de archivos ------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('prescriptions', 'prescriptions', false, 5242880,
        array['image/jpeg','image/png','image/webp','application/pdf']),
       ('seller-documents', 'seller-documents', false, 10485760,
        array['image/jpeg','image/png','image/webp','application/pdf'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

-- 2. Columnas nuevas (opcionales o con valor por defecto) -------------
alter table private.products add column if not exists requires_prescription boolean not null default false;

alter table private.seller_applications
  add column if not exists seller_type text check (seller_type is null or seller_type in ('empresa','persona_natural')),
  add column if not exists legal_name text check (legal_name is null or char_length(legal_name) <= 150),
  add column if not exists rut_normalized text,
  add column if not exists legal_rep_name text check (legal_rep_name is null or char_length(legal_rep_name) <= 120),
  add column if not exists business_activity text check (business_activity is null or char_length(business_activity) <= 150),
  add column if not exists fiscal_address text check (fiscal_address is null or char_length(fiscal_address) <= 200),
  add column if not exists fiscal_region text,
  add column if not exists sells_medicines boolean not null default false,
  add column if not exists business_doc_path text,
  add column if not exists sanitary_doc_path text,
  add column if not exists sanitary_auth_number text check (sanitary_auth_number is null or char_length(sanitary_auth_number) <= 80),
  add column if not exists technical_director text check (technical_director is null or char_length(technical_director) <= 120),
  add column if not exists verification_status text not null default 'incomplete',
  add column if not exists verification_notes text,
  add column if not exists verification_submitted_at timestamptz,
  add column if not exists verification_reviewed_at timestamptz,
  add column if not exists verification_reviewed_by uuid references auth.users(id);
do $$ begin
  alter table private.seller_applications add constraint seller_applications_verification_status_ok
    check (verification_status in ('incomplete','submitted','approved','rejected'));
exception when duplicate_object then null; end $$;
create unique index if not exists seller_applications_rut_unique
  on private.seller_applications (rut_normalized) where rut_normalized is not null;
create index if not exists seller_applications_verif_reviewer_idx on private.seller_applications (verification_reviewed_by);

-- 3. Recetas de cada pedido (una por vendedor con productos con receta)
create table if not exists private.order_prescriptions (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references private.orders(id) on delete cascade,
  seller_id uuid references private.sellers(id) on delete set null,
  file_paths text[] not null check (cardinality(file_paths) between 1 and 3),
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  reviewer_role text check (reviewer_role is null or reviewer_role in ('equipo','vendedor')),
  reviewed_by uuid references auth.users(id),
  reviewed_at timestamptz,
  review_notes text check (review_notes is null or char_length(review_notes) <= 300),
  uploaded_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (order_id, seller_id)
);
alter table private.order_prescriptions enable row level security;
create index if not exists order_prescriptions_seller_idx on private.order_prescriptions (seller_id);
create index if not exists order_prescriptions_reviewer_idx on private.order_prescriptions (reviewed_by);
create index if not exists order_prescriptions_status_idx on private.order_prescriptions (status);
drop trigger if exists order_prescriptions_touch on private.order_prescriptions;
create trigger order_prescriptions_touch before update on private.order_prescriptions
  for each row execute function private.touch_updated_at();

-- 4. Textos y reglas de apoyo ----------------------------------------
create or replace function private.rx_label(p_status text)
returns text language sql immutable set search_path = '' as $$
  select case p_status when 'pending' then 'Receta por validar' when 'approved' then 'Receta aprobada'
    when 'rejected' then 'Receta rechazada' end;
$$;

create or replace function private.verification_label(p_status text)
returns text language sql immutable set search_path = '' as $$
  select case p_status when 'incomplete' then 'Verificación pendiente' when 'submitted' then 'Verificación en revisión'
    when 'approved' then 'Verificado' when 'rejected' then 'Verificación rechazada' end;
$$;

-- ¿Puede este vendedor vender productos con receta?
create or replace function private.seller_can_sell_rx(p_seller uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from private.sellers s join private.seller_applications a on a.id = s.application_id
    where s.id = p_seller and s.status = 'active' and a.verification_status = 'approved'
      and a.sells_medicines and a.sanitary_doc_path is not null);
$$;

-- Valida archivos subidos por la cuenta actual a un espacio privado.
create or replace function private.valid_private_files(p_bucket text, p_paths jsonb, p_min int, p_max int)
returns text[] language plpgsql stable security definer set search_path = '' as $$
declare v_uid text := (select auth.uid())::text; v_out text[] := '{}'; v_path text;
begin
  if v_uid is null then raise exception 'Inicia sesión para subir archivos.'; end if;
  if p_paths is null or jsonb_typeof(p_paths) <> 'array' then p_paths := '[]'::jsonb; end if;
  if jsonb_array_length(p_paths) < p_min then raise exception 'Falta subir el archivo.'; end if;
  if jsonb_array_length(p_paths) > p_max then raise exception 'Puedes subir hasta % archivos.', p_max; end if;
  for v_path in select distinct jsonb_array_elements_text(p_paths) loop
    if v_path !~ ('^' || v_uid || '/[A-Za-z0-9_-]{1,80}\.(jpg|jpeg|png|webp|pdf)$')
       or not exists (select 1 from storage.objects o where o.bucket_id = p_bucket and o.name = v_path) then
      raise exception 'Uno de los archivos no es válido. Vuelve a subirlo.';
    end if;
    v_out := v_out || v_path;
  end loop;
  return v_out;
end; $$;

-- Quién puede ver cada archivo (lo usan las reglas del espacio).
create or replace function public.can_read_prescription_file(p_name text)
returns boolean language sql stable security definer set search_path = '' as $$
  select (select auth.uid()) is not null and (
    (storage.foldername(p_name))[1] = (select auth.uid())::text
    or private.is_admin()
    or exists (select 1 from private.order_prescriptions r
               where p_name = any(r.file_paths) and r.seller_id = private.current_seller_id()));
$$;

create or replace function public.can_read_seller_document(p_name text)
returns boolean language sql stable security definer set search_path = '' as $$
  select (select auth.uid()) is not null and (
    (storage.foldername(p_name))[1] = (select auth.uid())::text or private.is_admin());
$$;

create or replace function public.private_file_in_use(p_bucket text, p_name text)
returns boolean language sql stable security definer set search_path = '' as $$
  select case p_bucket
    when 'prescriptions' then exists (select 1 from private.order_prescriptions r where p_name = any(r.file_paths))
    when 'seller-documents' then exists (select 1 from private.seller_applications a
                                         where a.business_doc_path = p_name or a.sanitary_doc_path = p_name)
    else true end;
$$;

-- 5. Reglas de los espacios privados ---------------------------------
drop policy if exists "paw_mart_rx_insert_own" on storage.objects;
drop policy if exists "paw_mart_rx_select" on storage.objects;
drop policy if exists "paw_mart_rx_delete_unused" on storage.objects;
drop policy if exists "paw_mart_docs_insert_own" on storage.objects;
drop policy if exists "paw_mart_docs_select" on storage.objects;
drop policy if exists "paw_mart_docs_delete_unused" on storage.objects;

create policy "paw_mart_rx_insert_own" on storage.objects for insert to authenticated
  with check (bucket_id = 'prescriptions'
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and array_length(storage.foldername(name), 1) = 1
    and lower(storage.extension(name)) in ('jpg','jpeg','png','webp','pdf'));
create policy "paw_mart_rx_select" on storage.objects for select to authenticated
  using (bucket_id = 'prescriptions' and (select public.can_read_prescription_file(name)));
create policy "paw_mart_rx_delete_unused" on storage.objects for delete to authenticated
  using (bucket_id = 'prescriptions' and (storage.foldername(name))[1] = (select auth.uid())::text
         and not (select public.private_file_in_use('prescriptions', name)));

create policy "paw_mart_docs_insert_own" on storage.objects for insert to authenticated
  with check (bucket_id = 'seller-documents'
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and array_length(storage.foldername(name), 1) = 1
    and lower(storage.extension(name)) in ('jpg','jpeg','png','webp','pdf'));
create policy "paw_mart_docs_select" on storage.objects for select to authenticated
  using (bucket_id = 'seller-documents' and (select public.can_read_seller_document(name)));
create policy "paw_mart_docs_delete_unused" on storage.objects for delete to authenticated
  using (bucket_id = 'seller-documents' and (storage.foldername(name))[1] = (select auth.uid())::text
         and not (select public.private_file_in_use('seller-documents', name)));

-- 6. No se envía nada con receta sin validar --------------------------
create or replace function private.guard_rx_shipment()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status in ('shipped','delivered') and old.status not in ('shipped','delivered')
     and exists (select 1 from private.order_prescriptions r
                 where r.order_id = new.order_id and r.seller_id is not distinct from new.seller_id and r.status <> 'approved') then
    raise exception 'La receta de este pedido aún no está aprobada. Valídala antes de enviarlo.';
  end if;
  return new;
end; $$;
drop trigger if exists order_shipments_guard_rx on private.order_shipments;
create trigger order_shipments_guard_rx before update of status on private.order_shipments
  for each row execute function private.guard_rx_shipment();

create or replace function private.guard_rx_order()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status in ('dispatched','delivered') and old.status not in ('dispatched','delivered')
     and exists (select 1 from private.order_prescriptions r where r.order_id = new.id and r.status <> 'approved') then
    raise exception 'Este pedido tiene una receta sin aprobar. Valídala antes de despacharlo.';
  end if;
  return new;
end; $$;
drop trigger if exists orders_guard_rx on private.orders;
create trigger orders_guard_rx before update of status on private.orders
  for each row execute function private.guard_rx_order();

-- 7. Catálogo: marca de receta; se oculta si el vendedor no tiene permiso
drop function if exists public.list_products();
create function public.list_products()
returns table (id uuid, name text, brand text, city text, category text, species text, product_type text,
               life_stage text, price numeric, regular_price numeric, expiry date, lot text, stock integer,
               icon text, status text, sponsored boolean, created_at timestamptz, image_url text, image_urls text[],
               species_list text[], seller_id uuid, seller_name text, package_size text, weight text,
               active_ingredient text, dose text, datasheet_url text, requires_prescription boolean)
language sql stable security definer set search_path = '' as $$
  select p.id, p.name, p.brand, p.city, p.category, p.species[1], p.product_type, p.life_stage, p.price,
         p.regular_price, p.expiration_date, p.lot, p.stock, p.icon, private.label('product', p.status),
         p.is_sponsored, p.created_at, p.image_urls[1], p.image_urls,
         coalesce(p.species, '{}'), p.seller_id, s.business_name, p.package_size, p.weight,
         p.active_ingredient, p.dose, p.datasheet_url, p.requires_prescription
  from private.products p join private.sellers s on s.id = p.seller_id and s.status = 'active'
  where p.status = 'approved'
    and (p.expiration_date is null or p.expiration_date >= (now() at time zone 'America/Santiago')::date)
    and (not p.requires_prescription or private.seller_can_sell_rx(p.seller_id))
  order by (p.stock > 0) desc, p.is_sponsored desc, p.created_at desc;
$$;
revoke all on function public.list_products() from public, anon, authenticated;
grant execute on function public.list_products() to anon, authenticated;

drop function if exists public.list_my_products();
create function public.list_my_products()
returns table (id uuid, name text, brand text, city text, category text, species text, product_type text,
               life_stage text, price numeric, regular_price numeric, expiry date, lot text, stock integer,
               icon text, status text, sponsored boolean, updated_at timestamptz, image_url text, image_urls text[],
               species_list text[], package_size text, weight text, active_ingredient text, dose text,
               datasheet_url text, days_to_expiry integer, expired boolean, requires_prescription boolean, rx_hidden boolean)
language sql stable security definer set search_path = '' as $$
  select p.id, p.name, p.brand, p.city, p.category, p.species[1], p.product_type, p.life_stage, p.price,
         p.regular_price, p.expiration_date, p.lot, p.stock, p.icon, private.label('product', p.status),
         p.is_sponsored, p.updated_at, p.image_urls[1], p.image_urls,
         coalesce(p.species, '{}'), p.package_size, p.weight, p.active_ingredient, p.dose, p.datasheet_url,
         (p.expiration_date - (now() at time zone 'America/Santiago')::date),
         coalesce(p.expiration_date < (now() at time zone 'America/Santiago')::date, false),
         p.requires_prescription, p.requires_prescription and not private.seller_can_sell_rx(p.seller_id)
  from private.products p
  where p.seller_id = private.current_seller_id()
  order by p.updated_at desc;
$$;
revoke all on function public.list_my_products() from public, anon, authenticated;
grant execute on function public.list_my_products() to authenticated;

-- 8. Guardar producto: marca «requiere receta» ------------------------
create or replace function public.save_my_product(p_id uuid, p_product jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_seller uuid := private.current_seller_id(); v_id uuid; v_price numeric; v_regular numeric; v_exp date;
        v_images text[]; v_has_images boolean := p_product ? 'image_urls'; v_species text[]; v_type text;
        v_cat text; v_url text := nullif(trim(coalesce(p_product->>'datasheet_url','')),''); v_rx boolean; v_rx_before boolean;
begin
  if v_seller is null then raise exception 'Solo los vendedores aprobados pueden publicar productos.'; end if;
  v_price := (p_product->>'price')::numeric; v_regular := (p_product->>'regular_price')::numeric;
  v_exp := (p_product->>'expiry')::date;

  -- Especies: lista nueva; si llega el formato antiguo (category) se traduce.
  if jsonb_typeof(p_product->'species') = 'array' then
    select coalesce(array_agg(distinct x), '{}') into v_species
    from jsonb_array_elements_text(p_product->'species') x;
  else
    v_species := case p_product->>'category'
      when 'Perros' then array['Perros'] when 'Gatos' then array['Gatos']
      when 'No convencionales' then array['Aves','Roedores','Conejos','Reptiles']
      when 'Insumos clínicos' then array['Perros','Gatos'] else '{}' end;
  end if;
  if cardinality(v_species) = 0 or not (v_species <@ private.species_list()) then
    raise exception 'Elige al menos una especie de la lista.';
  end if;
  v_cat := case when cardinality(v_species) = 1 then v_species[1] else 'Varias especies' end;

  select c.name into v_type from private.categories c
  where lower(c.name) = lower(trim(coalesce(p_product->>'product_type',''))) and c.status = 'active';
  if v_type is null then raise exception 'Elige una categoría de la lista.'; end if;

  if nullif(trim(p_product->>'name'),'') is null or char_length(p_product->>'name') > 120
     or nullif(trim(p_product->>'brand'),'') is null or char_length(p_product->>'brand') > 80
     or nullif(trim(p_product->>'lot'),'') is null
     or char_length(coalesce(p_product->>'city','')) > 60
     or char_length(coalesce(p_product->>'life_stage','')) > 40
     or char_length(coalesce(p_product->>'package_size','')) > 60
     or char_length(coalesce(p_product->>'weight','')) > 40
     or char_length(coalesce(p_product->>'active_ingredient','')) > 120
     or char_length(coalesce(p_product->>'dose','')) > 200 then
    raise exception 'Revisa los datos del producto.';
  end if;
  if v_url is not null and (v_url !~ '^https://' or char_length(v_url) > 500) then
    raise exception 'El enlace de la ficha técnica debe empezar con https://';
  end if;
  if v_price is null or v_price <= 0 or v_regular is null or v_regular <= v_price then
    raise exception 'El precio normal debe ser mayor que el precio de oferta.';
  end if;
  if v_exp is null or v_exp < (now() at time zone 'America/Santiago')::date then
    raise exception 'No se puede enviar un producto vencido.';
  end if;
  if coalesce((p_product->>'stock')::int, -1) < 0 then raise exception 'Revisa el stock.'; end if;
  if v_has_images then v_images := private.valid_product_images(v_seller, p_product->'image_urls'); end if;
  if (v_has_images and coalesce(cardinality(v_images), 0) < 1)
     or (not v_has_images and (p_id is null or not exists (
           select 1 from private.products x where x.id = p_id and x.seller_id = v_seller and cardinality(x.image_urls) >= 1))) then
    raise exception 'Agrega al menos una foto del producto.';
  end if;

  -- Receta: si no viene el dato (página antigua) se conserva el valor actual.
  -- Marcar un producto nuevo con receta exige el permiso; uno que ya la
  -- tenía se puede seguir editando (queda oculto mientras falte el permiso).
  select x.requires_prescription into v_rx_before from private.products x where x.id = p_id and x.seller_id = v_seller;
  if p_product ? 'requires_prescription' then
    v_rx := coalesce((p_product->>'requires_prescription')::boolean, false);
  else
    v_rx := coalesce(v_rx_before, false);
  end if;
  if v_rx and not coalesce(v_rx_before, false) and not private.seller_can_sell_rx(v_seller) then
    raise exception 'Para publicar productos con receta, completa tu verificación con la autorización sanitaria y espera la aprobación de Paw Mart.';
  end if;

  if p_id is null then
    insert into private.products (seller_id, name, brand, city, category, species, product_type, life_stage,
      price, regular_price, discount_percent, expiration_date, lot, stock, status, image_urls,
      package_size, weight, active_ingredient, dose, datasheet_url, requires_prescription)
    values (v_seller, trim(p_product->>'name'), trim(p_product->>'brand'), nullif(trim(p_product->>'city'),''), v_cat,
      v_species, v_type, p_product->>'life_stage',
      v_price, v_regular, round((1 - v_price / v_regular) * 100, 2), v_exp, trim(p_product->>'lot'),
      (p_product->>'stock')::int, 'pending', coalesce(v_images, '{}'),
      nullif(trim(coalesce(p_product->>'package_size','')),''), nullif(trim(coalesce(p_product->>'weight','')),''),
      nullif(trim(coalesce(p_product->>'active_ingredient','')),''), nullif(trim(coalesce(p_product->>'dose','')),''), v_url, v_rx)
    returning id into v_id;
  else
    update private.products set name = trim(p_product->>'name'), brand = trim(p_product->>'brand'),
      city = nullif(trim(p_product->>'city'),''), category = v_cat, species = v_species,
      product_type = v_type, life_stage = p_product->>'life_stage',
      price = v_price, regular_price = v_regular, discount_percent = round((1 - v_price / v_regular) * 100, 2),
      expiration_date = v_exp, lot = trim(p_product->>'lot'), stock = (p_product->>'stock')::int,
      image_urls = case when v_has_images then v_images else image_urls end,
      package_size = nullif(trim(coalesce(p_product->>'package_size','')),''),
      weight = nullif(trim(coalesce(p_product->>'weight','')),''),
      active_ingredient = nullif(trim(coalesce(p_product->>'active_ingredient','')),''),
      dose = nullif(trim(coalesce(p_product->>'dose','')),''), datasheet_url = v_url, requires_prescription = v_rx,
      status = 'pending', is_sponsored = false, reviewed_by = null, reviewed_at = null
    where id = p_id and seller_id = v_seller
    returning id into v_id;
    if v_id is null then raise exception 'Producto no encontrado.'; end if;
  end if;
  return v_id;
end; $$;
revoke all on function public.save_my_product(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.save_my_product(uuid, jsonb) to authenticated;

-- El equipo (veterinarios) puede marcar o desmarcar la receta de un producto.
create or replace function public.admin_set_product_prescription(p_product_id uuid, p_required boolean)
returns text language plpgsql security definer set search_path = '' as $$
declare p private.products;
begin
  if not private.is_admin() then raise exception 'Acceso solo para administradores.'; end if;
  update private.products set requires_prescription = coalesce(p_required, false) where id = p_product_id returning * into p;
  if p.id is null then raise exception 'Producto no encontrado.'; end if;
  perform private.audit('product_prescription_' || case when p.requires_prescription then 'required' else 'not_required' end,
    'product', p.id::text, jsonb_build_object('name', p.name));
  return case when p.requires_prescription then 'Marcado: requiere receta.' else 'Marcado: venta sin receta.' end;
end; $$;

-- 9. Compra: los productos con receta piden cuenta y receta -----------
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
  insert into private.orders (customer_user_id, order_number, buyer_rut, buyer_name, buyer_email, buyer_phone, is_guest, shipping_data)
  values (v_uid, v_code, v_rut, v_name, v_email, v_phone, v_uid is null,
          jsonb_build_object('region', v_region, 'commune', v_commune, 'address', v_address, 'notes', v_notes))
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

  if v_has_rx then
    insert into private.order_prescriptions (order_id, seller_id, file_paths)
    select distinct v_order, i.seller_id, v_rx_files
      from private.order_items i join private.products pr on pr.id = i.product_id and pr.requires_prescription
     where i.order_id = v_order;
  end if;

  select coalesce(sum(shipping_cost), 0) into v_ship from private.order_shipments where order_id = v_order;
  update private.orders set subtotal = v_sub, shipping_total = v_ship, total = v_sub + v_ship where id = v_order;
  perform private.audit('order_created', 'order', v_order::text,
    jsonb_build_object('code', v_code, 'guest', v_uid is null, 'prescription', v_has_rx));
  return jsonb_build_object('code', v_code, 'subtotal', v_sub, 'shipping', v_ship, 'total', v_sub + v_ship,
    'guest', v_uid is null, 'prescription', v_has_rx);
end; $$;

-- El pedido antiguo (sin datos de despacho) no acepta productos con receta.
create or replace function public.create_order(p_items jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); v_order uuid; v_code text; v_total numeric := 0; it record; p private.products;
        v_my_seller uuid := private.current_seller_id();
begin
  if v_uid is null then raise exception 'Inicia sesión para registrar tu pedido.'; end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 or jsonb_array_length(p_items) > 50 then
    raise exception 'Tu canasta está vacía.';
  end if;
  if exists (select 1 from jsonb_array_elements(p_items) e
             join private.products pr on pr.id = (e->>'product_id')::uuid and pr.requires_prescription) then
    raise exception 'Tu canasta tiene productos que requieren receta. Actualiza la página para subir la receta.';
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
    if v_my_seller is not null and p.seller_id = v_my_seller then
      raise exception 'No puedes comprar tus propios productos (%). Quítalo de la canasta.', p.name;
    end if;
    if p.stock < it.qty then raise exception 'No hay stock suficiente de %.', p.name; end if;
    insert into private.order_items (order_id, product_id, seller_id, product_name_snapshot, quantity, unit_price, line_total)
    values (v_order, p.id, p.seller_id, p.name, it.qty, p.price, p.price * it.qty);
    v_total := v_total + p.price * it.qty;
    p := null;
  end loop;
  update private.orders set subtotal = v_total, total = v_total where id = v_order;
  return jsonb_build_object('code', v_code, 'total', v_total);
end; $$;

-- 10. Recetas: comprador, vendedor y equipo ---------------------------
create or replace function private.rx_json(r private.order_prescriptions, p_with_buyer boolean)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', r.id, 'code', o.order_number, 'order_status', o.status,
    'order_status_label', private.label('order', o.status),
    'seller', coalesce(s.business_name, sh.seller_name_snapshot), 'status', r.status, 'status_label', private.rx_label(r.status),
    'reviewer_role', r.reviewer_role, 'notes', r.review_notes, 'reviewed_at', r.reviewed_at, 'uploaded_at', r.uploaded_at,
    'files', to_jsonb(r.file_paths), 'shipment_status', sh.status,
    'items', (select coalesce(jsonb_agg(jsonb_build_object('product_name', i.product_name_snapshot, 'quantity', i.quantity)
                order by i.product_name_snapshot), '[]'::jsonb)
              from private.order_items i join private.products pr on pr.id = i.product_id and pr.requires_prescription
              where i.order_id = r.order_id and i.seller_id is not distinct from r.seller_id),
    'buyer_name', case when p_with_buyer then o.buyer_name end,
    'buyer_email', case when p_with_buyer and private.is_admin() then o.buyer_email end,
    'buyer_phone', case when p_with_buyer and private.is_admin() then o.buyer_phone end,
    'created_at', o.created_at)
  from private.orders o
  left join private.sellers s on s.id = r.seller_id
  left join private.order_shipments sh on sh.order_id = r.order_id and sh.seller_id is not distinct from r.seller_id
  where o.id = r.order_id;
$$;

create or replace function public.list_my_order_prescriptions()
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(private.rx_json(r, false) order by r.created_at desc), '[]'::jsonb)
  from private.order_prescriptions r join private.orders o on o.id = r.order_id
  where o.customer_user_id = (select auth.uid());
$$;

create or replace function public.resubmit_my_prescription(p_code text, p_paths jsonb)
returns text language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); o private.orders; v_files text[]; v_n int;
begin
  if v_uid is null then raise exception 'Inicia sesión para subir tu receta.'; end if;
  select * into o from private.orders where order_number = upper(trim(coalesce(p_code, ''))) and customer_user_id = v_uid;
  if o.id is null then raise exception 'No encontramos ese pedido en tu cuenta.'; end if;
  if o.status in ('cancelled','refunded','delivered') then raise exception 'Este pedido ya está cerrado.'; end if;
  v_files := private.valid_private_files('prescriptions', p_paths, 1, 3);
  update private.order_prescriptions set file_paths = v_files, status = 'pending', reviewer_role = null,
         reviewed_by = null, reviewed_at = null, uploaded_at = now()
   where order_id = o.id and status <> 'approved';
  get diagnostics v_n = row_count;
  if v_n = 0 then raise exception 'La receta de este pedido ya fue aprobada.'; end if;
  perform private.audit('prescription_resubmitted', 'order', o.id::text, jsonb_build_object('code', o.order_number));
  return 'Receta enviada. La revisarán antes del envío.';
end; $$;

create or replace function public.list_my_sale_prescriptions()
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(private.rx_json(r, true) order by r.created_at desc), '[]'::jsonb)
  from private.order_prescriptions r where r.seller_id = private.current_seller_id();
$$;

create or replace function public.admin_list_prescriptions(p_status text default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_admin() then raise exception 'Acceso solo para administradores.'; end if;
  if p_status is not null and p_status not in ('pending','approved','rejected') then raise exception 'Estado no válido.'; end if;
  return (select coalesce(jsonb_agg(x.j order by x.pend desc, x.created_at), '[]'::jsonb) from (
    select private.rx_json(r, true) as j, r.status = 'pending' as pend, r.created_at
    from private.order_prescriptions r where p_status is null or r.status = p_status
    order by r.created_at desc limit 300) x);
end; $$;

create or replace function public.review_prescription(p_id uuid, p_decision text, p_notes text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r private.order_prescriptions; v_admin boolean := private.is_admin(); v_seller uuid := private.current_seller_id();
        v_role text; v_notes text := nullif(trim(coalesce(p_notes, '')), ''); v_ship text; o private.orders;
begin
  select * into r from private.order_prescriptions where id = p_id for update;
  if r.id is null then raise exception 'Receta no encontrada.'; end if;
  if v_admin then v_role := 'equipo';
  elsif v_seller is not null and r.seller_id = v_seller then v_role := 'vendedor';
  else raise exception 'No puedes revisar esta receta.'; end if;
  if p_decision not in ('approved','rejected') then raise exception 'Decisión no válida.'; end if;
  if p_decision = 'rejected' and v_notes is null then raise exception 'Escribe el motivo del rechazo para que el comprador lo corrija.'; end if;
  if char_length(coalesce(v_notes, '')) > 300 then raise exception 'El comentario es muy largo.'; end if;
  select * into o from private.orders where id = r.order_id;
  if o.status in ('cancelled','refunded') then raise exception 'Este pedido está cancelado.'; end if;
  select status into v_ship from private.order_shipments where order_id = r.order_id and seller_id is not distinct from r.seller_id;
  if v_ship in ('shipped','delivered') then raise exception 'Este envío ya salió; la receta no se puede cambiar.'; end if;
  update private.order_prescriptions set status = p_decision, reviewer_role = v_role, reviewed_by = (select auth.uid()),
         reviewed_at = now(), review_notes = v_notes where id = r.id returning * into r;
  perform private.audit('prescription_' || p_decision, 'order', r.order_id::text,
    jsonb_build_object('code', o.order_number, 'seller', r.seller_id, 'role', v_role, 'notes', v_notes));
  return private.rx_json(r, true);
end; $$;

-- 11. Verificación del vendedor --------------------------------------
create or replace function private.verification_json(a private.seller_applications)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('application_id', a.id, 'business_name', a.business_name, 'contact_name', a.contact_name,
    'email', a.email, 'phone', a.phone, 'application_status', a.status,
    'application_status_label', private.label('application', a.status),
    'seller_type', a.seller_type, 'legal_name', a.legal_name,
    'rut', coalesce(a.rut_normalized, private.normalize_rut(a.tax_identifier)), 'legal_rep_name', a.legal_rep_name,
    'business_activity', a.business_activity,
    'fiscal_address', coalesce(a.fiscal_address, nullif(a.application_data->>'address', '')), 'fiscal_region', a.fiscal_region,
    'sells_medicines', a.sells_medicines, 'business_doc_path', a.business_doc_path, 'sanitary_doc_path', a.sanitary_doc_path,
    'sanitary_auth_number', a.sanitary_auth_number, 'technical_director', a.technical_director,
    'status', a.verification_status, 'status_label', private.verification_label(a.verification_status),
    'notes', a.verification_notes, 'submitted_at', a.verification_submitted_at, 'reviewed_at', a.verification_reviewed_at,
    'can_sell_rx', private.seller_can_sell_rx((select s.id from private.sellers s where s.application_id = a.id)),
    'regions', to_jsonb(private.region_list()));
$$;

create or replace function public.get_my_seller_verification()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare a private.seller_applications;
begin
  select * into a from private.seller_applications where applicant_user_id = (select auth.uid()) order by created_at desc limit 1;
  if a.id is null then raise exception 'Solo las cuentas de vendedor tienen verificación.'; end if;
  return private.verification_json(a);
end; $$;

create or replace function public.save_my_seller_verification(p_data jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); a private.seller_applications;
        v_type text := p_data->>'seller_type'; v_legal text := nullif(trim(coalesce(p_data->>'legal_name', '')), '');
        v_rut text := private.normalize_rut(p_data->>'rut'); v_rep text := nullif(trim(coalesce(p_data->>'legal_rep_name', '')), '');
        v_activity text := nullif(trim(coalesce(p_data->>'business_activity', '')), '');
        v_address text := nullif(trim(coalesce(p_data->>'fiscal_address', '')), ''); v_region text := p_data->>'fiscal_region';
        v_meds boolean := coalesce((p_data->>'sells_medicines')::boolean, false);
        v_auth text := nullif(trim(coalesce(p_data->>'sanitary_auth_number', '')), '');
        v_director text := nullif(trim(coalesce(p_data->>'technical_director', '')), '');
        v_doc text[]; v_sani text[]; v_owner uuid;
begin
  if v_uid is null then raise exception 'Inicia sesión para continuar.'; end if;
  select * into a from private.seller_applications where applicant_user_id = v_uid order by created_at desc limit 1 for update;
  if a.id is null then raise exception 'Solo las cuentas de vendedor tienen verificación.'; end if;
  if a.status in ('rejected','suspended') then raise exception 'Tu cuenta de vendedor no está activa. Escríbenos desde el Centro de ayuda.'; end if;
  if v_type is null or v_type not in ('empresa','persona_natural') then raise exception 'Elige si vendes como empresa o como persona natural.'; end if;
  if v_legal is null or char_length(v_legal) > 150 then
    raise exception '%', case when v_type = 'empresa' then 'Escribe la razón social.' else 'Escribe tu nombre completo.' end;
  end if;
  if v_rut is null then raise exception 'Revisa el RUT: el dígito verificador no coincide.'; end if;
  select applicant_user_id into v_owner from private.seller_applications where rut_normalized = v_rut and id <> a.id limit 1;
  if v_owner is not null then raise exception 'Ese RUT ya está registrado en otra cuenta de vendedor.'; end if;
  if v_type = 'empresa' and (v_rep is null or char_length(v_rep) > 120) then raise exception 'Escribe el nombre del representante legal.'; end if;
  if v_activity is null or char_length(v_activity) > 150 then raise exception 'Escribe el giro o actividad comercial.'; end if;
  if v_address is null or char_length(v_address) > 200 then raise exception 'Escribe la dirección comercial.'; end if;
  if v_region is null or not (v_region = any(private.region_list())) then raise exception 'Elige la región de tu dirección comercial.'; end if;
  v_doc := private.valid_private_files('seller-documents', coalesce(p_data->'business_doc_path_list', '[]'::jsonb), 1, 1);
  if v_meds then
    if v_auth is null or char_length(v_auth) > 80 then raise exception 'Escribe el número de tu autorización sanitaria.'; end if;
    if char_length(coalesce(v_director, '')) > 120 then raise exception 'El nombre del director técnico es muy largo.'; end if;
    v_sani := private.valid_private_files('seller-documents', coalesce(p_data->'sanitary_doc_path_list', '[]'::jsonb), 1, 1);
  end if;
  update private.seller_applications set seller_type = v_type, legal_name = v_legal, rut_normalized = v_rut,
         tax_identifier = v_rut, legal_rep_name = case when v_type = 'empresa' then v_rep end,
         business_activity = v_activity, fiscal_address = v_address, fiscal_region = v_region,
         sells_medicines = v_meds, business_doc_path = v_doc[1],
         sanitary_doc_path = case when v_meds then v_sani[1] end,
         sanitary_auth_number = case when v_meds then v_auth end,
         technical_director = case when v_meds then v_director end,
         verification_status = 'submitted', verification_submitted_at = now(), verification_notes = null,
         verification_reviewed_at = null, verification_reviewed_by = null
   where id = a.id returning * into a;
  perform private.audit('seller_verification_submitted', 'seller_application', a.id::text,
    jsonb_build_object('type', v_type, 'sells_medicines', v_meds));
  return private.verification_json(a);
end; $$;

create or replace function public.admin_review_seller_verification(p_application_id uuid, p_decision text, p_notes text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare a private.seller_applications; v_notes text := nullif(trim(coalesce(p_notes, '')), '');
begin
  if not private.is_admin() then raise exception 'Acceso solo para administradores.'; end if;
  if p_decision not in ('approved','rejected') then raise exception 'Decisión no válida.'; end if;
  if p_decision = 'rejected' and v_notes is null then raise exception 'Escribe qué debe corregir el vendedor.'; end if;
  select * into a from private.seller_applications where id = p_application_id for update;
  if a.id is null then raise exception 'Vendedor no encontrado.'; end if;
  if p_decision = 'approved' and a.verification_status not in ('submitted','approved') then
    raise exception 'Este vendedor aún no envía su verificación.';
  end if;
  update private.seller_applications set verification_status = p_decision, verification_notes = v_notes,
         verification_reviewed_at = now(), verification_reviewed_by = (select auth.uid())
   where id = a.id returning * into a;
  perform private.audit('seller_verification_' || p_decision, 'seller_application', a.id::text, jsonb_build_object('notes', v_notes));
  return private.verification_json(a);
end; $$;

create or replace function public.admin_list_sellers()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_admin() then raise exception 'Acceso solo para administradores.'; end if;
  return (select coalesce(jsonb_agg(private.verification_json(a) || jsonb_build_object(
      'seller_status', s.status, 'created_at', a.created_at,
      'products', (select count(*) from private.products p where p.seller_id = s.id),
      'rx_products', (select count(*) from private.products p where p.seller_id = s.id and p.requires_prescription))
    order by case a.verification_status when 'submitted' then 0 when 'incomplete' then 1 when 'rejected' then 2 else 3 end, a.created_at desc), '[]'::jsonb)
    from private.seller_applications a left join private.sellers s on s.application_id = a.id);
end; $$;

-- Aprobar a un vendedor nuevo exige su verificación enviada; al aprobarlo
-- también queda verificado.
create or replace function public.admin_review_seller_application(p_application_id uuid, p_decision text, p_notes text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare a private.seller_applications;
begin
  if not private.is_admin() then raise exception 'Acceso solo para administradores.'; end if;
  if p_decision not in ('approved','rejected','under_review','suspended') then raise exception 'Decisión no válida.'; end if;
  select * into a from private.seller_applications where id = p_application_id for update;
  if a.id is null then raise exception 'Postulación no encontrada.'; end if;
  if p_decision = 'approved' and a.verification_status not in ('submitted','approved') then
    raise exception 'Este vendedor aún no envía su verificación (RUT y documentos). Pídele que la complete en «Mi cuenta».';
  end if;
  update private.seller_applications set status = p_decision, reviewed_by = (select auth.uid()), reviewed_at = now(),
         review_notes = p_notes,
         verification_status = case when p_decision = 'approved' then 'approved' else verification_status end,
         verification_reviewed_at = case when p_decision = 'approved' and verification_status = 'submitted' then now() else verification_reviewed_at end,
         verification_reviewed_by = case when p_decision = 'approved' and verification_status = 'submitted' then (select auth.uid()) else verification_reviewed_by end
   where id = p_application_id returning * into a;
  if p_decision = 'approved' then
    insert into private.sellers (user_id, application_id, business_name, status)
    values (a.applicant_user_id, a.id, a.business_name, 'active')
    on conflict (application_id) do update set status = 'active', business_name = excluded.business_name;
  elsif p_decision in ('rejected','suspended') then
    update private.sellers set status = 'suspended' where application_id = a.id;
  end if;
  perform private.audit('seller_application_' || p_decision, 'seller_application', a.id::text, jsonb_build_object('notes', p_notes));
end; $$;

-- 12. Permisos -------------------------------------------------------
revoke all on function private.rx_label(text) from public, anon, authenticated;
revoke all on function private.verification_label(text) from public, anon, authenticated;
revoke all on function private.seller_can_sell_rx(uuid) from public, anon, authenticated;
revoke all on function private.valid_private_files(text, jsonb, int, int) from public, anon, authenticated;
revoke all on function private.guard_rx_shipment() from public, anon, authenticated;
revoke all on function private.guard_rx_order() from public, anon, authenticated;
revoke all on function private.rx_json(private.order_prescriptions, boolean) from public, anon, authenticated;
revoke all on function private.verification_json(private.seller_applications) from public, anon, authenticated;
do $$ declare f text; begin
  foreach f in array array['can_read_prescription_file(text)', 'can_read_seller_document(text)', 'private_file_in_use(text,text)',
    'admin_set_product_prescription(uuid,boolean)', 'create_order(jsonb)', 'list_my_order_prescriptions()',
    'resubmit_my_prescription(text,jsonb)', 'list_my_sale_prescriptions()', 'admin_list_prescriptions(text)',
    'review_prescription(uuid,text,text)', 'get_my_seller_verification()', 'save_my_seller_verification(jsonb)',
    'admin_review_seller_verification(uuid,text,text)', 'admin_list_sellers()', 'admin_review_seller_application(uuid,text,text)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
revoke all on function public.create_order_checkout(jsonb, jsonb) from public, anon, authenticated;
grant execute on function public.create_order_checkout(jsonb, jsonb) to anon, authenticated;
