-- =====================================================================
-- Paw Mart · Reseñas, favoritos y avisos dentro de la tienda.
-- Solo agrega tablas, funciones y disparadores nuevos. No borra tablas
-- ni datos y no reemplaza funciones existentes.
--
-- 1. Reseñas de productos y de vendedores: solo compradores con cuenta,
--    después de recibir el pedido. Una reseña por producto y una por
--    tienda por persona (se puede editar). Se publican al tiro; el
--    vendedor puede responder una vez y Paw Mart puede ocultarlas.
-- 2. Favoritos con aviso cuando baja el precio.
-- 3. Aviso cuando un producto agotado vuelve a tener stock (usa los
--    avisos que ya existen en private.stock_alerts).
-- 4. Bandeja de avisos en la tienda. Cada aviso queda marcado
--    email_status = 'waiting' para enviarlo por correo cuando exista un
--    servicio de correo; cada persona elige qué correos quiere.
-- =====================================================================

-- 1. Tablas ------------------------------------------------------------
create table if not exists private.reviews (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('product','seller')),
  product_id uuid references private.products(id) on delete cascade,
  seller_id uuid not null references private.sellers(id) on delete cascade,
  order_id uuid references private.orders(id) on delete set null,
  user_id uuid not null references auth.users(id) on delete cascade,
  rating smallint not null check (rating between 1 and 5),
  comment text check (comment is null or char_length(comment) <= 1000),
  status text not null default 'published' check (status in ('published','hidden')),
  hidden_reason text check (hidden_reason is null or char_length(hidden_reason) <= 300),
  hidden_by uuid references auth.users(id) on delete set null,
  hidden_at timestamptz,
  seller_reply text check (seller_reply is null or char_length(seller_reply) <= 1000),
  seller_replied_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check ((kind = 'product') = (product_id is not null))
);
alter table private.reviews enable row level security;
create unique index if not exists reviews_one_per_product on private.reviews (user_id, product_id) where kind = 'product';
create unique index if not exists reviews_one_per_seller on private.reviews (user_id, seller_id) where kind = 'seller';
create index if not exists reviews_product_idx on private.reviews (product_id, created_at desc);
create index if not exists reviews_seller_idx on private.reviews (seller_id, created_at desc);
create index if not exists reviews_order_idx on private.reviews (order_id);
create index if not exists reviews_hidden_by_idx on private.reviews (hidden_by);
drop trigger if exists reviews_touch on private.reviews;
create trigger reviews_touch before update on private.reviews
  for each row execute function private.touch_updated_at();

create table if not exists private.favorites (
  user_id uuid not null references auth.users(id) on delete cascade,
  product_id uuid not null references private.products(id) on delete cascade,
  ref_price numeric not null,
  notify_price boolean not null default true,
  created_at timestamptz not null default now(),
  primary key (user_id, product_id)
);
alter table private.favorites enable row level security;
create index if not exists favorites_product_idx on private.favorites (product_id);

create table if not exists private.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  kind text not null check (kind in ('price_drop','back_in_stock','rate_order','new_review','review_reply','review_hidden')),
  title text not null check (char_length(title) <= 160),
  body text check (body is null or char_length(body) <= 600),
  product_id uuid references private.products(id) on delete set null,
  order_id uuid references private.orders(id) on delete set null,
  created_at timestamptz not null default now(),
  read_at timestamptz,
  email_status text not null default 'waiting' check (email_status in ('waiting','sent','skipped')),
  emailed_at timestamptz
);
alter table private.notifications enable row level security;
create index if not exists notifications_user_idx on private.notifications (user_id, created_at desc);
create index if not exists notifications_product_idx on private.notifications (product_id);
create index if not exists notifications_order_idx on private.notifications (order_id);
create index if not exists notifications_email_waiting_idx on private.notifications (created_at) where email_status = 'waiting';

