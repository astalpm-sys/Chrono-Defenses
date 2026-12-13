-- =====================================================================
-- Paw Mart · Catálogo: especies, categorías editables, filtros, agotados,
-- vencidos y datos opcionales del producto. No borra tablas ni datos.
-- =====================================================================

-- 1. Especies (mascotas en general) -----------------------------------
create or replace function private.species_list()
returns text[] language sql immutable set search_path = '' as $$
  select array['Perros','Gatos','Aves','Roedores','Conejos','Peces','Reptiles']::text[];
$$;

-- 2. Categorías editables por el administrador ------------------------
create table if not exists private.categories (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(trim(name)) between 2 and 60),
  status text not null default 'active' check (status in ('active','pending','rejected','hidden')),
  sort_order integer not null default 100,
  suggested_by uuid references private.sellers(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table private.categories enable row level security;
create unique index if not exists categories_name_key on private.categories (lower(name));
create index if not exists categories_suggested_by_idx on private.categories (suggested_by);
drop trigger if exists categories_touch on private.categories;
create trigger categories_touch before update on private.categories
  for each row execute function private.touch_updated_at();

insert into private.categories (name, sort_order)
select v.name, v.ord from (values ('Alimentos',10),('Premios y treats',20),('Arena sanitaria',30),('Higiene y cuidado',40),
  ('Juguetes y accesorios',50),('Suplementos',60),('Antiparasitarios',70),('Medicamentos',80),('Insumos clínicos',90)) v(name, ord)
where not exists (select 1 from private.categories c where lower(c.name) = lower(v.name));

-- 3. Datos opcionales del producto y avisos de stock ------------------
alter table private.products
  add column if not exists package_size text check (package_size is null or char_length(package_size) <= 60),
  add column if not exists weight text check (weight is null or char_length(weight) <= 40),
  add column if not exists active_ingredient text check (active_ingredient is null or char_length(active_ingredient) <= 120),
  add column if not exists dose text check (dose is null or char_length(dose) <= 200),
  add column if not exists datasheet_url text check (datasheet_url is null or (char_length(datasheet_url) <= 500 and datasheet_url ~ '^https://'));

create table if not exists private.stock_alerts (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references private.products(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  notified_at timestamptz
);
alter table private.stock_alerts enable row level security;
create unique index if not exists stock_alerts_one_open on private.stock_alerts (product_id, user_id) where notified_at is null;
create index if not exists stock_alerts_user_idx on private.stock_alerts (user_id);

-- 4. Opciones públicas para los filtros ------------------------------
create or replace function public.list_catalog_options()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'species', to_jsonb(private.species_list()),
    'categories', coalesce((select jsonb_agg(c.name order by c.sort_order, c.name)
                            from private.categories c where c.status = 'active'), '[]'::jsonb));
$$;
revoke all on function public.list_catalog_options() from public, anon, authenticated;
grant execute on function public.list_catalog_options() to anon, authenticated;

-- 5. Catálogo: también muestra agotados; vencidos siguen ocultos ------
drop function if exists public.list_products();
create function public.list_products()
returns table (id uuid, name text, brand text, city text, category text, species text, product_type text,
               life_stage text, price numeric, regular_price numeric, expiry date, lot text, stock integer,
               icon text, status text, sponsored boolean, created_at timestamptz, image_url text, image_urls text[],
               species_list text[], seller_id uuid, seller_name text, package_size text, weight text,
               active_ingredient text, dose text, datasheet_url text)
language sql stable security definer set search_path = '' as $$
  select p.id, p.name, p.brand, p.city, p.category, p.species[1], p.product_type, p.life_stage, p.price,
         p.regular_price, p.expiration_date, p.lot, p.stock, p.icon, private.label('product', p.status),
         p.is_sponsored, p.created_at, p.image_urls[1], p.image_urls,
         coalesce(p.species, '{}'), p.seller_id, s.business_name, p.package_size, p.weight,
         p.active_ingredient, p.dose, p.datasheet_url
  from private.products p join private.sellers s on s.id = p.seller_id and s.status = 'active'
  where p.status = 'approved'
    and (p.expiration_date is null or p.expiration_date >= (now() at time zone 'America/Santiago')::date)
  order by (p.stock > 0) desc, p.is_sponsored desc, p.created_at desc;
$$;
revoke all on function public.list_products() from public, anon, authenticated;
grant execute on function public.list_products() to anon, authenticated;

-- 6. Productos del vendedor: aviso de vencido y días para vencer -----
drop function if exists public.list_my_products();
create function public.list_my_products()
returns table (id uuid, name text, brand text, city text, category text, species text, product_type text,
               life_stage text, price numeric, regular_price numeric, expiry date, lot text, stock integer,
               icon text, status text, sponsored boolean, updated_at timestamptz, image_url text, image_urls text[],
               species_list text[], package_size text, weight text, active_ingredient text, dose text,
               datasheet_url text, days_to_expiry integer, expired boolean)
language sql stable security definer set search_path = '' as $$
  select p.id, p.name, p.brand, p.city, p.category, p.species[1], p.product_type, p.life_stage, p.price,
         p.regular_price, p.expiration_date, p.lot, p.stock, p.icon, private.label('product', p.status),
         p.is_sponsored, p.updated_at, p.image_urls[1], p.image_urls,
         coalesce(p.species, '{}'), p.package_size, p.weight, p.active_ingredient, p.dose, p.datasheet_url,
         (p.expiration_date - (now() at time zone 'America/Santiago')::date),
         coalesce(p.expiration_date < (now() at time zone 'America/Santiago')::date, false)
  from private.products p
  where p.seller_id = private.current_seller_id()
  order by p.updated_at desc;
$$;
revoke all on function public.list_my_products() from public, anon, authenticated;
grant execute on function public.list_my_products() to authenticated;

-- 7. Guardar producto: especies, categoría de la lista y datos extra --
create or replace function public.save_my_product(p_id uuid, p_product jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_seller uuid := private.current_seller_id(); v_id uuid; v_price numeric; v_regular numeric; v_exp date;
        v_images text[]; v_has_images boolean := p_product ? 'image_urls'; v_species text[]; v_type text;
        v_cat text; v_url text := nullif(trim(coalesce(p_product->>'datasheet_url','')),'');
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

  if p_id is null then
    insert into private.products (seller_id, name, brand, city, category, species, product_type, life_stage,
      price, regular_price, discount_percent, expiration_date, lot, stock, status, image_urls,
      package_size, weight, active_ingredient, dose, datasheet_url)
    values (v_seller, trim(p_product->>'name'), trim(p_product->>'brand'), nullif(trim(p_product->>'city'),''), v_cat,
      v_species, v_type, p_product->>'life_stage',
      v_price, v_regular, round((1 - v_price / v_regular) * 100, 2), v_exp, trim(p_product->>'lot'),
      (p_product->>'stock')::int, 'pending', coalesce(v_images, '{}'),
      nullif(trim(coalesce(p_product->>'package_size','')),''), nullif(trim(coalesce(p_product->>'weight','')),''),
      nullif(trim(coalesce(p_product->>'active_ingredient','')),''), nullif(trim(coalesce(p_product->>'dose','')),''), v_url)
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
      dose = nullif(trim(coalesce(p_product->>'dose','')),''), datasheet_url = v_url,
      status = 'pending', is_sponsored = false, reviewed_by = null, reviewed_at = null
    where id = p_id and seller_id = v_seller
    returning id into v_id;
    if v_id is null then raise exception 'Producto no encontrado.'; end if;
  end if;
  return v_id;
end; $$;
revoke all on function public.save_my_product(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.save_my_product(uuid, jsonb) to authenticated;

-- 8. Sugerencias de categoría (vendedores) y gestión (administrador) -
create or replace function public.suggest_category(p_name text)
returns text language plpgsql security definer set search_path = '' as $$
declare v_seller uuid := private.current_seller_id(); v_name text := trim(regexp_replace(coalesce(p_name,''), '\s+', ' ', 'g'));
        c private.categories;
begin
  if v_seller is null then raise exception 'Solo los vendedores aprobados pueden sugerir categorías.'; end if;
  if char_length(v_name) < 2 or char_length(v_name) > 60 then raise exception 'Escribe un nombre de entre 2 y 60 caracteres.'; end if;
  select * into c from private.categories where lower(name) = lower(v_name);
  if c.id is not null then
    return case c.status when 'active' then 'Esa categoría ya existe: elígela de la lista.'
                         when 'pending' then 'Esa categoría ya está sugerida y en revisión.'
                         else 'Esa categoría no está disponible.' end;
  end if;
  if (select count(*) from private.categories where suggested_by = v_seller and status = 'pending') >= 5 then
    raise exception 'Ya tienes 5 sugerencias en revisión. Espera la respuesta de Paw Mart.';
  end if;
  insert into private.categories (name, status, suggested_by) values (v_name, 'pending', v_seller) returning * into c;
  perform private.audit('category_suggested', 'category', c.id::text, jsonb_build_object('name', v_name));
  return 'Sugerencia enviada. Paw Mart la revisará.';
end; $$;
revoke all on function public.suggest_category(text) from public, anon, authenticated;
grant execute on function public.suggest_category(text) to authenticated;

create or replace function public.admin_list_categories()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_admin() then raise exception 'Acceso solo para administradores.'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'status', c.status,
            'sort_order', c.sort_order, 'suggested_by', s.business_name,
            'products', (select count(*) from private.products p where p.product_type = c.name),
            'created_at', c.created_at)
          order by case c.status when 'pending' then 0 when 'active' then 1 else 2 end, c.sort_order, c.name)
          from private.categories c left join private.sellers s on s.id = c.suggested_by), '[]'::jsonb);
