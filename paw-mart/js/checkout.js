/* Paw Mart · Compra con RUT (también como invitado), despacho por vendedor y seguimiento.
   Usa solo funciones públicas de la base (RPC) con la clave publicable. */
(function(){
  'use strict';
  function $(id){return document.getElementById(id)}
  function esc(v){return String(v==null?'':v).replace(/[&<>"']/g,function(c){return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]})}
  function clp(n){return typeof money==='function'?money(Number(n)||0):'$'+(Number(n)||0).toLocaleString('es-CL')}
  function errMsg(e,f){return typeof friendlyError==='function'?friendlyError(e,f):(e&&e.message)||f}
  function client(){return typeof sb!=='undefined'&&sb?sb:null}
  var REGIONS=null;

  // ---- RUT -------------------------------------------------------------
  function normalizeRut(v){
    var s=String(v||'').toUpperCase().replace(/[^0-9K]/g,'');
    if(s.length<8||s.length>9)return null;
    var body=s.slice(0,-1),dv=s.slice(-1);if(!/^[0-9]+$/.test(body))return null;
    var sum=0,m=2;for(var i=body.length-1;i>=0;i--){sum+=Number(body[i])*m;m=m===7?2:m+1}
    var r=11-(sum%11),exp=r===11?'0':r===10?'K':String(r);
    return dv===exp?body.replace(/^0+/,'')+'-'+dv:null;
  }
  function formatRut(n){if(!n)return '';var p=n.split('-');return p[0].replace(/\B(?=(\d{3})+(?!\d))/g,'.')+'-'+p[1]}
  window.pmNormalizeRut=normalizeRut;

  async function loadRegions(){
    if(REGIONS)return REGIONS;
    var c=client();if(!c)return [];
    var r=await c.rpc('list_regions');REGIONS=r.error?[]:(r.data||[]);return REGIONS;
  }
  // ---- Recetas ----------------------------------------------------------
  var RX_BUCKET='prescriptions',RX_MAX=5*1024*1024,RX_TYPES={'application/pdf':'pdf','image/jpeg':'jpg','image/png':'png','image/webp':'webp'};
  function rxCartNames(){
    var list=typeof products!=='undefined'?products:[];
    return (typeof cart!=='undefined'?cart:[]).filter(function(c){
      if(c.rx)return true;var p=list.find(function(x){return x.id&&x.id===c.id});return !!(p&&p.rx)}).map(function(c){return c.name});
  }
  function rxFilesError(files,min){
    if(files.length<min)return 'Sube la receta médica veterinaria (PDF o foto).';
    if(files.length>3)return 'Puedes subir hasta 3 archivos de receta.';
    for(var i=0;i<files.length;i++){if(!RX_TYPES[files[i].type])return 'La receta debe ser PDF, JPG, PNG o WEBP.';if(files[i].size>RX_MAX)return 'Cada archivo de receta puede pesar hasta 5 MB.'}
    return null;
  }
  async function rxUpload(files){
    var s=getSession(),c=client(),paths=[];
    try{for(var i=0;i<files.length;i++){
      var path=s.id+'/receta-'+Date.now()+'-'+i+'.'+RX_TYPES[files[i].type];
      var r=await c.storage.from(RX_BUCKET).upload(path,files[i],{contentType:files[i].type,upsert:false});
      if(r.error)throw r.error;paths.push(path)}}
    catch(e){if(paths.length)c.storage.from(RX_BUCKET).remove(paths).catch(function(){});throw e}
    return paths;
  }
  function rxRemove(paths){if(paths&&paths.length)client().storage.from(RX_BUCKET).remove(paths).catch(function(){})}
  function rxFilesButtons(files){
    return (files||[]).map(function(f,i){return '<button type="button" class="pmLink" data-rxfile="'+esc(f)+'">Ver receta'+(files.length>1?' '+(i+1):'')+'</button>'}).join(' · ');
  }
  function bindRxFiles(root){
    root.querySelectorAll('[data-rxfile]').forEach(function(b){b.addEventListener('click',function(){if(window.pmOpenPrivateFile)window.pmOpenPrivateFile(RX_BUCKET,b.getAttribute('data-rxfile'))})});
  }
  function rxBadge(r){var cls=r.status==='approved'?'ok':r.status==='rejected'?'bad':'warn';return '<span class="pmRxSt '+cls+'">'+esc(r.status_label)+'</span>'}

  function cartItems(){return (typeof cart!=='undefined'?cart:[]).filter(function(p){return p.id}).map(function(p){return {product_id:p.id,quantity:p.qty||1}})}

  // ---- Modal genérico ---------------------------------------------------
  function modal(id,title){
    var m=$(id);if(m)return m;
    m=document.createElement('div');m.className='modal';m.id=id;m.setAttribute('role','dialog');m.setAttribute('aria-modal','true');
    m.innerHTML='<div class="box pmBox"><button class="close" type="button" aria-label="Cerrar">×</button><h2>'+esc(title)+'</h2><div class="pmBody"></div></div>';
    m.querySelector('.close').addEventListener('click',function(){m.classList.remove('show')});
    m.addEventListener('click',function(e){if(e.target===m)m.classList.remove('show')});
    document.body.appendChild(m);return m;
  }

  // ---- Checkout ---------------------------------------------------------
  var quoteState={ok:false},rxBlocked=false,rxNeeded=false;
  async function openCheckout(){
    if(typeof cart==='undefined'||!cart.length){alert('Tu canasta está vacía. Agrega productos antes de continuar.');return}
    if(typeof requireBackend==='function'&&!requireBackend())return;
    if(!cartItems().length){alert('Los productos de tu canasta ya no están disponibles. Vuelve a agregarlos desde la tienda.');return}
    var session=typeof getSession==='function'?getSession():null;
    var rxNames=rxCartNames();rxNeeded=rxNames.length>0;rxBlocked=rxNeeded&&!session;
    var rxBlock=!rxNeeded?'':session?
      '<div class="pmRxBox"><b>Receta médica veterinaria</b><p>'+esc(rxNames.join(', '))+' requiere'+(rxNames.length>1?'n':'')+' receta. Sube una foto o PDF de la receta (hasta 3 archivos de 5 MB). Solo la ven el equipo veterinario de Paw Mart y el vendedor, y se revisa antes del envío.</p><input type="file" id="coRx" multiple accept="application/pdf,image/jpeg,image/png,image/webp"></div>':
      '<div class="pmRxBox"><b>Tu canasta tiene productos con receta</b><p>'+esc(rxNames.join(', '))+' requiere'+(rxNames.length>1?'n':'')+' receta médica veterinaria. Para comprarlos, <button type="button" class="pmLink" id="pmCoLoginRx">inicia sesión o crea tu cuenta</button>: así tu receta queda guardada de forma privada. También puedes quitarlos de la canasta y comprar el resto como invitado.</p></div>';
    var m=modal('pmCheckout','Datos para tu pedido'),body=m.querySelector('.pmBody');
    body.innerHTML=
      (session?'':'<p class="pmHint">Puedes comprar sin crear una cuenta. Si ya tienes cuenta, <button type="button" class="pmLink" id="pmCoLogin">inicia sesión</button> para ver tus pedidos en «Mis pedidos».</p>')+
      '<form id="pmCheckoutForm" novalidate>'+
      '<div class="pmGrid2"><label>RUT<input id="coRut" autocomplete="off" inputmode="text" placeholder="12.345.678-5" required></label>'+
      '<label>Nombre completo<input id="coName" autocomplete="name" required maxlength="120"></label></div>'+
      '<p class="pmFieldMsg" id="coRutMsg" aria-live="polite"></p>'+
      '<div class="pmGrid2"><label>Correo<input id="coEmail" type="email" autocomplete="email" required maxlength="254"></label>'+
      '<label>Teléfono<input id="coPhone" type="tel" autocomplete="tel" required maxlength="30" placeholder="+56 9 1234 5678"></label></div>'+
      '<div class="pmGrid2"><label>Región<select id="coRegion" required><option value="">Elige tu región</option></select></label>'+
      '<label>Comuna<input id="coCommune" autocomplete="address-level2" required maxlength="80"></label></div>'+
      '<label>Dirección<input id="coAddress" autocomplete="street-address" required maxlength="200" placeholder="Calle, número, depto."></label>'+
      '<label>Indicaciones para el despacho (opcional)<input id="coNotes" maxlength="300"></label>'+
      '<div id="coQuote" class="pmQuote"><p class="pmHint">Elige tu región para ver el costo de despacho de cada vendedor.</p></div>'+
      '<p class="notice">Aún no se cobra en línea: registramos tu pedido y Paw Mart te contactará para el pago. Cada vendedor despacha sus propios productos.</p>'+
      rxBlock+'<p class="pmFieldMsg" id="coMsg" aria-live="polite"></p>'+
      '<button class="green" type="submit" id="coSubmit" disabled>Registrar pedido</button></form>';
    var loginRx=$('pmCoLoginRx');if(loginRx)loginRx.addEventListener('click',function(){m.classList.remove('show');if(typeof closeModal==='function')closeModal('cartModal');if(typeof openAccount==='function')openAccount()});
    var login=$('pmCoLogin');if(login)login.addEventListener('click',function(){m.classList.remove('show');if(typeof closeModal==='function')closeModal('cartModal');if(typeof openAccount==='function')openAccount()});
    if(typeof closeModal==='function')closeModal('cartModal');
    m.classList.add('show');
    var regions=await loadRegions(),sel=$('coRegion');
    regions.forEach(function(r){var o=document.createElement('option');o.value=o.textContent=r;sel.appendChild(o)});
    if(session){
      var p=session.profile||{};
      $('coName').value=p.full_name||(session.name&&session.name!==session.email?session.name:'')||'';
      $('coEmail').value=session.email||'';$('coPhone').value=p.phone||'';
      var c=client();if(c){var r=await c.rpc('get_my_rut');if(!r.error&&r.data){$('coRut').value=formatRut(r.data);$('coRut').readOnly=true;$('coRutMsg').textContent='RUT registrado en tu cuenta.'}}
    }
    $('coRut').addEventListener('input',function(){var n=normalizeRut(this.value);$('coRutMsg').textContent=this.value&&!n?'Revisa tu RUT: el dígito verificador no coincide.':'';});
    $('coRut').addEventListener('blur',function(){var n=normalizeRut(this.value);if(n)this.value=formatRut(n)});
    sel.addEventListener('change',refreshQuote);
    $('pmCheckoutForm').addEventListener('submit',submitCheckout);
  }

  async function refreshQuote(){
    var region=$('coRegion').value,box=$('coQuote'),btn=$('coSubmit');quoteState={ok:false};btn.disabled=true;
    if(!region){box.innerHTML='<p class="pmHint">Elige tu región para ver el costo de despacho de cada vendedor.</p>';return}
    box.innerHTML='<p class="pmHint">Calculando despacho…</p>';
    var r=await client().rpc('quote_shipping',{p_items:cartItems(),p_region:region});
    if(r.error){box.innerHTML='<p class="pmFieldMsg">'+esc(errMsg(r.error,'No pudimos calcular el despacho.'))+'</p>';return}
    var q=r.data||{};quoteState={ok:!!q.all_ship,quote:q};
    box.innerHTML='<table class="pmQuoteTable"><thead><tr><th>Vendedor</th><th>Productos</th><th>Despacho</th></tr></thead><tbody>'+
      (q.sellers||[]).map(function(s){
        var ship=!s.ships?'<span class="pmBad">No despacha a '+esc(region)+'</span>':s.cost_pending?'Por confirmar con el vendedor':
          (Number(s.shipping_cost)===0?'Gratis':clp(s.shipping_cost));
        var extra=s.ships&&!s.cost_pending&&s.free_shipping_over&&Number(s.shipping_cost)>0?'<small>Gratis desde '+clp(s.free_shipping_over)+'</small>':'';
        var days=s.shipping_days?'<small>'+esc(s.shipping_days)+'</small>':'';
        return '<tr><td>'+esc(s.seller)+'</td><td>'+clp(s.subtotal)+'</td><td>'+ship+extra+days+'</td></tr>'}).join('')+
      '</tbody></table><div class="pmTotals"><span>Productos <b>'+clp(q.subtotal)+'</b></span><span>Despacho <b>'+clp(q.shipping)+'</b></span><span class="pmGrand">Total <b>'+clp(q.total)+'</b></span></div>'+
      (q.all_ship?'':'<p class="pmFieldMsg">Algunos vendedores no despachan a tu región. Quita esos productos de la canasta o elige otra dirección.</p>');
    btn.disabled=!q.all_ship||rxBlocked;
    if(rxBlocked)box.insertAdjacentHTML('beforeend','<p class="pmFieldMsg">Inicia sesión para comprar los productos con receta, o quítalos de la canasta.</p>');
  }

  async function submitCheckout(e){
    e.preventDefault();
    var msg=$('coMsg'),btn=$('coSubmit');msg.textContent='';
    var rut=normalizeRut($('coRut').value);
    var buyer={rut:rut,name:$('coName').value.trim(),email:$('coEmail').value.trim(),phone:$('coPhone').value.trim(),
      region:$('coRegion').value,commune:$('coCommune').value.trim(),address:$('coAddress').value.trim(),notes:$('coNotes').value.trim()};
    if(!rut){msg.textContent='Revisa tu RUT: el dígito verificador no coincide.';$('coRut').focus();return}
    if(!buyer.name||!buyer.email||!buyer.phone||!buyer.region||!buyer.commune||!buyer.address){msg.textContent='Completa todos los datos obligatorios.';return}
    if(!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(buyer.email)){msg.textContent='Revisa tu correo electrónico.';return}
    if(!quoteState.ok){msg.textContent='Algunos vendedores no despachan a tu región.';return}
    if(rxBlocked){msg.textContent='Inicia sesión para comprar los productos con receta, o quítalos de la canasta.';return}
    var rxFiles=rxNeeded&&$('coRx')?Array.prototype.slice.call($('coRx').files):[],rxPaths=[];
    if(rxNeeded){var bad=rxFilesError(rxFiles,1);if(bad){msg.textContent=bad;return}}
    btn.disabled=true;btn.textContent='Registrando…';
    if(rxNeeded){
      try{msg.textContent='Subiendo receta…';rxPaths=await rxUpload(rxFiles);msg.textContent=''}
      catch(err){btn.disabled=false;btn.textContent='Registrar pedido';msg.textContent=errMsg(err,'No pudimos subir la receta. Inténtalo nuevamente.');return}
      buyer.prescription_paths=rxPaths;
    }
    var r=await client().rpc('create_order_checkout',{p_items:cartItems(),p_buyer:buyer});
    btn.textContent='Registrar pedido';
    if(r.error){rxRemove(rxPaths);btn.disabled=false;msg.textContent=errMsg(r.error,'No pudimos registrar tu pedido. Inténtalo nuevamente.');return}
    var d=r.data||{};
    cart=[];if(typeof updateCart==='function')updateCart();
    $('pmCheckout').querySelector('.pmBody').innerHTML=
      '<div class="pmDone"><p class="pmDoneCode">Pedido <b>'+esc(d.code)+'</b></p>'+
      '<p>Total: <b>'+clp(d.total)+'</b> ('+clp(d.subtotal)+' en productos y '+clp(d.shipping)+' de despacho).</p>'+
      '<p>No se ha realizado ningún cobro: Paw Mart te contactará al correo '+esc(buyer.email)+' para el pago.</p>'+
      (d.prescription?'<p>Tu receta quedó por validar. Un médico veterinario la revisa antes del envío; verás el resultado en «Mis pedidos».</p>':'')+
      (d.guest?'<p>Guarda tu código. Puedes seguir el pedido con el código y tu correo en «Seguir mi pedido».</p>':'<p>Puedes revisarlo en «Mis pedidos».</p>')+
      '<button class="green" type="button" id="pmDoneOk">Entendido</button></div>';
    $('pmDoneOk').addEventListener('click',function(){$('pmCheckout').classList.remove('show')});
  }
  window.startCheckout=openCheckout;

  // ---- Seguir mi pedido (sin sesión) ----------------------------------
  function shipmentsHtml(list){
    return (list||[]).map(function(s){
      var t=s.tracking_number?' · '+esc(s.courier||'')+' '+esc(s.tracking_number):'';
      var cost=s.cost_pending?'despacho por confirmar':(Number(s.shipping_cost)===0?'despacho gratis':'despacho '+clp(s.shipping_cost));
      return '<p class="pmShip"><b>'+esc(s.seller)+':</b> '+esc(s.status_label)+t+' <small>('+cost+')</small></p>'}).join('');
  }
  window.pmShipmentsHtml=shipmentsHtml;
  function openTrack(){
    var m=modal('pmTrack','Seguir mi pedido'),body=m.querySelector('.pmBody');
    body.innerHTML='<form id="pmTrackForm"><label>Código del pedido<input id="trCode" required placeholder="PM-20261213-ABC123" maxlength="40"></label>'+
      '<label>Correo usado en la compra<input id="trEmail" type="email" required maxlength="254"></label>'+
      '<button class="green" type="submit">Buscar</button></form><div id="trOut" aria-live="polite"></div>';
    m.classList.add('show');
    $('pmTrackForm').addEventListener('submit',async function(e){
      e.preventDefault();var out=$('trOut');out.innerHTML='<p class="pmHint">Buscando…</p>';
      var c=client();if(!c){out.innerHTML='<p class="pmFieldMsg">La tienda no está conectada.</p>';return}
      var r=await c.rpc('track_order',{p_code:$('trCode').value.trim(),p_email:$('trEmail').value.trim()});
      if(r.error){out.innerHTML='<p class="pmFieldMsg">'+esc(errMsg(r.error,'No encontramos un pedido con ese código y correo.'))+'</p>';return}
      var o=r.data;
      out.innerHTML='<article class="profileCase"><div class="profileCaseTop"><b>'+esc(o.code)+'</b><span>'+esc(o.status)+'</span></div>'+
        '<p><b>Fecha:</b> '+new Date(o.created_at).toLocaleString('es-CL')+' · <b>Total:</b> '+clp(o.total)+'</p>'+
        (o.items||[]).map(function(i){return '<p>'+esc(i.quantity)+' × '+esc(i.product_name)+'</p>'}).join('')+shipmentsHtml(o.shipments)+'</article>';
    });
  }
  window.openTrackOrder=openTrack;

  // ---- Mis pedidos -----------------------------------------------------
  window.showMyOrders=async function(){
    var sec=$('ordersSection'),out=$('ordersContent');if(!sec||!out)return;sec.style.display='block';
    var session=getSession();if(!session||!client()){out.innerHTML='<p>Inicia sesión para ver tus pedidos.</p>';return}
    out.innerHTML='<p>Cargando…</p>';
    var both=await Promise.all([client().rpc('list_my_orders'),client().rpc('list_my_order_prescriptions')]),r=both[0];
    if(r.error){console.error(r.error);out.innerHTML='<p>No pudimos cargar tus pedidos. Recarga la página.</p>';return}
    var orders=r.data||[],rxBy={};
    (both[1].error?[]:(both[1].data||[])).forEach(function(x){(rxBy[x.code]=rxBy[x.code]||[]).push(x)});
    out.innerHTML=orders.length?orders.map(function(o){
      return '<article class="profileCase"><div class="profileCaseTop"><b>'+esc(o.code)+'</b><span>'+esc(o.status)+'</span></div>'+
        '<p><b>Fecha:</b> '+new Date(o.created_at).toLocaleString('es-CL')+' · <b>Total:</b> '+clp(o.total)+(o.shipping!=null?' <small>(incluye '+clp(o.shipping)+' de despacho)</small>':'')+'</p>'+
        (o.region?'<p><b>Despacho a:</b> '+esc(o.commune||'')+', '+esc(o.region)+'</p>':'')+
        (o.items||[]).map(function(i){return '<p>'+esc(i.quantity)+' × '+esc(i.product_name)+' · '+clp(i.unit_price)+' c/u</p>'}).join('')+
        shipmentsHtml(o.shipments)+buyerRxHtml(o,rxBy[o.code]||[])+'</article>'}).join(''):'<p>Aún no tienes pedidos registrados.</p>';
    bindRxFiles(out);
    out.querySelectorAll('.pmRxResend button').forEach(function(b){b.addEventListener('click',async function(){
      var f=b.closest('.pmRxResend'),inp=f.querySelector('input[type=file]'),msg=f.querySelector('.pmFieldMsg'),files=Array.prototype.slice.call(inp.files);
      var bad=rxFilesError(files,1);if(bad){msg.textContent=bad;return}
      b.disabled=true;msg.textContent='Subiendo receta…';var paths=[];
      try{paths=await rxUpload(files)}catch(err){b.disabled=false;msg.textContent=errMsg(err,'No pudimos subir la receta.');return}
      var res=await client().rpc('resubmit_my_prescription',{p_code:f.getAttribute('data-code'),p_paths:paths});
      if(res.error){rxRemove(paths);b.disabled=false;msg.textContent=errMsg(res.error,'No pudimos enviar la receta.');return}
      window.showMyOrders();
    })});
    sec.scrollIntoView({behavior:'smooth',block:'start'});
  };

  function buyerRxHtml(o,list){
    if(!list.length)return '';
    var rejected=list.some(function(x){return x.status==='rejected'});
    var closed=['Cancelado','Reembolsado','Entregado'].indexOf(o.status||'')>=0;
    return '<div class="pmRxLine">'+list.map(function(x){
      return '<p><b>Receta'+(list.length>1?' ('+esc(x.seller)+')':'')+':</b> '+rxBadge(x)+(x.status==='rejected'&&x.notes?' <small>Motivo: '+esc(x.notes)+'</small>':'')+' '+rxFilesButtons(x.files)+'</p>'}).join('')+
      (rejected&&!closed?'<div class="pmRxResend" data-code="'+esc(o.code)+'"><small>Sube una nueva receta (PDF o foto, hasta 3 archivos):</small><input type="file" multiple accept="application/pdf,image/jpeg,image/png,image/webp"><button type="button" class="navbtn">Enviar nueva receta</button><p class="pmFieldMsg" aria-live="polite"></p></div>':'')+'</div>';
  }

  // ---- Vendedor: Mis ventas con despacho ------------------------------
  window.showMySales=async function(){
    var sec=$('salesSection'),out=$('salesContent');if(!sec||!out)return;sec.style.display='block';
    var session=getSession();if(!session||!client()){out.innerHTML='<p>Inicia sesión para ver tus ventas.</p>';return}
    out.innerHTML='<p>Cargando…</p>';
    var both=await Promise.all([client().rpc('list_my_sales'),client().rpc('list_my_sale_prescriptions')]),r=both[0];
    if(r.error){console.error(r.error);out.innerHTML='<p>No pudimos cargar tus ventas. Recarga la página.</p>';return}
    var rows=Array.isArray(r.data)?r.data:[],rxBy={};
    (both[1].error?[]:(both[1].data||[])).forEach(function(x){rxBy[x.code]=x});
    if(!rows.length){out.innerHTML='<p>Aún no tienes ventas registradas.</p>';sec.scrollIntoView({behavior:'smooth',block:'start'});return}
    out.innerHTML=rows.map(function(o){
      var total=(o.items||[]).reduce(function(v,i){return v+(Number(i.line_total)||0)},0),sh=o.shipment,actions='';
      var paid=['paid','processing','dispatched'].indexOf(o.status)>=0;
      if(sh&&paid&&(sh.status==='pending'||sh.status==='preparing')){
        actions='<div class="pmShipForm" data-code="'+esc(o.code)+'">'+(sh.status==='pending'?'<button type="button" class="navbtn" data-act="preparing">Marcar en preparación</button>':'')+
          '<input placeholder="Empresa de transporte" maxlength="60" data-f="courier"><input placeholder="Número de seguimiento" maxlength="80" data-f="tracking">'+
          '<button type="button" class="green" data-act="shipped">Marcar como enviado</button></div>';
      }else if(sh&&paid&&sh.status==='shipped'){
        actions='<div class="pmShipForm" data-code="'+esc(o.code)+'"><button type="button" class="green" data-act="delivered">Marcar como entregado</button></div>';
      }
      var who=o.buyer_name?'<p><b>Comprador:</b> '+esc(o.buyer_name)+(o.buyer_phone?' · '+esc(o.buyer_phone):'')+'</p>':'';
      var dest=o.region?'<p><b>Despacho a:</b> '+(o.address?esc(o.address)+', ':'')+esc(o.commune||'')+', '+esc(o.region)+(o.notes?' · '+esc(o.notes):'')+'</p>':'';
      var rx=rxBy[o.code],rxHtml='';
      if(rx){
        var canReview=(!sh||['shipped','delivered'].indexOf(sh.status)<0)&&['cancelled','refunded'].indexOf(o.status)<0;
        rxHtml='<div class="pmRxLine" data-rx="'+esc(rx.id)+'"><p><b>Receta:</b> '+rxBadge(rx)+(rx.reviewer_role?' <small>(revisó '+(rx.reviewer_role==='equipo'?'el equipo de Paw Mart':'tu tienda')+')</small>':'')+' '+rxFilesButtons(rx.files)+'</p>'+
          (rx.notes?'<p><small>Comentario: '+esc(rx.notes)+'</small></p>':'')+
          '<p><small>Productos con receta: '+esc((rx.items||[]).map(function(i){return i.quantity+' × '+i.product_name}).join(', '))+'</small></p>'+
          (canReview&&rx.status!=='approved'?'<div class="pmRxActs"><button type="button" class="green" data-rxdec="approved">Aprobar receta</button>'+(rx.status==='pending'?'<button type="button" class="navbtn" data-rxdec="rejected">Rechazar receta</button>':'')+'</div>':'')+
          (rx.status!=='approved'?'<p class="pmHint">No podrás marcar el envío como enviado hasta que la receta esté aprobada (por tu tienda o por el equipo de Paw Mart).</p>':'')+'</div>';
      }
      var shipLine=sh?'<p><b>Despacho:</b> '+esc(sh.status_label)+(sh.tracking_number?' · '+esc(sh.courier||'')+' '+esc(sh.tracking_number):'')+'</p>':'';
      return '<article class="profileCase"><div class="profileCaseTop"><b>'+esc(o.code)+'</b><span>'+esc(o.status_label)+'</span></div>'+
        '<p><b>Fecha:</b> '+new Date(o.created_at).toLocaleString('es-CL')+' · <b>Tus productos:</b> '+clp(total)+'</p>'+who+dest+
        (o.items||[]).map(function(i){return '<p>'+esc(i.quantity)+' × '+esc(i.product_name)+' · '+clp(i.unit_price)+' c/u</p>'}).join('')+
        rxHtml+shipLine+(!paid&&o.status==='pending'?'<p class="pmHint">Prepara el envío cuando Paw Mart confirme el pago. Los datos de despacho aparecen al confirmarse.</p>':'')+actions+'<p class="pmFieldMsg" aria-live="polite"></p></article>'}).join('');
    bindRxFiles(out);
    out.querySelectorAll('.pmRxLine button[data-rxdec]').forEach(function(b){b.addEventListener('click',async function(){
      var line=b.closest('.pmRxLine'),art=b.closest('.profileCase'),msg=art.querySelector('.pmFieldMsg'),dec=b.getAttribute('data-rxdec'),notes=null;
      if(dec==='rejected'){notes=prompt('¿Por qué rechazas la receta? El comprador verá este motivo para corregirla.','');if(notes===null)return;notes=notes.trim();if(!notes){msg.textContent='Escribe el motivo del rechazo.';return}}
      else if(!confirm('¿Aprobar la receta? Confirma que la revisaste y corresponde a los productos del pedido.'))return;
      b.disabled=true;
      var res=await client().rpc('review_prescription',{p_id:line.getAttribute('data-rx'),p_decision:dec,p_notes:notes});
      if(res.error){b.disabled=false;msg.textContent=errMsg(res.error,'No pudimos guardar la revisión.');return}
      window.showMySales();
    })});
    out.querySelectorAll('.pmShipForm button[data-act]').forEach(function(b){b.addEventListener('click',async function(){
      var f=b.closest('.pmShipForm'),art=b.closest('.profileCase'),msg=art.querySelector('.pmFieldMsg');
      var get=function(k){var i=f.querySelector('[data-f="'+k+'"]');return i?i.value.trim():''};
      b.disabled=true;
      var res=await client().rpc('seller_update_shipment',{p_code:f.getAttribute('data-code'),p_status:b.getAttribute('data-act'),p_courier:get('courier')||null,p_tracking:get('tracking')||null});
      if(res.error){b.disabled=false;msg.textContent=errMsg(res.error,'No pudimos actualizar el despacho.');return}
      window.showMySales();
    })});
    sec.scrollIntoView({behavior:'smooth',block:'start'});
  };

  // ---- Vendedor: configuración de despacho ----------------------------
  async function renderShippingSettings(){
    var panel=$('sellerPanel');if(!panel||panel.style.display==='none')return;
    var box=$('pmShipping');
    if(!box){
      box=document.createElement('section');box.id='pmShipping';box.className='pmShipping';
      var anchor=$('sellerMessage');if(!anchor)return;anchor.parentNode.insertBefore(box,anchor.nextSibling);
    }
    if(box.getAttribute('data-loaded')==='1')return;box.setAttribute('data-loaded','1');
    box.innerHTML='<h3>Despacho</h3><p class="pmHint">Cargando…</p>';
    var r=await client().rpc('get_my_shipping_settings');
    if(r.error){box.innerHTML='<h3>Despacho</h3><p class="pmFieldMsg">'+esc(errMsg(r.error,'No pudimos cargar tu despacho.'))+'</p>';box.removeAttribute('data-loaded');return}
    var s=r.data||{},mine=s.regions||[];
    box.innerHTML='<h3>Despacho</h3><p class="pmHint">'+(s.configured?'Así ven los compradores tu despacho.':'Aún no configuras tu despacho: los compradores verán «Por confirmar con el vendedor». Elige tus regiones y tu costo.')+'</p>'+
      '<fieldset class="pmRegions"><legend>Regiones a las que despachas</legend><label class="pmAll"><input type="checkbox" id="shAll"> Todo Chile</label>'+
      (s.all_regions||[]).map(function(rg){return '<label><input type="checkbox" name="shRegion" value="'+esc(rg)+'"'+(mine.indexOf(rg)>=0?' checked':'')+'> '+esc(rg)+'</label>'}).join('')+'</fieldset>'+
      '<div class="pmGrid2"><label>Costo de despacho por pedido (CLP)<input id="shCost" type="number" min="0" step="1" value="'+esc(s.configured?s.cost:'')+'" placeholder="Ej: 3990"></label>'+
      '<label>Despacho gratis desde (CLP, opcional)<input id="shFree" type="number" min="1" step="1" value="'+esc(s.free_over||'')+'"></label></div>'+
      '<label>Plazo de despacho (opcional)<input id="shDays" maxlength="80" value="'+esc(s.days||'')+'" placeholder="Ej: 2 a 4 días hábiles"></label>'+
      '<button type="button" class="green" id="shSave">Guardar despacho</button><p class="pmFieldMsg" id="shMsg" aria-live="polite"></p>';
    var boxes=box.querySelectorAll('input[name="shRegion"]'),all=$('shAll');
    all.checked=boxes.length&&Array.prototype.every.call(boxes,function(b){return b.checked});
    all.addEventListener('change',function(){boxes.forEach(function(b){b.checked=all.checked})});
    $('shSave').addEventListener('click',async function(){
      var regions=Array.prototype.filter.call(boxes,function(b){return b.checked}).map(function(b){return b.value});
      var cost=$('shCost').value===''?null:Number($('shCost').value),free=$('shFree').value===''?null:Number($('shFree').value),msg=$('shMsg');
      if(!regions.length){msg.textContent='Elige al menos una región.';return}
      if(cost==null||cost<0){msg.textContent='Escribe el costo de despacho (0 si es gratis).';return}
      var res=await client().rpc('save_my_shipping_settings',{p_regions:regions,p_cost:cost,p_free_over:free,p_days:$('shDays').value.trim()||null});
      msg.textContent=res.error?errMsg(res.error,'No pudimos guardar tu despacho.'):res.data;
    });
  }
  window.pmRenderShippingSettings=renderShippingSettings;
  if(typeof renderSeller==='function'){
    var baseRenderSeller=renderSeller;
    renderSeller=function(){var out=baseRenderSeller.apply(this,arguments);try{renderShippingSettings()}catch(e){console.error(e)}return out};
  }

  // ---- Enlaces «Seguir mi pedido» ------------------------------------
  function addTrackLinks(){
    var help=document.querySelector('.top .helpLink');
    if(help&&!$('pmTrackTop')){var b=document.createElement('button');b.type='button';b.id='pmTrackTop';b.className='helpLink pmTrackLink';b.textContent='Seguir mi pedido';b.addEventListener('click',openTrack);help.parentNode.insertBefore(b,help)}
    var fh=document.querySelector('.pm-footer .footerHelpButton');
    if(fh&&!$('pmTrackFoot')){var f=document.createElement('button');f.type='button';f.id='pmTrackFoot';f.className='footerHelpButton';f.textContent='Seguir mi pedido';f.addEventListener('click',openTrack);fh.parentNode.insertBefore(f,fh.nextSibling)}
    var note=document.querySelector('#cartModal .notice');
    if(note)note.textContent='Puedes comprar con o sin cuenta. En el siguiente paso indicas tu RUT y dirección, y ves el despacho de cada vendedor.';
  }
  if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',addTrackLinks);else addTrackLinks();

  // ---- Estilos ---------------------------------------------------------
  var css=document.createElement('style');css.textContent=
    '.pmBox{width:min(640px,100%)!important;max-height:92vh;overflow:auto}.pmBox h2{margin-top:0}'+
    '.pmBox form{display:flex;flex-direction:column;gap:12px}.pmBox label{display:flex;flex-direction:column;gap:6px;font-size:13px;font-weight:600}'+
    '.pmBox input,.pmBox select{min-height:44px;border:1px solid #CBD5E1;border-radius:10px;padding:8px 12px;font:inherit;background:#fff}'+
    '.pmGrid2{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:12px}@media(max-width:560px){.pmGrid2{grid-template-columns:1fr}}'+
    '.pmHint{color:#475569;font-size:13px;margin:0}.pmFieldMsg{color:#B91C1C;font-size:13px;margin:0;min-height:1em}.pmBad{color:#B91C1C;font-weight:600}'+
    '.pmLink{background:none;border:0;padding:0;color:#0F766E;text-decoration:underline;font:inherit;cursor:pointer}'+
    '.pmQuoteTable{width:100%;border-collapse:collapse;font-size:14px}.pmQuoteTable th,.pmQuoteTable td{text-align:left;padding:8px 6px;border-bottom:1px solid #E2E8F0;vertical-align:top}.pmQuoteTable small{display:block;color:#475569}'+
    '.pmTotals{display:flex;gap:16px;flex-wrap:wrap;justify-content:flex-end;margin-top:8px;font-size:14px}.pmGrand{font-size:16px}.pmGrand b{color:#0F766E}'+
    '.pmDone p{margin:0 0 10px}.pmDoneCode{font-size:18px}.pmShip{font-size:14px}'+
    '.pmShipForm{display:flex;gap:8px;flex-wrap:wrap;margin-top:8px}.pmShipForm input{min-height:40px;border:1px solid #CBD5E1;border-radius:10px;padding:6px 10px;flex:1 1 160px}.pmShipForm .green{width:auto!important}'+
    '.pmShipping{border:1px solid #E2E8F0;border-radius:14px;padding:16px;margin:16px 0;background:#fff;display:flex;flex-direction:column;gap:12px}.pmShipping h3{margin:0}'+
    '.pmShipping label{display:flex;flex-direction:column;gap:6px;font-size:13px;font-weight:600}.pmShipping input[type=number],.pmShipping input:not([type]){min-height:42px;border:1px solid #CBD5E1;border-radius:10px;padding:6px 10px}'+
    '.pmRegions{border:1px solid #E2E8F0;border-radius:10px;display:grid;grid-template-columns:repeat(auto-fill,minmax(170px,1fr));gap:6px 12px;padding:12px}.pmRegions label{flex-direction:row;align-items:center;font-weight:500}.pmRegions .pmAll{grid-column:1/-1;font-weight:700}'+
    '.top .pmTrackLink{margin-right:8px}'+
    '.pmRxBox{border:1px solid #c7d2fe;background:#eef2ff;border-radius:12px;padding:12px;display:flex;flex-direction:column;gap:8px}.pmRxBox p{margin:0;font-size:14px}.pmRxBox input[type=file]{min-height:0;padding:8px;background:#fff}'+
    '.pmRxLine{border-top:1px dashed #CBD5E1;margin-top:8px;padding-top:6px}.pmRxLine p{margin:4px 0}.pmRxActs{display:flex;gap:8px;flex-wrap:wrap;margin:6px 0}.pmRxActs .green{width:auto!important}'+
    '.pmRxSt{display:inline-block;border-radius:999px;padding:2px 9px;font-size:12px;font-weight:700}.pmRxSt.ok{background:#e7f2e9;color:#1d5a3a}.pmRxSt.warn{background:#fff2d8;color:#80551b}.pmRxSt.bad{background:#fde8e8;color:#8a1f1f}'+
    '.pmRxResend{display:flex;flex-direction:column;gap:6px;margin-top:6px}.pmRxResend input{min-height:0}';
  document.head.appendChild(css);
})();