create table if not exists private.notification_settings (
  user_id uuid primary key references auth.users(id) on delete cascade,
  email_price_drop boolean not null default true,
  email_back_in_stock boolean not null default true,
  email_orders boolean not null default true,
  email_reviews boolean not null default true,
  updated_at timestamptz not null default now()
);
alter table private.notification_settings enable row level security;
drop trigger if exists notification_settings_touch on private.notification_settings;
create trigger notification_settings_touch before update on private.notification_settings
  for each row execute function private.touch_updated_at();

-- 2. Ayudantes -----------------------------------------------------------
create or replace function private.notify(p_user uuid, p_kind text, p_title text, p_body text,
                                          p_product uuid default null, p_order uuid default null)
returns void language sql security definer set search_path = '' as $$
  insert into private.notifications (user_id, kind, title, body, product_id, order_id)
  select p_user, p_kind, left(p_title, 160), left(p_body, 600), p_product, p_order
  where p_user is not null;
$$;

create or replace function private.clp(p numeric)
returns text language sql immutable set search_path = '' as $$
  select '$' || replace(to_char(round(coalesce(p, 0)), 'FM999G999G999G999'), ',', '.');
$$;

-- Nombre corto del autor: «Ana P.». Sin cuenta o sin nombre: «Cliente de Paw Mart».
create or replace function private.review_author(p_user uuid)
returns text language sql stable security definer set search_path = '' as $$
  select coalesce((
    select case when array_length(w, 1) >= 2 then w[1] || ' ' || upper(left(w[2], 1)) || '.' else w[1] end
    from (select regexp_split_to_array(trim(c.full_name), '\s+') w
          from private.customers c where c.user_id = p_user and nullif(trim(c.full_name), '') is not null) x),
    'Cliente de Paw Mart');
$$;

-- Pedido entregado de esta persona que incluye el producto (o la tienda).
create or replace function private.delivered_order_for(p_user uuid, p_product uuid, p_seller uuid)
returns uuid language sql stable security definer set search_path = '' as $$
  select o.id from private.orders o
  join private.order_items i on i.order_id = o.id
  where o.customer_user_id = p_user
    and o.status not in ('cancelled','refunded')
    and (p_product is null or i.product_id = p_product)
    and (p_seller is null or i.seller_id = p_seller)
    and (o.status = 'delivered' or exists (select 1 from private.order_shipments s
          where s.order_id = o.id and s.seller_id = i.seller_id and s.status = 'delivered'))
  order by o.created_at
  limit 1;
$$;

create or replace function private.review_json(r private.reviews, p_view text)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', r.id, 'kind', r.kind, 'rating', r.rating, 'comment', r.comment,
    'author', private.review_author(r.user_id), 'created_at', r.created_at, 'updated_at', r.updated_at,
    'edited', r.updated_at > r.created_at + interval '1 minute',
    'verified', r.order_id is not null,
    'seller_reply', r.seller_reply, 'seller_replied_at', r.seller_replied_at,
    'product_id', r.product_id, 'seller_id', r.seller_id,
    'product_name', (select p.name from private.products p where p.id = r.product_id),
    'seller_name', (select s.business_name from private.sellers s where s.id = r.seller_id),
    'status', case when p_view in ('admin','seller','mine') then r.status end,
    'hidden_reason', case when p_view in ('admin','mine') then r.hidden_reason end,
    'order_code', case when p_view in ('admin','mine') then (select o.order_number from private.orders o where o.id = r.order_id) end));
$$;

