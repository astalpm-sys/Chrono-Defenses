/* Panel Paw Mart · Pedidos: comprador invitado, RUT, dirección y despacho por vendedor. */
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
    var i=html.indexOf('<table class="orderItems">');
    return i>=0?html.slice(0,i)+extra+html.slice(i):html+extra;
  };
  var css=document.createElement('style');css.textContent='.pmOrderExtra{margin-top:6px}.pmShipTable th{text-align:left;font-size:12px;color:#5b6b63;padding:4px 6px}';document.head.appendChild(css);
})();
