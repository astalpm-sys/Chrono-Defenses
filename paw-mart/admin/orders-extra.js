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
      var pts=(o.payouts||[]).map(function(x){return '<tr><td>'+e(x.seller)+'</td><td class="num">'+m(x.base)+'</td><td class="num">'+(x.commission_percent==null?'Por definir':m(x.commission)+' ('+String(Number(x.commission_percent)).replace('.',',')+' %)')+'</td><td class="num"><b>'+(x.payout==null?'Por definir':m(x.payout))+'</b></td></tr>'}).join('');
      extra='<div class="reqGrid pmOrderExtra">'+who+dest+ship+'<div><b>Entrega:</b> despacho en Talca por Paw Mart</div>'+pay+'</div>'+
        (pts?'<table class="orderItems pmShipTable"><thead><tr><th>Retirar en</th><th>Precio de venta</th><th>Comisión</th><th>Pagar al retirar</th></tr></thead><tbody>'+pts+'</tbody></table>':'');
    }
    var i=html.indexOf('<table class="orderItems">');
    return i>=0?html.slice(0,i)+extra+html.slice(i):html+extra;
  };
  try{if(typeof ORDER_NEXT==='object'&&ORDER_NEXT.pending&&ORDER_NEXT.pending[0])ORDER_NEXT.pending[0][1]='Confirmar pago recibido';
    if(ORDER_NEXT.paid&&ORDER_NEXT.paid[0])ORDER_NEXT.paid[0][1]='Pasar a retiro / preparación';
    if(ORDER_NEXT.processing&&ORDER_NEXT.processing[0])ORDER_NEXT.processing[0][1]='Marcar en camino';}catch(x){}
  var css=document.createElement('style');css.textContent='.pmOrderExtra{margin-top:6px}.pmShipTable th{text-align:left;font-size:12px;color:#5b6b63;padding:4px 6px}.pmMuted{color:#64748b}';document.head.appendChild(css);
})();