-- 3. Reseñas: lectura pública -------------------------------------------
create or replace function public.list_reviews(p_kind text, p_target uuid, p_limit integer default 20, p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_lim int := least(greatest(coalesce(p_limit, 20), 1), 50); v_off int := greatest(coalesce(p_offset, 0), 0);
begin
  if p_kind not in ('product','seller') then raise exception 'Tipo de reseña no válido.'; end if;
  if p_kind = 'product' and not exists (select 1 from private.products p join private.sellers s on s.id = p.seller_id and s.status = 'active'
                                        where p.id = p_target and p.status = 'approved') then
    return jsonb_build_object('summary', jsonb_build_object('count', 0, 'average', null, 'stars', jsonb_build_array(0,0,0,0,0)), 'items', '[]'::jsonb);
  end if;
  if p_kind = 'seller' and not exists (select 1 from private.sellers s where s.id = p_target and s.status = 'active') then
    return jsonb_build_object('summary', jsonb_build_object('count', 0, 'average', null, 'stars', jsonb_build_array(0,0,0,0,0)), 'items', '[]'::jsonb);
  end if;
  return jsonb_build_object(
    'summary', (select jsonb_build_object('count', count(*), 'average', round(avg(r.rating), 1),
                  'stars', jsonb_build_array(count(*) filter (where r.rating = 1), count(*) filter (where r.rating = 2),
                                             count(*) filter (where r.rating = 3), count(*) filter (where r.rating = 4),
                                             count(*) filter (where r.rating = 5)))
                from private.reviews r
                where r.status = 'published' and r.kind = p_kind
                  and (case when p_kind = 'product' then r.product_id else r.seller_id end) = p_target),
    'items', coalesce((select jsonb_agg(private.review_json(r, 'public') order by r.created_at desc)
                from (select * from private.reviews r
                      where r.status = 'published' and r.kind = p_kind
                        and (case when p_kind = 'product' then r.product_id else r.seller_id end) = p_target
                      order by r.created_at desc limit v_lim offset v_off) r), '[]'::jsonb));
end; $$;

-- Promedios para las tarjetas de la tienda.
create or replace function public.list_rating_summaries()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'products', coalesce((select jsonb_object_agg(x.id, jsonb_build_object('average', x.a, 'count', x.n)) from (
        select r.product_id id, round(avg(r.rating), 1) a, count(*) n
        from private.reviews r join private.products p on p.id = r.product_id and p.status = 'approved'
        where r.kind = 'product' and r.status = 'published' group by r.product_id) x), '{}'::jsonb),
    'sellers', coalesce((select jsonb_object_agg(x.id, jsonb_build_object('average', x.a, 'count', x.n)) from (
        select r.seller_id id, round(avg(r.rating), 1) a, count(*) n
        from private.reviews r join private.sellers s on s.id = r.seller_id and s.status = 'active'
        where r.kind = 'seller' and r.status = 'published' group by r.seller_id) x), '{}'::jsonb));
$$;

-- 4. Reseñas: comprador ---------------------------------------------------
-- Productos y tiendas de pedidos entregados, con la reseña propia si existe.
create or replace function public.list_my_reviewables()
returns jsonb language sql stable security definer set search_path = '' as $$
  with mine as (
    select o.id order_id, o.order_number code, i.product_id, i.seller_id, i.product_name_snapshot pname
    from private.orders o join private.order_items i on i.order_id = o.id
    where o.customer_user_id = (select auth.uid()) and o.status not in ('cancelled','refunded')
      and (o.status = 'delivered' or exists (select 1 from private.order_shipments s
            where s.order_id = o.id and s.seller_id = i.seller_id and s.status = 'delivered')))
  select coalesce(jsonb_agg(x order by x->>'code', x->>'kind', x->>'name'), '[]'::jsonb) from (
    select jsonb_build_object('code', m.code, 'kind', 'product', 'target', m.product_id, 'name', m.pname,
             'review', (select private.review_json(r, 'mine') from private.reviews r
                        where r.kind = 'product' and r.user_id = (select auth.uid()) and r.product_id = m.product_id)) x
    from (select distinct code, product_id, pname from mine where product_id is not null) m
    union all
    select jsonb_build_object('code', m.code, 'kind', 'seller', 'target', m.seller_id, 'name', s.business_name,
             'review', (select private.review_json(r, 'mine') from private.reviews r
                        where r.kind = 'seller' and r.user_id = (select auth.uid()) and r.seller_id = m.seller_id))
    from (select distinct code, seller_id from mine) m join private.sellers s on s.id = m.seller_id
  ) t;
