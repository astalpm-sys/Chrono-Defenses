/* Paw Mart · Reclamos (el vendedor responde primero y Paw Mart decide si no
   hay acuerdo), boleta o factura de cada vendedor y eliminación de cuenta.
   No hay contacto directo entre comprador y vendedor: todo pasa por Paw Mart.
   Se carga después de market.js, checkout.js y verification.js. */
(function(){
  'use strict';
  function $(id){return document.getElementById(id)}
  function esc(v){return String(v==null?'':v).replace(/[&<>"']/g,function(c){return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]})}
  function errMsg(e,f){return typeof friendlyError==='function'?friendlyError(e,f):(e&&e.message)||f}
  function client(){return typeof sb!=='undefined'&&sb?sb:null}
  function sess(){return typeof getSession==='function'?getSession():null}
  function fdate(v){return v?new Date(v).toLocaleDateString('es-CL'):''}
  function openFile(bucket,path){if(window.pmOpenPrivateFile)window.pmOpenPrivateFile(bucket,path)}
  var PHOTO_BUCKET='claim-photos',INV_BUCKET='invoices',MAX=5*1024*1024;
  var IMG={'image/jpeg':'jpg','image/png':'png','image/webp':'webp'},DOC={'application/pdf':'pdf','image/jpeg':'jpg','image/png':'png','image/webp':'webp'};
  var CLAIMABLE=['Pagado','En preparación','Despachado','Entregado'];
  var REASONS=[['damaged','Producto dañado o defectuoso'],['wrong','Producto distinto al pedido'],['missing','No llegó o falta un producto'],['other','Otro problema']];
  var REQUESTS=[['replacement','Cambio del producto'],['refund','Devolución del dinero'],['other','Otra solución']];

  async function upload(bucket,files,types,prefix){
    var s=sess(),c=client(),paths=[];
    try{for(var i=0;i<files.length;i++){
      var path=s.id+'/'+prefix+'-'+Date.now()+'-'+i+'.'+types[files[i].type];
      var r=await c.storage.from(bucket).upload(path,files[i],{contentType:files[i].type,upsert:false});
      if(r.error)throw r.error;paths.push(path)}}
    catch(e){if(paths.length)c.storage.from(bucket).remove(paths).catch(function(){});throw e}
    return paths;
  }
  function removeFiles(bucket,paths){paths=(paths||[]).filter(Boolean);if(paths.length&&client())client().storage.from(bucket).remove(paths).catch(function(){})}
  function filesError(files,types,max,label){
    if(files.length>max)return 'Puedes subir hasta '+max+' archivo'+(max>1?'s':'')+'.';
    for(var i=0;i<files.length;i++){if(!types[files[i].type])return label;if(files[i].size>MAX)return 'Cada archivo puede pesar hasta 5 MB.'}
    return null;
  }
  function stClass(c){return c.status==='resolved'||c.status==='decided_buyer'?'ok':c.status==='decided_seller'||c.status==='withdrawn'?'bad':'warn'}
  function badge(c){return '<span class="pmRxSt '+stClass(c)+'">'+esc(c.status_label)+'</span>'}
  function articleFor(root,code){
    var found=null;root.querySelectorAll('.profileCase').forEach(function(a){var b=a.querySelector('.profileCaseTop b');if(b&&b.textContent.trim()===code)found=a});return found;
  }
  function photoButtons(list){return (list||[]).map(function(p,i){return '<button type="button" class="pmLink" data-cphoto="'+esc(p)+'">Foto '+(i+1)+'</button>'}).join(' · ')}

  // Historial de un reclamo, igual para comprador y vendedor.
  function claimHistory(c,who){
    return '<p><b>Reclamo '+esc(c.code)+(who==='buyer'?' a '+esc(c.seller):'')+':</b> '+badge(c)+'</p>'+
      '<p><small>'+esc(c.reason_label)+' · pide: '+esc(c.requested_label)+' · '+fdate(c.created_at)+'</small></p>'+
      '<p class="pmClaimText">'+esc(c.description)+'</p>'+
      ((c.photos||[]).length?'<p><small>'+photoButtons(c.photos)+'</small></p>':'')+
      (c.seller_response?'<p><b>Respuesta '+(who==='buyer'?'del vendedor':'de tu tienda')+':</b> '+esc(c.seller_response)+'</p>':'')+
      (c.buyer_escalation?'<p><b>'+(who==='buyer'?'Pediste':'El comprador pidió')+' que Paw Mart decida:</b> '+esc(c.buyer_escalation)+'</p>':'')+
      (c.admin_decision?'<p><b>Decisión de Paw Mart:</b> '+esc(c.admin_decision)+'</p>':'');
  }
  function buyerActions(c){
    if(!c.active)return '';
    var a='';
    if(c.status==='seller_accepted')a+='<button type="button" class="green" data-cact="accept">Aceptar la solución</button>';
    if(c.status==='seller_accepted'||c.status==='seller_rejected'||(c.status==='open'&&c.days_open>=3))a+='<button type="button" class="navbtn" data-cact="escalate">Pedir que Paw Mart decida</button>';
    a+='<button type="button" class="navbtn" data-cact="withdraw">Retirar reclamo</button>';
    return '<div class="pmRxActs" data-claim="'+esc(c.code)+'">'+a+'</div>'+
      (c.status==='open'?'<p class="pmHint">'+(c.days_open>=3?'El vendedor aún no responde. Puedes pedir que Paw Mart decida.':'El vendedor tiene 3 días para responder. Te avisaremos por aquí.')+'</p>':'')+
      (c.status==='escalated'?'<p class="pmHint">El equipo de Paw Mart está revisando tu reclamo.</p>':'');
  }
  function invoiceLine(v,canOpen){
    return '<p><b>'+esc(v.doc_label)+' N° '+esc(v.doc_number)+'</b> <small>('+esc(v.seller)+')</small>'+
      (canOpen&&v.file?' <button type="button" class="pmLink" data-inv="'+esc(v.file)+'">Ver documento</button>':'')+'</p>';
  }
  function bindFiles(root){
    root.querySelectorAll('[data-cphoto]').forEach(function(b){if(b._pm)return;b._pm=1;b.addEventListener('click',function(){openFile(PHOTO_BUCKET,b.getAttribute('data-cphoto'))})});
    root.querySelectorAll('[data-inv]').forEach(function(b){if(b._pm)return;b._pm=1;b.addEventListener('click',function(){openFile(INV_BUCKET,b.getAttribute('data-inv'))})});
  }
  function bindBuyerActions(root,email,after){
    root.querySelectorAll('[data-cact]').forEach(function(b){b.addEventListener('click',async function(){
      var box=b.closest('[data-claim]'),code=box.getAttribute('data-claim'),act=b.getAttribute('data-cact'),text=null;
      var msg=box.parentNode.querySelector('.pmClaimMsg');
      if(act==='escalate'){text=prompt('¿Por qué no estás de acuerdo? Paw Mart revisará tu reclamo y la respuesta del vendedor.','');if(text===null)return;text=text.trim();if(text.length<5){msg.textContent='Cuéntanos por qué no estás de acuerdo.';return}}
      else if(act==='accept'&&!confirm('¿Aceptas la solución del vendedor? El reclamo quedará resuelto.'))return;
      else if(act==='withdraw'&&!confirm('¿Retirar este reclamo? Quedará cerrado.'))return;
      b.disabled=true;
      var r=await client().rpc('buyer_claim_action',{p_claim_code:code,p_action:act,p_text:text,p_email:email||null});
      if(r.error){b.disabled=false;msg.textContent=errMsg(r.error,'No pudimos actualizar el reclamo.');return}
      after();
    })});
  }

  // ---- Formulario de reclamo -------------------------------------------
  function modal(id,title){
    var m=$(id);if(m){m.querySelector('h2').textContent=title;return m}
    m=document.createElement('div');m.className='modal';m.id=id;m.setAttribute('role','dialog');m.setAttribute('aria-modal','true');
    m.innerHTML='<div class="box pmBox"><button class="close" type="button" aria-label="Cerrar">×</button><h2>'+esc(title)+'</h2><div class="pmBody"></div></div>';
    m.querySelector('.close').addEventListener('click',function(){m.classList.remove('show')});
    m.addEventListener('click',function(e){if(e.target===m)m.classList.remove('show')});
    document.body.appendChild(m);return m;
  }
  function openClaimForm(order,opts,done){
    opts=opts||{};
    var m=modal('pmClaimModal','Reclamo por el pedido '+order.code),body=m.querySelector('.pmBody');
    var sellers=[];(order.shipments||[]).forEach(function(s){if(s.seller&&sellers.indexOf(s.seller)<0)sellers.push(s.seller)});
    body.innerHTML='<form id="pmClaimForm">'+
      '<p class="pmHint">Tu reclamo llega al vendedor a través de Paw Mart. El vendedor responde primero; si no llegan a acuerdo, el equipo de Paw Mart decide. Tienes derecho a cambio, reparación o devolución del dinero si el producto llegó dañado o no es el que compraste.</p>'+
      (sellers.length>1?'<label>Vendedor de los productos con problemas<select id="clSeller" required><option value="">Elige el vendedor</option>'+sellers.map(function(s){return '<option>'+esc(s)+'</option>'}).join('')+'</select></label>':'')+
      '<label>¿Qué pasó?<select id="clReason" required><option value="">Elige el motivo</option>'+REASONS.map(function(x){return '<option value="'+x[0]+'">'+x[1]+'</option>'}).join('')+'</select></label>'+
      '<label>¿Qué solución pides?<select id="clReq" required><option value="">Elige una opción</option>'+REQUESTS.map(function(x){return '<option value="'+x[0]+'">'+x[1]+'</option>'}).join('')+'</select></label>'+
      '<label>Cuéntanos el detalle<textarea id="clDesc" rows="4" maxlength="1500" required placeholder="Ej.: el saco llegó roto y el alimento estaba húmedo."></textarea></label>'+
      (opts.guest?'<p class="pmHint">Como compraste sin cuenta, no puedes adjuntar fotos aquí. Si las tienes, envíalas desde el Centro de ayuda con el código del reclamo.</p>':
        '<label>Fotos (opcional, hasta 3, JPG, PNG o WebP)<input id="clPhotos" type="file" multiple accept="image/jpeg,image/png,image/webp"></label>')+
      '<button class="green" type="submit">Enviar reclamo</button><p class="pmFieldMsg" id="clMsg" aria-live="polite"></p></form>';
    m.classList.add('show');
    $('pmClaimForm').addEventListener('submit',async function(e){
      e.preventDefault();var msg=$('clMsg'),btn=this.querySelector('button[type=submit]');
      var desc=$('clDesc').value.trim();if(desc.length<10){msg.textContent='Cuéntanos qué pasó (al menos 10 caracteres).';return}
      var files=$('clPhotos')?Array.prototype.slice.call($('clPhotos').files):[];
      var bad=filesError(files,IMG,3,'Las fotos deben ser JPG, PNG o WebP.');if(bad){msg.textContent=bad;return}
      btn.disabled=true;var paths=[];
      if(files.length){msg.textContent='Subiendo fotos…';try{paths=await upload(PHOTO_BUCKET,files,IMG,'reclamo')}catch(err){btn.disabled=false;msg.textContent=errMsg(err,'No pudimos subir las fotos.');return}}
      msg.textContent='Enviando…';
      var data={reason:$('clReason').value,requested:$('clReq').value,description:desc,photo_paths:paths};
      if($('clSeller'))data.seller=$('clSeller').value;else if(sellers.length===1)data.seller=sellers[0];
      if(opts.email)data.email=opts.email;
      var r=await client().rpc('create_claim',{p_order_code:order.code,p_data:data});
      if(r.error){removeFiles(PHOTO_BUCKET,paths);btn.disabled=false;msg.textContent=errMsg(r.error,'No pudimos enviar el reclamo.');return}
      body.innerHTML='<div class="pmDone"><p class="pmDoneCode">Reclamo <b>'+esc(r.data.code)+'</b> enviado.</p><p>'+esc(r.data.seller)+' tiene 3 días para responder. Verás la respuesta en '+(opts.guest?'«Seguir mi pedido», con el código del pedido y tu correo.':'«Mis pedidos».')+'</p></div>';
      if(done)done();
    });
  }

  // ---- Comprador: Mis pedidos -----------------------------------------
  var baseOrders=window.showMyOrders;
  window.showMyOrders=async function(){
    var out=await baseOrders.apply(this,arguments);
    try{await decorateOrders()}catch(e){console.error(e)}
    return out;
  };
  async function decorateOrders(){
    var root=$('ordersContent'),c=client();if(!root||!c||!sess()||!root.querySelector('.profileCase'))return;
    var all=await Promise.all([c.rpc('list_my_orders'),c.rpc('list_my_claims'),c.rpc('list_my_order_invoices')]);
    var orders=all[0].data||[],claims=all[1].error?[]:(all[1].data||[]),inv=all[2].error?[]:(all[2].data||[]);
    orders.forEach(function(o){
      var art=articleFor(root,o.code);if(!art||art.querySelector('.pmClaimLine'))return;
      var mine=claims.filter(function(x){return x.order_code===o.code}),docs=inv.filter(function(x){return x.code===o.code});
      var canClaim=CLAIMABLE.indexOf(o.status)>=0;
      var box=document.createElement('div');box.className='pmClaimLine';
      box.innerHTML=(docs.length?'<div class="pmInvList">'+docs.map(function(v){return invoiceLine(v,true)}).join('')+'</div>':
          (canClaim?'<p class="pmHint">Cada vendedor sube aquí su boleta o factura.</p>':''))+
        mine.map(function(x){return '<div class="pmClaimItem">'+claimHistory(x,'buyer')+buyerActions(x)+'</div>'}).join('')+
        (canClaim?'<button type="button" class="pmLink pmClaimOpen">¿Tuviste un problema con este pedido? Hacer un reclamo</button>':'')+
        '<p class="pmFieldMsg pmClaimMsg" aria-live="polite"></p>';
      art.appendChild(box);
      var open=box.querySelector('.pmClaimOpen');if(open)open.addEventListener('click',function(){openClaimForm(o,{},function(){window.showMyOrders()})});
    });
    bindFiles(root);bindBuyerActions(root,null,function(){window.showMyOrders()});
  }

  // ---- Invitado: Seguir mi pedido ---------------------------------------
  var baseTrack=window.openTrackOrder;
  if(typeof baseTrack==='function'){
    window.openTrackOrder=function(){
      var out=baseTrack.apply(this,arguments),res=$('trOut');
      if(res&&!res._pmObs){res._pmObs=new MutationObserver(function(){if(res.querySelector('.profileCase')&&!res.querySelector('.pmClaimLine'))decorateTrack()});res._pmObs.observe(res,{childList:true})}
      return out;
    };
    // Los enlaces de la cabecera llaman a la función original: se reemplazan.
    var swap=function(){['pmTrackTop','pmTrackFoot'].forEach(function(id){var b=$(id);if(b&&!b._pm){b._pm=1;var n=b.cloneNode(true);n._pm=1;n.addEventListener('click',window.openTrackOrder);b.parentNode.replaceChild(n,b)}})};
    if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',swap);else swap();
  }
  async function decorateTrack(){
    var res=$('trOut'),code=$('trCode')?$('trCode').value.trim():'',email=$('trEmail')?$('trEmail').value.trim():'';
    if(!res||!code||!email||!client())return;
    var mark=document.createElement('div');mark.className='pmClaimLine';var art=res.querySelector('.profileCase');if(!art)return;art.appendChild(mark);
    var r=await client().rpc('track_order',{p_code:code,p_email:email});if(r.error){mark.remove();return}
    var o=r.data,s=sess();
    if(!o.guest){mark.innerHTML='<p class="pmHint">Este pedido es de una cuenta registrada: los reclamos y la boleta están en «Mis pedidos» de esa cuenta.</p>';return}
    var canClaim=CLAIMABLE.indexOf(o.status)>=0;
    mark.innerHTML=((o.invoices||[]).length?'<div class="pmInvList">'+o.invoices.map(function(v){return invoiceLine(v,false)}).join('')+
        '<p class="pmHint">Para recibir una copia del documento, escríbenos desde el Centro de ayuda con el código del pedido.</p></div>':'')+
      (o.claims||[]).map(function(x){return '<div class="pmClaimItem">'+claimHistory(x,'buyer')+buyerActions(x)+'</div>'}).join('')+
      (canClaim?'<button type="button" class="pmLink pmClaimOpen">¿Tuviste un problema con este pedido? Hacer un reclamo</button>':'')+
      '<p class="pmFieldMsg pmClaimMsg" aria-live="polite"></p>';
    var refresh=function(){var f=$('pmTrackForm');if(f)f.dispatchEvent(new Event('submit',{cancelable:true}))};
    var open=mark.querySelector('.pmClaimOpen');
    if(open)open.addEventListener('click',function(){$('pmTrack').classList.remove('show');openClaimForm(o,{guest:!s,email:email},null)});
    bindBuyerActions(mark,email,refresh);
  }

  // ---- Vendedor: Mis ventas -------------------------------------------
  var baseSales=window.showMySales;
  window.showMySales=async function(){
    var out=await baseSales.apply(this,arguments);
    try{await decorateSales()}catch(e){console.error(e)}
    return out;
  };
  async function decorateSales(){
    var root=$('salesContent'),c=client();if(!root||!c||!sess()||!root.querySelector('.profileCase'))return;
    var all=await Promise.all([c.rpc('list_my_sales'),c.rpc('list_my_sale_claims'),c.rpc('list_my_sale_invoices')]);
    var rows=all[0].data||[],claims=all[1].error?[]:(all[1].data||[]),inv=all[2].error?[]:(all[2].data||[]);
    rows.forEach(function(o){
      var art=articleFor(root,o.code);if(!art||art.querySelector('.pmClaimLine'))return;
      var doc=inv.find(function(v){return v.code===o.code}),mine=claims.filter(function(x){return x.order_code===o.code});
      var paid=['paid','processing','dispatched','delivered'].indexOf(o.status)>=0;
      var box=document.createElement('div');box.className='pmClaimLine';
      var invHtml='';
      if(paid){
        invHtml='<div class="pmInvBox" data-code="'+esc(o.code)+'">'+(doc?invoiceLine(doc,true):'<p><b>Boleta o factura:</b> <span class="pmRxSt warn">Pendiente</span></p>')+
          '<details'+(doc?'':' open')+'><summary>'+(doc?'Reemplazar documento':'Subir boleta o factura')+'</summary><div class="pmShipForm">'+
          '<select data-f="type"><option value="boleta"'+(doc&&doc.doc_type==='factura'?'':' selected')+'>Boleta</option><option value="factura"'+(doc&&doc.doc_type==='factura'?' selected':'')+'>Factura</option></select>'+
          '<input data-f="number" maxlength="40" placeholder="Número del documento" value="'+esc(doc?doc.doc_number:'')+'">'+
          '<input data-f="file" type="file" accept="application/pdf,image/jpeg,image/png,image/webp">'+
          '<button type="button" class="green" data-inv-save>Guardar documento</button></div><p class="pmHint">PDF o foto, hasta 5 MB. El comprador lo verá en «Mis pedidos».</p></details></div>';
      }
      box.innerHTML=invHtml+mine.map(function(x){
        return '<div class="pmClaimItem" data-claim="'+esc(x.code)+'">'+claimHistory(x,'seller')+
          (x.status==='open'?'<div class="pmClaimReply"><textarea rows="3" maxlength="1500" placeholder="Si lo aceptas, explica la solución (cambio, devolución u otra). Si no, explica por qué."></textarea>'+
            '<div class="pmRxActs"><button type="button" class="green" data-sdec="accept">Aceptar y ofrecer solución</button><button type="button" class="navbtn" data-sdec="reject">No aceptar</button></div>'+
            '<p class="pmHint">Tienes 3 días para responder. Si el comprador no queda conforme, Paw Mart decide.</p></div>':'')+'</div>'}).join('')+
        '<p class="pmFieldMsg pmClaimMsg" aria-live="polite"></p>';
      art.appendChild(box);
    });
    bindFiles(root);
    root.querySelectorAll('[data-inv-save]').forEach(function(b){b.addEventListener('click',async function(){
      var f=b.closest('.pmInvBox'),msg=f.closest('.pmClaimLine').querySelector('.pmClaimMsg');
      var num=f.querySelector('[data-f=number]').value.trim(),file=f.querySelector('[data-f=file]').files[0];
      if(!num){msg.textContent='Escribe el número del documento.';return}
      if(!file){msg.textContent='Elige el archivo de la boleta o factura.';return}
      var bad=filesError([file],DOC,1,'El documento debe ser PDF, JPG, PNG o WebP.');if(bad){msg.textContent=bad;return}
      b.disabled=true;msg.textContent='Subiendo documento…';var paths=[];
      try{paths=await upload(INV_BUCKET,[file],DOC,'documento')}catch(err){b.disabled=false;msg.textContent=errMsg(err,'No pudimos subir el documento.');return}
      var r=await client().rpc('seller_save_invoice',{p_order_code:f.getAttribute('data-code'),p_doc_type:f.querySelector('[data-f=type]').value,p_doc_number:num,p_paths:paths});
      if(r.error){removeFiles(INV_BUCKET,paths);b.disabled=false;msg.textContent=errMsg(r.error,'No pudimos guardar el documento.');return}
      if(r.data&&r.data.replaced_file)removeFiles(INV_BUCKET,[r.data.replaced_file]);
      window.showMySales();
    })});
    root.querySelectorAll('[data-sdec]').forEach(function(b){b.addEventListener('click',async function(){
      var item=b.closest('.pmClaimItem'),msg=item.closest('.pmClaimLine').querySelector('.pmClaimMsg'),dec=b.getAttribute('data-sdec');
      var text=item.querySelector('textarea').value.trim();
      if(text.length<5){msg.textContent=dec==='accept'?'Explica la solución que ofreces.':'Explica por qué no aceptas el reclamo.';return}
      if(!confirm(dec==='accept'?'¿Enviar tu solución al comprador?':'¿Enviar tu respuesta? Si el comprador no queda conforme, Paw Mart decidirá.'))return;
      b.disabled=true;
      var r=await client().rpc('seller_respond_claim',{p_claim_code:item.getAttribute('data-claim'),p_decision:dec,p_text:text});
      if(r.error){b.disabled=false;msg.textContent=errMsg(r.error,'No pudimos enviar tu respuesta.');return}
      window.showMySales();
    })});
  }

  // ---- Vendedor: advertencias de Paw Mart -----------------------------
  async function renderWarnings(){
    var panel=$('sellerPanel'),c=client(),s=sess();if(!panel||panel.style.display==='none'||!c||!s||s.role!=='seller')return;
    var r=await c.rpc('list_my_warnings');if(r.error||!r.data)return;
    var w=r.data,list=w.warnings||[],box=$('pmWarnings');
    if(!list.length&&w.seller_status==='active'){if(box)box.remove();return}
    if(!box){box=document.createElement('section');box.id='pmWarnings';box.className='pmWarnBox';var h=panel.querySelector('h2');if(h)h.parentNode.insertBefore(box,h.nextSibling);else panel.insertBefore(box,panel.firstChild)}
    box.innerHTML=(w.seller_status==='suspended'?'<p><b>Tu tienda está suspendida.</b> Tus productos no se muestran y no puedes vender. Escríbenos desde el Centro de ayuda si tienes dudas.</p>':'')+
      (list.length?'<p><b>Advertencias de Paw Mart ('+list.length+')</b></p>'+list.map(function(x){return '<p><small>'+fdate(x.created_at)+'</small> · '+esc(x.reason)+'</p>'}).join('')+
        '<p class="pmHint">Paw Mart puede suspender la tienda si se repiten los problemas.</p>':'');
  }
  if(typeof renderSeller==='function'){
    var baseRenderSeller=renderSeller;
    renderSeller=function(){var out=baseRenderSeller.apply(this,arguments);renderWarnings().catch(function(e){console.error(e)});return out};
  }

  // ---- Mis datos: eliminar mi cuenta ----------------------------------
  if(typeof showProfileData==='function'){
    var baseProfile=showProfileData;
    showProfileData=async function(){
      var out=await baseProfile.apply(this,arguments);
      try{addDeleteAccount()}catch(e){console.error(e)}
      return out;
    };
  }
  function addDeleteAccount(){
    var host=$('profileDataContent');if(!host||!sess()||$('pmDeleteAccount'))return;
    var box=document.createElement('div');box.id='pmDeleteAccount';box.className='pmDeleteBox';
    box.innerHTML='<h3>Eliminar mi cuenta</h3><p class="pmHint">Se borran tus datos de acceso y tu perfil. Tus pedidos se conservan sin tu nombre, RUT, correo, teléfono ni dirección, porque los vendedores los necesitan para sus boletas y facturas. Esto no se puede deshacer.</p>'+
      '<button type="button" class="navbtn" id="pmDelStart">Quiero eliminar mi cuenta</button><div id="pmDelBody"></div>';
    host.appendChild(box);
    $('pmDelStart').addEventListener('click',async function(){
      var b=this,body=$('pmDelBody');b.disabled=true;body.innerHTML='<p class="pmHint">Revisando tu cuenta…</p>';
      var r=await client().rpc('get_my_account_deletion_check');b.disabled=false;
      if(r.error){body.innerHTML='<p class="pmFieldMsg">'+esc(errMsg(r.error,'No pudimos revisar tu cuenta.'))+'</p>';return}
      var d=r.data||{},bl=d.blockers||[];
      if(bl.length){body.innerHTML='<p><b>Aún no puedes eliminar tu cuenta:</b></p>'+bl.map(function(x){return '<p>· '+esc(x)+'</p>'}).join('');return}
      body.innerHTML=(d.is_seller?'<p class="pmHint">Tu tienda se cerrará y tus productos dejarán de mostrarse. Los datos tributarios de tus ventas se conservan por obligación legal.</p>':'')+
        '<label>Escribe ELIMINAR para confirmar<input id="pmDelWord" autocomplete="off" maxlength="20"></label>'+
        '<button type="button" class="green pmDanger" id="pmDelGo">Eliminar mi cuenta</button><p class="pmFieldMsg" id="pmDelMsg" aria-live="polite"></p>';
      $('pmDelGo').addEventListener('click',async function(){
        var msg=$('pmDelMsg'),word=$('pmDelWord').value.trim();
        if(word.toUpperCase()!=='ELIMINAR'){msg.textContent='Escribe ELIMINAR para confirmar.';return}
        if(!confirm('¿Eliminar tu cuenta de Paw Mart? No se puede deshacer.'))return;
        this.disabled=true;msg.textContent='Eliminando…';
        var res=await client().rpc('delete_my_account',{p_confirm:word});
        if(res.error){this.disabled=false;msg.textContent=errMsg(res.error,'No pudimos eliminar tu cuenta.');return}
        try{await client().auth.signOut({scope:'local'})}catch(e){}
        try{if(typeof logout==='function')await logout()}catch(e){}
        alert('Tu cuenta fue eliminada. Gracias por haber sido parte de Paw Mart.');
      });
    });
  }

  // ---- Estilos ---------------------------------------------------------
  var css=document.createElement('style');css.textContent=
    '.pmClaimLine{border-top:1px dashed #CBD5E1;margin-top:8px;padding-top:6px;display:flex;flex-direction:column;gap:6px}.pmClaimLine p{margin:2px 0}'+
    '.pmClaimItem{border:1px solid #fde68a;background:#fffbeb;border-radius:10px;padding:10px}.pmClaimText{white-space:pre-wrap}'+
    '.pmClaimReply textarea,.pmBox textarea{width:100%;border:1px solid #CBD5E1;border-radius:10px;padding:8px 12px;font:inherit;box-sizing:border-box}'+
    '.pmClaimOpen{align-self:flex-start;margin-top:4px}.pmInvBox summary{cursor:pointer;color:#0F766E;font-size:14px}.pmInvBox select{min-height:40px;border:1px solid #CBD5E1;border-radius:10px;padding:6px 10px}'+
    '.pmWarnBox{border:1px solid #fecaca;background:#fef2f2;border-radius:12px;padding:12px;margin:12px 0}.pmWarnBox p{margin:4px 0}'+
    '.pmDeleteBox{border:1px solid #fecaca;border-radius:12px;padding:14px;margin-top:18px;display:flex;flex-direction:column;gap:8px}.pmDeleteBox h3{margin:0}'+
    '.pmDeleteBox label{display:flex;flex-direction:column;gap:6px;font-size:13px;font-weight:600}.pmDeleteBox input{min-height:42px;border:1px solid #CBD5E1;border-radius:10px;padding:6px 10px;max-width:260px}'+
    '.pmDeleteBox .navbtn,.pmDeleteBox .green{align-self:flex-start;width:auto!important}.pmDanger{background:#B91C1C!important}';
  document.head.appendChild(css);
})();
