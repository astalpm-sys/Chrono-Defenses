/* Panel Paw Mart · Pedidos: comprador invitado, RUT, dirección, despacho por vendedor,
   y en el despacho Talca: comprobante de transferencia y monto a pagar a cada tienda al retirar. */
(function(){
  'use strict';
  if(typeof orderCard!=='function')return;
  var base=orderCard;
  function e(v){return typeof esc==='function'?esc(v):String(v==null?'':v)}
  function m(v){return typeof money==='function'?money(v):String(v)}
  orderCard=function(o){
    var html=base(o),sd=o.shipping_data||{},extra='';
    var who='<div><b>RUT:</b> '+e(o.buyer_rut||'—')+(o.guest?' <span class="orderBadge st-pending">Invitado</span>':'')+'</div>';
    var dest=sd.region?'<div><b>Despacho a:</b> '+e(sd.address||'')+', '+e(sd.commune||'')+', '+e(sd.region)+(sd.notes?' · '+e(sd.notes):'')+'</div>':'';
    var ship=o.shipping_total!=null?'<div><b>Productos:</b> '+m(o.subtotal)+' · <b>Despacho:</b> '+m(o.shipping_total)+'</div>':'';
    var sh=(o.shipments||[]).map(function(s){
      return '<tr><td>'+e(s.seller)+'</td><td>'+e(s.status_label)+'</td><td>'+(s.cost_pending?'Por confirmar':m(s.shipping_cost))+'</td><td>'+(s.tracking_number?e(s.courier||'')+' '+e(s.tracking_number):'—')+'</td></tr>'}).join('');
    extra='<div class="reqGrid pmOrderExtra">'+who+dest+ship+'</div>'+(sh?'<table class="orderItems pmShipTable"><thead><tr><th>Vendedor</th><th>Despacho</th><th>Costo</th><th>Seguimiento</th></tr></thead><tbody>'+sh+'</tbody></table>':'');
    if(o.delivery_mode==='talca'){
      var rc=(o.receipt_paths||[]).map(function(f,k){return '<button class="btnGhost" type="button" data-act="pmfile" data-bucket="payment-receipts" data-path="'+e(f)+'">Ver comprobante'+(o.receipt_paths.length>1?' '+(k+1):'')+'</button>'}).join(' ');
      var pay='<div><b>Pago:</b> transferencia · '+(rc?rc:'<span class="pmMuted">sin comprobante subido</span>')+'</div>';
      var canPick=o.status==='paid'||o.status==='processing';
      var pts=(o.payouts||[]).map(function(x){
        var pick=x.picked_up_at?'<span class="pmOkTxt">Retirado ✓</span>':x.shipment_status==='cancelled'?'—':canPick&&x.seller_id?
          '<span class="pmCodeIn"><input inputmode="numeric" maxlength="7" placeholder="Código" aria-label="Código de retiro de '+e(x.seller)+'"><button class="btnOk" type="button" data-pmcode="pickup" data-oid="'+e(o.id)+'" data-sid="'+e(x.seller_id)+'">Confirmar retiro</button></span>':'<span class="pmMuted">Tras confirmar el pago</span>';
        return '<tr><td>'+e(x.seller)+'</td><td class="num">'+m(x.base)+'</td><td class="num">'+(x.commission_percent==null?'Por definir':m(x.commission)+' ('+String(Number(x.commission_percent)).replace('.',',')+' %)')+'</td><td class="num"><b>'+(x.payout==null?'Por definir':m(x.payout))+'</b></td><td>'+pick+'</td></tr>'}).join('');
      var deliv=o.status==='dispatched'?'<div class="pmCodeRow"><b>Entrega al comprador:</b> <span class="pmCodeIn"><input inputmode="numeric" maxlength="7" placeholder="Código del comprador" aria-label="Código de entrega del comprador"><button class="btnOk" type="button" data-pmcode="delivery" data-oid="'+e(o.id)+'">Confirmar entrega</button></span></div>':
        o.status==='paid'||o.status==='processing'?'<div class="pmMuted pmCodeRow">Con el código de cada tienda confirmas el retiro. Cuando estén todos, el pedido pasa a «En reparto» y el comprador recibe el aviso.</div>':'';
      var win=o.delivery_window_label?'<div><b>Horario de entrega:</b> '+e(o.delivery_window_label)+'</div>':'';
      extra='<div class="reqGrid pmOrderExtra">'+who+dest+ship+'<div><b>Entrega:</b> despacho en Talca por Paw Mart</div>'+win+pay+'</div>'+
        (pts?'<table class="orderItems pmShipTable"><thead><tr><th>Retirar en</th><th>Precio de venta</th><th>Comisión</th><th>Pagar al retirar</th><th>Retiro</th></tr></thead><tbody>'+pts+'</tbody></table>':'')+deliv+'<div class="pmCodeMsg pmMuted" aria-live="polite"></div>';
      html=html.replace(/<button[^>]*data-st="(processing|dispatched|delivered)"[^>]*>[^<]*<\/button>/g,'');
    }
    var i=html.indexOf('<table class="orderItems">');
    html=i>=0?html.slice(0,i)+extra+html.slice(i):html+extra;
    var j=html.indexOf('<div class="reqActions"');
    if(j<0)j=html.lastIndexOf('</div>');
    return j>=0?html.slice(0,j)+msgsBox(o)+html.slice(j):html+msgsBox(o);
  };

  // Mensajes del pedido: el comprador escribe desde «Mis pedidos» o «Seguir mi pedido»;
  // al confirmar el pago de un pedido en Talca, Paw Mart deja el mensaje de pago aprobado.
  function msgsBox(o){
    var n=Number(o.messages_count)||0,u=Number(o.messages_unread)||0;
    return '<details class="pmAdmMsgs" data-oid="'+e(o.id)+'"'+(u?' open':'')+'><summary>Mensajes con el comprador'+(n?' ('+n+')':'')+
      (u?' <span class="orderBadge st-pending pmAdmNew">'+(u>1?u+' sin leer':'1 sin leer')+'</span>':'')+'</summary>'+
      '<div class="pmAdmMsgList"><div class="pmMuted">Cargando…</div></div>'+
      '<textarea maxlength="1000" rows="3" placeholder="Escribe tu respuesta al comprador"></textarea>'+
      '<div><button class="btnGhost" type="button" data-pmomsg="send">Enviar respuesta</button> <span class="pmAdmMsgNote pmMuted"></span></div>'+
      (o.guest?'<div class="pmMuted">Compra como invitado: verá la respuesta al buscar su pedido en «Seguir mi pedido».</div>':'<div class="pmMuted">El comprador verá la respuesta en «Mis pedidos» y en sus avisos.</div>')+'</details>';
  }
  function client(){return typeof SB!=='undefined'?SB:null}
  function errText(x){return typeof friendly==='function'?friendly(x):(x&&x.message)||String(x)}
  function fd(v){try{return new Date(v).toLocaleString('es-CL')}catch(x){return ''}}
  async function loadMsgs(d){
    if(d.dataset.busy)return;d.dataset.busy='1';var box=d.querySelector('.pmAdmMsgList');
    try{var r=await client().rpc('admin_list_order_messages',{p_order_id:d.getAttribute('data-oid')});
      if(r.error){box.innerHTML='<div class="pmMuted">No pude cargar los mensajes: '+e(errText(r.error))+'</div>';return}
      var list=r.data||[];
      box.innerHTML=list.length?list.map(function(x){var pm=x.author==='admin';
        return '<div class="pmAdmMsg '+(pm?'pmAdmMine':'pmAdmBuyer')+'"><div><b>'+(pm?(x.kind==='payment_approved'?'Paw Mart (automático)':'Paw Mart'):'Comprador')+'</b> <span class="pmMuted">'+e(fd(x.created_at))+'</span></div><div class="pmAdmBody">'+e(x.body)+'</div></div>'}).join(''):
        '<div class="pmMuted">Aún no hay mensajes en este pedido.</div>';
      var nb=d.querySelector('.pmAdmNew');if(nb)nb.remove();
      if(Array.isArray(ORDERS)){var o=ORDERS.find(function(z){return z.id===d.getAttribute('data-oid')});if(o){o.messages_unread=0;o.messages_count=list.length}}
    }catch(x){box.innerHTML='<div class="pmMuted">No pude cargar los mensajes: '+e(errText(x))+'</div>'}
    finally{delete d.dataset.busy}
  }
  document.addEventListener('toggle',function(ev){var d=ev.target;if(d&&d.classList&&d.classList.contains('pmAdmMsgs')&&d.open)loadMsgs(d)},true);
  document.addEventListener('click',async function(ev){
    var b=ev.target.closest&&ev.target.closest('button[data-pmomsg="send"]');if(!b)return;
    ev.stopImmediatePropagation();
    var d=b.closest('.pmAdmMsgs'),ta=d.querySelector('textarea'),note=d.querySelector('.pmAdmMsgNote'),text=ta.value.trim();
    if(!text){note.textContent='Escribe la respuesta.';ta.focus();return}
    b.disabled=true;note.textContent='Enviando…';
    var r=await client().rpc('admin_send_order_message',{p_order_id:d.getAttribute('data-oid'),p_body:text});
    b.disabled=false;
    if(r.error){note.textContent='No se envió: '+errText(r.error);return}
    ta.value='';note.textContent='Respuesta enviada.';await loadMsgs(d);
  },true);
  document.addEventListener('click',async function(ev){
    var b=ev.target.closest&&ev.target.closest('button[data-pmcode]');if(!b)return;
    ev.stopImmediatePropagation();
    var inp=b.parentNode.querySelector('input'),card=b.closest('.reqCard')||document,note=card.querySelector('.pmCodeMsg'),code=(inp.value||'').replace(/\D/g,'');
    function say(t){if(note)note.textContent=t;else alert(t)}
    if(code.length!==6){say('El código tiene 6 números.');inp.focus();return}
    b.disabled=true;say('Revisando el código…');
    var r=b.dataset.pmcode==='pickup'?await client().rpc('admin_confirm_pickup',{p_order_id:b.dataset.oid,p_seller_id:b.dataset.sid,p_code:code}):
      await client().rpc('admin_confirm_delivery',{p_order_id:b.dataset.oid,p_code:code});
    b.disabled=false;
    if(r.error){say('No se pudo confirmar: '+errText(r.error));return}
    var d=r.data||{};if(!d.ok){say(d.error||'El código no coincide.');inp.select();return}
    say(b.dataset.pmcode==='delivery'?'Entrega confirmada. El pedido quedó entregado.':d.left?'Retiro confirmado. Falta retirar en '+d.left+(d.left>1?' tiendas.':' tienda.'):'Retiro confirmado. El pedido pasó a «En reparto» y avisamos al comprador.');
    if(typeof loadOrders==='function')setTimeout(loadOrders,900);
  },true);
  new MutationObserver(function(){document.querySelectorAll('details.pmAdmMsgs[open]:not([data-seen])').forEach(function(d){d.setAttribute('data-seen','1');loadMsgs(d)})})
    .observe(document.body,{childList:true,subtree:true});
  try{if(typeof ORDER_NEXT==='object'&&ORDER_NEXT.pending&&ORDER_NEXT.pending[0])ORDER_NEXT.pending[0][1]='Confirmar pago recibido';
    if(ORDER_NEXT.paid&&ORDER_NEXT.paid[0])ORDER_NEXT.paid[0][1]='Pasar a retiro / preparación';
    if(ORDER_NEXT.processing&&ORDER_NEXT.processing[0])ORDER_NEXT.processing[0][1]='Marcar en camino';}catch(x){}
  var css=document.createElement('style');css.textContent='.pmCodeIn{display:inline-flex;gap:6px;align-items:center;flex-wrap:wrap}.pmCodeIn input{width:110px;border:1px solid #cbd5e1;border-radius:8px;padding:6px 8px;font:inherit;letter-spacing:2px}.pmCodeRow{margin-top:8px}.pmCodeMsg{margin-top:6px;min-height:1em}.pmOkTxt{color:#166534;font-weight:600}.pmAdmMsgs{margin-top:10px;border-top:1px dashed #cbd5e1;padding-top:8px}.pmAdmMsgs summary{cursor:pointer;font-weight:600}.pmAdmMsgList{display:flex;flex-direction:column;gap:6px;margin:8px 0}.pmAdmMsg{border-radius:10px;padding:8px 10px;font-size:14px;max-width:92%}.pmAdmBuyer{background:#fff7ed;border:1px solid #fed7aa;align-self:flex-start}.pmAdmMine{background:#f0fdf4;border:1px solid #bbf7d0;align-self:flex-end}.pmAdmBody{white-space:pre-wrap;margin-top:2px}.pmAdmMsgs textarea{width:100%;box-sizing:border-box;border:1px solid #cbd5e1;border-radius:10px;padding:8px;font:inherit;margin-bottom:6px}.pmOrderExtra{margin-top:6px}.pmShipTable th{text-align:left;font-size:12px;color:#5b6b63;padding:4px 6px}.pmMuted{color:#64748b}';document.head.appendChild(css);
})();