$$;

create or replace function public.save_my_review(p_kind text, p_target uuid, p_rating integer, p_comment text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); v_order uuid; v_seller uuid; v_comment text := nullif(trim(coalesce(p_comment, '')), '');
        r private.reviews; v_new boolean := false; v_seller_user uuid; v_pname text;
begin
  if v_uid is null then raise exception 'Inicia sesión para dejar una reseña.'; end if;
  if p_kind not in ('product','seller') then raise exception 'Tipo de reseña no válido.'; end if;
  if p_rating is null or p_rating < 1 or p_rating > 5 then raise exception 'Elige de 1 a 5 estrellas.'; end if;
  if char_length(coalesce(v_comment, '')) > 1000 then raise exception 'El comentario puede tener hasta 1.000 caracteres.'; end if;
  if p_kind = 'product' then
    select p.seller_id, p.name into v_seller, v_pname from private.products p where p.id = p_target;
    v_order := private.delivered_order_for(v_uid, p_target, null);
  else
    v_seller := p_target;
    v_order := private.delivered_order_for(v_uid, null, p_target);
  end if;
  if v_seller is null or v_order is null then
    raise exception 'Puedes opinar sobre un producto o una tienda cuando recibes tu pedido.';
  end if;

  select * into r from private.reviews x where x.user_id = v_uid and x.kind = p_kind
     and (case when p_kind = 'product' then x.product_id else x.seller_id end) = p_target for update;
  if r.id is null then
    if (select count(*) from private.reviews x where x.user_id = v_uid and x.created_at > now() - interval '1 hour') >= 30 then
      raise exception 'Escribiste muchas reseñas seguidas. Inténtalo más tarde.';
    end if;
    insert into private.reviews (kind, product_id, seller_id, order_id, user_id, rating, comment)
    values (p_kind, case when p_kind = 'product' then p_target end, v_seller, v_order, v_uid, p_rating, v_comment)
    returning * into r;
    v_new := true;
  else
    update private.reviews set rating = p_rating, comment = v_comment where id = r.id returning * into r;
  end if;

  if v_new then
    select s.user_id into v_seller_user from private.sellers s where s.id = v_seller;
    perform private.notify(v_seller_user, 'new_review',
      'Nueva reseña de ' || p_rating || ' estrella' || case when p_rating > 1 then 's' else '' end ||
        case when p_kind = 'product' then ' para ' || v_pname else ' para tu tienda' end,
      coalesce(left(v_comment, 300), 'Sin comentario.') || ' Puedes responderla en «Reseñas».',
      case when p_kind = 'product' then p_target end, null);
  end if;
  return jsonb_build_object('review', private.review_json(r, 'mine'),
    'message', case when r.status = 'hidden' then 'Guardamos tu cambio. Esta reseña sigue oculta por Paw Mart.'
                    when v_new then '¡Gracias! Tu reseña ya está publicada.' else 'Actualizamos tu reseña.' end);
end; $$;

create or replace function public.delete_my_review(p_id uuid)
returns text language plpgsql security definer set search_path = '' as $$
begin
  if (select auth.uid()) is null then raise exception 'Inicia sesión.'; end if;
  delete from private.reviews where id = p_id and user_id = (select auth.uid());
  if not found then raise exception 'Reseña no encontrada.'; end if;
  return 'Borramos tu reseña.';
end; $$;