end; $$;
revoke all on function public.admin_list_categories() from public, anon, authenticated;
grant execute on function public.admin_list_categories() to authenticated;

create or replace function public.admin_save_category(p_id uuid, p_name text, p_status text, p_sort integer default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_name text := trim(regexp_replace(coalesce(p_name,''), '\s+', ' ', 'g')); old private.categories; c private.categories;
begin
  if not private.is_admin() then raise exception 'Acceso solo para administradores.'; end if;
  if char_length(v_name) < 2 or char_length(v_name) > 60 then raise exception 'Escribe un nombre de entre 2 y 60 caracteres.'; end if;
  if p_status not in ('active','pending','rejected','hidden') then raise exception 'Estado no válido.'; end if;
  if exists (select 1 from private.categories x where lower(x.name) = lower(v_name) and x.id is distinct from p_id) then
    raise exception 'Ya existe una categoría con ese nombre.';
  end if;
  if p_id is null then
    insert into private.categories (name, status, sort_order) values (v_name, p_status, coalesce(p_sort, 100)) returning * into c;
  else
    select * into old from private.categories where id = p_id for update;
    if old.id is null then raise exception 'Categoría no encontrada.'; end if;
    update private.categories set name = v_name, status = p_status, sort_order = coalesce(p_sort, sort_order)
    where id = p_id returning * into c;
    if old.name <> v_name then
      update private.products set product_type = v_name where product_type = old.name;
    end if;
  end if;
  perform private.audit('category_saved', 'category', c.id::text,
    jsonb_build_object('name', c.name, 'status', c.status, 'previous_name', old.name, 'previous_status', old.status));
  return jsonb_build_object('id', c.id, 'name', c.name, 'status', c.status);
end; $$;
revoke all on function public.admin_save_category(uuid, text, text, integer) from public, anon, authenticated;
grant execute on function public.admin_save_category(uuid, text, text, integer) to authenticated;

-- 9. Avisos de vuelta de stock ----------------------------------------
create or replace function public.request_stock_alert(p_product_id uuid)
returns text language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid());
begin
  if v_uid is null then raise exception 'Inicia sesión para recibir el aviso.'; end if;
  if not exists (select 1 from private.products p where p.id = p_product_id and p.status = 'approved') then
    raise exception 'Producto no encontrado.';
  end if;
  if exists (select 1 from private.products p where p.id = p_product_id and p.stock > 0) then
    return 'Este producto ya tiene stock: puedes agregarlo a la canasta.';
  end if;
  insert into private.stock_alerts (product_id, user_id) values (p_product_id, v_uid)
  on conflict (product_id, user_id) where notified_at is null do nothing;
  return 'Listo: te avisaremos cuando vuelva a haber stock.';
end; $$;
revoke all on function public.request_stock_alert(uuid) from public, anon, authenticated;
grant execute on function public.request_stock_alert(uuid) to authenticated;

create or replace function public.list_my_stock_alerts()
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('product_id', p.id, 'product_name', p.name,
           'in_stock', p.stock > 0 and p.status = 'approved', 'created_at', a.created_at) order by a.created_at desc), '[]'::jsonb)
  from private.stock_alerts a join private.products p on p.id = a.product_id
  where a.user_id = (select auth.uid()) and a.notified_at is null;
$$;
revoke all on function public.list_my_stock_alerts() from public, anon, authenticated;
grant execute on function public.list_my_stock_alerts() to authenticated;

-- 10. Perfil: el vendedor conoce su propio id (para no comprarse a sí mismo)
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
    'id', v_uid, 'role', v_role, 'seller_id', private.current_seller_id(),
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

-- 11. Pedido: un vendedor no puede comprar sus propios productos ------
create or replace function public.create_order(p_items jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); v_order uuid; v_code text; v_total numeric := 0; it record; p private.products;
        v_my_seller uuid := private.current_seller_id();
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
