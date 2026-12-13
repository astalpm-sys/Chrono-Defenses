-- =====================================================================
-- Paw Mart: pedidos en el panel de administración y ventas del vendedor
-- - admin_list_orders: el administrador ve todos los pedidos.
-- - admin_set_order_status: el administrador avanza o cancela un pedido.
--   Al marcarlo "Pagado" se descuenta el stock; si se cancela después,
--   el stock se devuelve. Cada cambio queda en la auditoría.
-- - list_my_sales: cada vendedor ve las ventas de sus productos, sin
--   datos personales del comprador.
-- No se crean ni modifican tablas. No hay cobros en línea.
-- =====================================================================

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
        'payment_status', o.payment_status, 'total', o.total,
        'buyer_name', c.full_name, 'buyer_email', coalesce(c.email, u.email), 'buyer_phone', c.phone,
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

create or replace function public.admin_set_order_status(p_order_id uuid, p_status text, p_notes text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_from text; v_code text; it record; v_stock int;
begin
  if not private.is_admin() then raise exception 'Acceso solo para administradores.'; end if;
  select status, order_number into v_from, v_code from private.orders where id = p_order_id for update;
  if v_from is null then raise exception 'Pedido no encontrado.'; end if;
  if not ((v_from = 'pending'    and p_status in ('paid','cancelled'))
       or (v_from = 'paid'       and p_status in ('processing','cancelled'))
       or (v_from = 'processing' and p_status in ('dispatched','cancelled'))
       or (v_from = 'dispatched' and p_status = 'delivered')) then
    raise exception 'Ese cambio no es posible: el pedido está «%».', private.label('order', v_from);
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

create or replace function public.list_my_sales()
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'code', o.order_number, 'created_at', o.created_at,
           'status', o.status, 'status_label', private.label('order', o.status),
           'product_name', i.product_name_snapshot, 'quantity', i.quantity,
           'unit_price', i.unit_price, 'line_total', i.line_total)
         order by o.created_at desc, i.product_name_snapshot), '[]'::jsonb)
  from private.order_items i join private.orders o on o.id = i.order_id
  where i.seller_id = private.current_seller_id();
$$;

revoke all on function public.admin_list_orders(text) from public, anon, authenticated;
revoke all on function public.admin_set_order_status(uuid, text, text) from public, anon, authenticated;
revoke all on function public.list_my_sales() from public, anon, authenticated;
grant execute on function public.admin_list_orders(text) to authenticated;
grant execute on function public.admin_set_order_status(uuid, text, text) to authenticated;
grant execute on function public.list_my_sales() to authenticated;