-- 5. Reseñas: vendedor ----------------------------------------------------
create or replace function public.list_my_seller_reviews()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_seller uuid := private.current_seller_id();
begin
  if v_seller is null then raise exception 'Solo los vendedores aprobados ven sus reseñas.'; end if;
  return jsonb_build_object(
    'summary', (select jsonb_build_object(
        'store', jsonb_build_object('count', count(*) filter (where kind = 'seller'), 'average', round(avg(rating) filter (where kind = 'seller'), 1)),
        'products', jsonb_build_object('count', count(*) filter (where kind = 'product'), 'average', round(avg(rating) filter (where kind = 'product'), 1)))
      from private.reviews where seller_id = v_seller and status = 'published'),
    'items', coalesce((select jsonb_agg(private.review_json(r, 'seller') order by r.created_at desc)
                       from private.reviews r where r.seller_id = v_seller), '[]'::jsonb));
end; $$;

create or replace function public.seller_reply_review(p_id uuid, p_text text)
returns text language plpgsql security definer set search_path = '' as $$
declare v_seller uuid := private.current_seller_id(); v_text text := nullif(trim(coalesce(p_text, '')), ''); r private.reviews;
begin
  if v_seller is null then raise exception 'Solo los vendedores aprobados pueden responder.'; end if;
  if char_length(coalesce(v_text, '')) > 1000 then raise exception 'La respuesta puede tener hasta 1.000 caracteres.'; end if;
  select * into r from private.reviews where id = p_id and seller_id = v_seller for update;
  if r.id is null then raise exception 'Reseña no encontrada.'; end if;
  update private.reviews set seller_reply = v_text, seller_replied_at = case when v_text is null then null else now() end where id = r.id;
  if v_text is not null and r.seller_reply is null then
    perform private.notify(r.user_id, 'review_reply',
      (select s.business_name from private.sellers s where s.id = v_seller) || ' respondió tu reseña',
      left(v_text, 300), r.product_id, null);
  end if;
  perform private.audit('review_replied', 'review', r.id::text, jsonb_build_object('removed', v_text is null));
  return case when v_text is null then 'Quitamos tu respuesta.' else 'Tu respuesta quedó publicada bajo la reseña.' end;
end; $$;

-- 6. Reseñas: administración ---------------------------------------------
create or replace function public.admin_list_reviews(p_filter text default 'all')
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_admin() then raise exception 'Acceso solo para administradores.'; end if;
  return coalesce((select jsonb_agg(private.review_json(r, 'admin') order by r.created_at desc)
    from (select * from private.reviews r
          where case coalesce(p_filter, 'all') when 'hidden' then r.status = 'hidden'
                                              when 'low' then r.status = 'published' and r.rating <= 2
                                              else true end
          order by r.created_at desc limit 300) r), '[]'::jsonb);
end; $$;

create or replace function public.admin_set_review_status(p_id uuid, p_status text, p_reason text default null)
returns text language plpgsql security definer set search_path = '' as $$
declare r private.reviews; v_reason text := nullif(trim(coalesce(p_reason, '')), '');
begin
  if not private.is_admin() then raise exception 'Acceso solo para administradores.'; end if;
  if p_status not in ('published','hidden') then raise exception 'Estado no válido.'; end if;
  if p_status = 'hidden' and (v_reason is null or char_length(v_reason) > 300) then
    raise exception 'Escribe el motivo (hasta 300 caracteres). Lo verá quien escribió la reseña.';
  end if;
  select * into r from private.reviews where id = p_id for update;
  if r.id is null then raise exception 'Reseña no encontrada.'; end if;
  update private.reviews set status = p_status,
         hidden_reason = case when p_status = 'hidden' then v_reason end,
         hidden_by = case when p_status = 'hidden' then (select auth.uid()) end,
         hidden_at = case when p_status = 'hidden' then now() end
   where id = r.id;
  if p_status = 'hidden' and r.status <> 'hidden' then
    perform private.notify(r.user_id, 'review_hidden', 'Paw Mart ocultó una de tus reseñas', 'Motivo: ' || v_reason, r.product_id, null);
  end if;
  perform private.audit('review_' || p_status, 'review', r.id::text,
    jsonb_build_object('reason', v_reason, 'previous', r.status, 'rating', r.rating, 'kind', r.kind));
  return case when p_status = 'hidden' then 'Reseña oculta.' else 'Reseña publicada de nuevo.' end;
