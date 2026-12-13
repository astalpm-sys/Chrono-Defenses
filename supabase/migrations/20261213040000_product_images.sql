-- =====================================================================
-- Paw Mart: fotos de productos (Supabase Storage)
-- - Espacio público "product-images" (solo lectura para todos).
-- - Cada vendedor activo sube y borra solo dentro de su carpeta <seller_id>/.
-- - Fotos JPG, PNG o WebP de hasta 2 MB.
-- - save_my_product guarda hasta 4 fotos, solo del espacio y carpeta del vendedor.
-- - list_products y list_my_products devuelven la foto principal (image_url).
-- =====================================================================

-- 1. Espacio de fotos
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('product-images', 'product-images', true, 2097152, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public = excluded.public, file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

-- 2. Carpeta del vendedor que inició sesión (null si no es vendedor activo)
create or replace function public.my_product_image_folder()
returns text language sql stable security definer set search_path = '' as $$
  select private.current_seller_id()::text;
$$;
revoke all on function public.my_product_image_folder() from public, anon, authenticated;
grant execute on function public.my_product_image_folder() to authenticated;

-- 3. Reglas del espacio: subir, ver y borrar solo en la carpeta propia
drop policy if exists "paw_mart_product_images_insert_own" on storage.objects;
drop policy if exists "paw_mart_product_images_select_own" on storage.objects;
drop policy if exists "paw_mart_product_images_delete_own" on storage.objects;

create policy "paw_mart_product_images_insert_own" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'product-images'
    and (storage.foldername(name))[1] = (select public.my_product_image_folder())
    and array_length(storage.foldername(name), 1) = 1
    and lower(storage.extension(name)) in ('jpg','jpeg','png','webp'));

create policy "paw_mart_product_images_select_own" on storage.objects
  for select to authenticated
  using (bucket_id = 'product-images'
    and (storage.foldername(name))[1] = (select public.my_product_image_folder()));

create policy "paw_mart_product_images_delete_own" on storage.objects
  for delete to authenticated
  using (bucket_id = 'product-images'
    and (storage.foldername(name))[1] = (select public.my_product_image_folder()));

-- 4. Validar las direcciones de las fotos de un vendedor
create or replace function private.valid_product_images(p_seller uuid, p_urls jsonb)
returns text[] language plpgsql immutable set search_path = '' as $$
declare v_out text[] := '{}'; v_url text;
        v_prefix text := 'https://zxwtxrdxmafgtbgwoewq.supabase.co/storage/v1/object/public/product-images/' || p_seller::text || '/';
begin
  if p_urls is null or jsonb_typeof(p_urls) = 'null' then return '{}'; end if;
  if jsonb_typeof(p_urls) <> 'array' or jsonb_array_length(p_urls) > 4 then
    raise exception 'Puedes subir hasta 4 fotos por producto.';
  end if;
  for v_url in select jsonb_array_elements_text(p_urls) loop
    if left(v_url, length(v_prefix)) <> v_prefix
       or substr(v_url, length(v_prefix) + 1) !~ '^[A-Za-z0-9_-]{1,80}\.(jpg|jpeg|png|webp)$' then
      raise exception 'Una de las fotos no es válida. Vuelve a subirla.';
    end if;
    v_out := v_out || v_url;
  end loop;
  return v_out;
end; $$;
revoke all on function private.valid_product_images(uuid, jsonb) from public, anon, authenticated;

-- 5. Guardar producto con fotos
create or replace function public.save_my_product(p_id uuid, p_product jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_seller uuid := private.current_seller_id(); v_id uuid; v_price numeric; v_regular numeric; v_exp date;
        v_cat text := p_product->>'category'; v_images text[]; v_has_images boolean := p_product ? 'image_urls';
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
  if v_has_images then v_images := private.valid_product_images(v_seller, p_product->'image_urls'); end if;

  if p_id is null then
    insert into private.products (seller_id, name, brand, city, category, species, product_type, life_stage,
      price, regular_price, discount_percent, expiration_date, lot, stock, status, image_urls)
    values (v_seller, trim(p_product->>'name'), trim(p_product->>'brand'), nullif(trim(p_product->>'city'),''), v_cat,
      case when v_cat in ('Perros','Gatos') then array[v_cat] end, p_product->>'product_type', p_product->>'life_stage',
      v_price, v_regular, round((1 - v_price / v_regular) * 100, 2), v_exp, trim(p_product->>'lot'),
      (p_product->>'stock')::int, 'pending', coalesce(v_images, '{}'))
    returning id into v_id;
  else
    update private.products set name = trim(p_product->>'name'), brand = trim(p_product->>'brand'),
      city = nullif(trim(p_product->>'city'),''), category = v_cat,
      species = case when v_cat in ('Perros','Gatos') then array[v_cat] end,
      product_type = p_product->>'product_type', life_stage = p_product->>'life_stage',
      price = v_price, regular_price = v_regular, discount_percent = round((1 - v_price / v_regular) * 100, 2),
      expiration_date = v_exp, lot = trim(p_product->>'lot'), stock = (p_product->>'stock')::int,
      image_urls = case when v_has_images then v_images else image_urls end,
      status = 'pending', is_sponsored = false, reviewed_by = null, reviewed_at = null
    where id = p_id and seller_id = v_seller
    returning id into v_id;
    if v_id is null then raise exception 'No encontramos ese producto entre tus publicaciones.'; end if;
  end if;
  return v_id;
end; $$;
revoke all on function public.save_my_product(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.save_my_product(uuid, jsonb) to authenticated;

-- 6. Catálogo y "mis productos" con la foto principal
drop function if exists public.list_products();
create function public.list_products()
returns table (id uuid, name text, brand text, city text, category text, species text, product_type text,
               life_stage text, price numeric, regular_price numeric, expiry date, lot text, stock integer,
               icon text, status text, sponsored boolean, created_at timestamptz, image_url text)
language sql stable security definer set search_path = '' as $$
  select p.id, p.name, p.brand, p.city, p.category, p.species[1], p.product_type, p.life_stage, p.price,
         p.regular_price, p.expiration_date, p.lot, p.stock, p.icon, private.label('product', p.status),
         p.is_sponsored, p.created_at, p.image_urls[1]
  from private.products p join private.sellers s on s.id = p.seller_id and s.status = 'active'
  where p.status = 'approved' and p.stock > 0
    and (p.expiration_date is null or p.expiration_date >= (now() at time zone 'America/Santiago')::date)
  order by p.is_sponsored desc, p.created_at desc;
$$;
revoke all on function public.list_products() from public, anon, authenticated;
grant execute on function public.list_products() to anon, authenticated;

drop function if exists public.list_my_products();
create function public.list_my_products()
returns table (id uuid, name text, brand text, city text, category text, species text, product_type text,
               life_stage text, price numeric, regular_price numeric, expiry date, lot text, stock integer,
               icon text, status text, sponsored boolean, updated_at timestamptz, image_url text)
language sql stable security definer set search_path = '' as $$
  select p.id, p.name, p.brand, p.city, p.category, p.species[1], p.product_type, p.life_stage, p.price,
         p.regular_price, p.expiration_date, p.lot, p.stock, p.icon, private.label('product', p.status),
         p.is_sponsored, p.updated_at, p.image_urls[1]
  from private.products p
  where p.seller_id = private.current_seller_id()
  order by p.updated_at desc;
$$;
revoke all on function public.list_my_products() from public, anon, authenticated;
grant execute on function public.list_my_products() to authenticated;