end; $$;

-- 7. Favoritos -----------------------------------------------------------
create or replace function public.toggle_favorite(p_product_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := (select auth.uid()); v_price numeric;
begin
  if v_uid is null then raise exception 'Inicia sesión para guardar favoritos.'; end if;
  delete from private.favorites where user_id = v_uid and product_id = p_product_id;
  if found then return jsonb_build_object('favorite', false, 'message', 'Lo quitamos de tus favoritos.'); end if;
  select p.price into v_price from private.products p where p.id = p_product_id and p.status = 'approved';
  if v_price is null then raise exception 'Producto no encontrado.'; end if;
  if (select count(*) from private.favorites where user_id = v_uid) >= 200 then
    raise exception 'Tienes 200 favoritos. Quita alguno para agregar otro.';
  end if;
  insert into private.favorites (user_id, product_id, ref_price) values (v_uid, p_product_id, v_price);
  return jsonb_build_object('favorite', true, 'message', 'Guardado en favoritos. Te avisaremos si baja de precio.');
end; $$;

create or replace function public.list_my_favorites()
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'product_id', p.id, 'name', p.name, 'brand', p.brand, 'price', p.price, 'regular_price', p.regular_price,
           'saved_price', f.ref_price, 'stock', p.stock, 'image_url', p.image_urls[1], 'seller_name', s.business_name,
           'notify_price', f.notify_price, 'created_at', f.created_at,
           'available', p.status = 'approved' and s.status = 'active'
                        and (p.expiration_date is null or p.expiration_date >= (now() at time zone 'America/Santiago')::date))
         order by f.created_at desc), '[]'::jsonb)
  from private.favorites f join private.products p on p.id = f.product_id join private.sellers s on s.id = p.seller_id
  where f.user_id = (select auth.uid());
$$;

create or replace function public.set_favorite_notice(p_product_id uuid, p_on boolean)
returns text language plpgsql security definer set search_path = '' as $$
begin
  update private.favorites set notify_price = coalesce(p_on, true)
   where user_id = (select auth.uid()) and product_id = p_product_id;
  if not found then raise exception 'Ese producto no está en tus favoritos.'; end if;
  return case when p_on then 'Te avisaremos si baja de precio.' else 'Ya no te avisaremos por este producto.' end;
end; $$;

-- 8. Avisos --------------------------------------------------------------
create or replace function public.list_my_notifications(p_limit integer default 30)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'unread', (select count(*) from private.notifications n where n.user_id = (select auth.uid()) and n.read_at is null),
    'items', coalesce((select jsonb_agg(jsonb_build_object('id', n.id, 'kind', n.kind, 'title', n.title, 'body', n.body,
                 'product_id', n.product_id, 'order_code', (select o.order_number from private.orders o where o.id = n.order_id),
                 'created_at', n.created_at, 'read', n.read_at is not null) order by n.created_at desc)
               from (select * from private.notifications n where n.user_id = (select auth.uid())
                     order by n.created_at desc limit least(greatest(coalesce(p_limit, 30), 1), 100)) n), '[]'::jsonb));
$$;

create or replace function public.mark_my_notifications_read(p_ids uuid[] default null)
returns integer language plpgsql security definer set search_path = '' as $$
declare v_n int;
begin
  if (select auth.uid()) is null then raise exception 'Inicia sesión.'; end if;
  update private.notifications set read_at = now()
   where user_id = (select auth.uid()) and read_at is null and (p_ids is null or id = any(p_ids));
  get diagnostics v_n = row_count;
  return v_n;
end; $$;

create or replace function public.get_my_notification_settings()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare s private.notification_settings;
begin
  if (select auth.uid()) is null then raise exception 'Inicia sesión.'; end if;
  select * into s from private.notification_settings where user_id = (select auth.uid());
  return jsonb_build_object('email_price_drop', coalesce(s.email_price_drop, true), 'email_back_in_stock', coalesce(s.email_back_in_stock, true),
                            'email_orders', coalesce(s.email_orders, true), 'email_reviews', coalesce(s.email_reviews, true),
                            'email_active', false);
end; $$;

create or replace function public.save_my_notification_settings(p jsonb)
returns text language plpgsql security definer set search_path = '' as $$
begin
  if (select auth.uid()) is null then raise exception 'Inicia sesión.'; end if;
  insert into private.notification_settings (user_id, email_price_drop, email_back_in_stock, email_orders, email_reviews)
  values ((select auth.uid()), coalesce((p->>'email_price_drop')::boolean, true), coalesce((p->>'email_back_in_stock')::boolean, true),
          coalesce((p->>'email_orders')::boolean, true), coalesce((p->>'email_reviews')::boolean, true))
  on conflict (user_id) do update set email_price_drop = excluded.email_price_drop, email_back_in_stock = excluded.email_back_in_stock,
          email_orders = excluded.email_orders, email_reviews = excluded.email_reviews;
  return 'Guardamos tus preferencias de correo.';
end; $$;

-- Para el futuro envío de correos (solo con la clave de servicio, nunca
-- desde el navegador): avisos pendientes con el correo de cada persona,
-- respetando lo que eligió.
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
                    else coalesce(s.email_reviews, true) end
  order by n.created_at limit p_limit;
$$;

-- 9. Disparadores: baja de precio, vuelta de stock y pedido entregado --
create or replace function private.product_notices()
returns trigger language plpgsql security definer set search_path = '' as $$
declare f record; a record;
begin
  if new.status <> 'approved' then return null; end if;
  if not exists (select 1 from private.sellers s where s.id = new.seller_id and s.status = 'active') then return null; end if;

  -- Baja de precio (solo cuando el precio aprobado queda bajo el que vio la persona).
  for f in select * from private.favorites x where x.product_id = new.id and new.price < x.ref_price loop
    if f.notify_price then
      perform private.notify(f.user_id, 'price_drop', new.name || ' bajó de precio',
        'Ahora ' || private.clp(new.price) || ' (antes ' || private.clp(f.ref_price) || ').' ||
        case when new.stock < 1 then ' Por ahora está agotado.' else '' end, new.id, null);
    end if;
  end loop;
  update private.favorites set ref_price = new.price where product_id = new.id and ref_price <> new.price;

  -- Vuelta de stock.
  if new.stock > 0 and not (old.status = 'approved' and old.stock > 0) then
    for a in select * from private.stock_alerts x where x.product_id = new.id and x.notified_at is null loop
      perform private.notify(a.user_id, 'back_in_stock', new.name || ' volvió a tener stock',
        'Quedan ' || new.stock || ' unidad' || case when new.stock > 1 then 'es' else '' end || ' a ' || private.clp(new.price) || '.', new.id, null);
    end loop;
    update private.stock_alerts set notified_at = now() where product_id = new.id and notified_at is null;
  end if;
  return null;
end; $$;
drop trigger if exists products_notices on private.products;
create trigger products_notices after update of status, price, stock on private.products
  for each row when (new.status = 'approved' and (old.status is distinct from new.status or old.price is distinct from new.price or old.stock is distinct from new.stock))
  execute function private.product_notices();

create or replace function private.shipment_delivered_notice()
returns trigger language plpgsql security definer set search_path = '' as $$
declare o private.orders;
begin
  select * into o from private.orders where id = new.order_id;
  if o.customer_user_id is null or coalesce(o.is_guest, false) then return null; end if;
  if exists (select 1 from private.notifications n where n.user_id = o.customer_user_id and n.order_id = o.id and n.kind = 'rate_order') then
    return null;
  end if;
  perform private.notify(o.customer_user_id, 'rate_order', 'Recibiste tu pedido ' || o.order_number,
    'Cuéntanos cómo te fue: puedes calificar los productos y la tienda en «Mis pedidos».', null, o.id);
  return null;
end; $$;
drop trigger if exists order_shipments_delivered_notice on private.order_shipments;
create trigger order_shipments_delivered_notice after update of status on private.order_shipments
  for each row when (new.status = 'delivered' and old.status is distinct from new.status)
  execute function private.shipment_delivered_notice();

create or replace function private.order_delivered_notice()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.customer_user_id is null or coalesce(new.is_guest, false) then return null; end if;
  if exists (select 1 from private.notifications n where n.user_id = new.customer_user_id and n.order_id = new.id and n.kind = 'rate_order') then
    return null;
  end if;
  perform private.notify(new.customer_user_id, 'rate_order', 'Recibiste tu pedido ' || new.order_number,
    'Cuéntanos cómo te fue: puedes calificar los productos y la tienda en «Mis pedidos».', null, new.id);
  return null;
end; $$;
drop trigger if exists orders_delivered_notice on private.orders;
create trigger orders_delivered_notice after update of status on private.orders
  for each row when (new.status = 'delivered' and old.status is distinct from new.status)
  execute function private.order_delivered_notice();

-- 10. Al eliminar la cuenta se borran sus favoritos, avisos y reseñas -----
create or replace function private.customer_deleted_cleanup()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  delete from private.favorites where user_id = old.user_id;
  delete from private.notifications where user_id = old.user_id;
  delete from private.notification_settings where user_id = old.user_id;
  delete from private.reviews where user_id = old.user_id;
  return null;
end; $$;
drop trigger if exists customers_deleted_cleanup on private.customers;
create trigger customers_deleted_cleanup after delete on private.customers
  for each row execute function private.customer_deleted_cleanup();

-- 11. Permisos: el navegador solo usa estas funciones ------------------
do $$
declare f text;
begin
  foreach f in array array['private.notify(uuid,text,text,text,uuid,uuid)', 'private.clp(numeric)', 'private.review_author(uuid)',
    'private.delivered_order_for(uuid,uuid,uuid)', 'private.review_json(private.reviews,text)', 'private.email_queue(integer)',
    'private.product_notices()', 'private.shipment_delivered_notice()', 'private.order_delivered_notice()', 'private.customer_deleted_cleanup()',
    'public.list_reviews(text,uuid,integer,integer)', 'public.list_rating_summaries()', 'public.list_my_reviewables()',
    'public.save_my_review(text,uuid,integer,text)', 'public.delete_my_review(uuid)', 'public.list_my_seller_reviews()',
    'public.seller_reply_review(uuid,text)', 'public.admin_list_reviews(text)', 'public.admin_set_review_status(uuid,text,text)',
    'public.toggle_favorite(uuid)', 'public.list_my_favorites()', 'public.set_favorite_notice(uuid,boolean)',
    'public.list_my_notifications(integer)', 'public.mark_my_notifications_read(uuid[])',
    'public.get_my_notification_settings()', 'public.save_my_notification_settings(jsonb)'] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
  foreach f in array array['public.list_reviews(text,uuid,integer,integer)', 'public.list_rating_summaries()'] loop
    execute format('grant execute on function %s to anon, authenticated', f);
  end loop;
  foreach f in array array['public.list_my_reviewables()', 'public.save_my_review(text,uuid,integer,text)', 'public.delete_my_review(uuid)',
    'public.list_my_seller_reviews()', 'public.seller_reply_review(uuid,text)', 'public.admin_list_reviews(text)',
    'public.admin_set_review_status(uuid,text,text)', 'public.toggle_favorite(uuid)', 'public.list_my_favorites()',
    'public.set_favorite_notice(uuid,boolean)', 'public.list_my_notifications(integer)', 'public.mark_my_notifications_read(uuid[])',
    'public.get_my_notification_settings()', 'public.save_my_notification_settings(jsonb)'] loop
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
