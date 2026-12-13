/* Paw Mart admin: «Recetas» (validación por el equipo veterinario),
   «Gestión de vendedores» (verificación con RUT y documentos) y la marca
   «requiere receta» en la revisión de productos. Los archivos son privados:
   se abren con enlaces temporales de 5 minutos. */
(function(){
  'use strict';
  titles.prescriptions='Recetas';
  descriptions.prescriptions='Valida las recetas médicas veterinarias de los pedidos antes del envío. El vendedor también puede validarlas.';
  descriptions.sellers='Revisa la verificación de cada vendedor: tipo, RUT, documentos y autorización sanitaria.';
  var RX=null,RX_FILTER='pending',RX_MSG='',SELLERS=null,SELL_MSG='';
  function e(v){return esc(v)}
  function badge(st,label){var c=st==='approved'?'#e7f2e9;color:#1d5a3a':st==='rejected'?'#fde8e8;color:#8a1f1f':'#fff2d8;color:#80551b';return '<span style="display:inline-block;border-radius:999px;padding:2px 10px;font-size:12px;font-weight:700;background:'+c+'">'+e(label)+'</span>'}
  function fileBtn(bucket,path,label){return path?'<button class="btnGhost" data-act="pmfile" data-bucket="'+e(bucket)+'" data-path="'+e(path)+'">'+e(label)+'</button>':''}

  var nav=document.querySelector('.navBtn[data-page="orders"]');
  if(nav&&!document.querySelector('.navBtn[data-page="prescriptions"]')){
    var b=document.createElement('button');b.className='navBtn';b.dataset.page='prescriptions';
    b.innerHTML='<span class="ico">℞</span><span class="navText">Recetas</span>';
    nav.insertAdjacentElement('afterend',b);
    b.addEventListener('click',function(){RX=null;render('prescriptions')});
  }

  var baseRender=render,LOADING={};
  render=function(key){
    if(key!=='prescriptions'&&key!=='sellers')return baseRender(key);
    if(key==='sellers'&&!SELLERS&&!LOADING.s&&SB&&ADMIN)setTimeout(loadSellers,0);
    if(key==='prescriptions'&&!RX&&!LOADING.r&&SB&&ADMIN)setTimeout(loadRx,0);
    document.getElementById('crumbName').textContent=titles[key];CURRENT=key;
    document.getElementById('pageContent').innerHTML=pageHead(key)+(key==='prescriptions'?rxPage():sellersPage());
    document.querySelectorAll('.navBtn[data-page]').forEach(function(x){x.classList.toggle('active',x.dataset.page===key)});
  };

  /* ---------- Recetas ---------- */
  function rxCard(r){
    var can=r.status!=='approved'&&['shipped','delivered'].indexOf(r.shipment_status)<0&&['cancelled','refunded'].indexOf(r.order_status)<0;
    return '<div class="reqCard"><h3>Pedido '+e(r.code)+' '+badge(r.status,r.status_label)+'</h3>'+
      '<div class="reqMeta">Receta subida el '+fdate(r.uploaded_at)+(r.reviewed_at?' · revisada el '+fdate(r.reviewed_at)+' por '+(r.reviewer_role==='equipo'?'el equipo de Paw Mart':'el vendedor'):'')+'</div>'+
      '<div class="reqGrid"><div><b>Vendedor:</b> '+e(r.seller||'—')+'</div><div><b>Pedido:</b> '+e(r.order_status_label||'—')+'</div>'+
      '<div><b>Comprador:</b> '+e(r.buyer_name||'—')+'</div><div><b>Contacto:</b> '+e(r.buyer_email||'—')+(r.buyer_phone?' · '+e(r.buyer_phone):'')+'</div>'+
      '<div style="grid-column:1/-1"><b>Productos con receta:</b> '+e((r.items||[]).map(function(i){return i.quantity+' × '+i.product_name}).join(', ')||'—')+'</div>'+
      (r.notes?'<div style="grid-column:1/-1"><b>Comentario:</b> '+e(r.notes)+'</div>':'')+'</div>'+
      '<div class="reqActions">'+(r.files||[]).map(function(f,i){return fileBtn('prescriptions',f,'Ver receta'+((r.files||[]).length>1?' '+(i+1):''))}).join('')+
      (can?'<button class="btnOk" data-act="pmrx" data-id="'+e(r.id)+'" data-dec="approved" data-name="'+e(r.code)+'">Aprobar receta</button>':'')+
      (can&&r.status==='pending'?'<button class="btnNo" data-act="pmrx" data-id="'+e(r.id)+'" data-dec="rejected" data-name="'+e(r.code)+'">Rechazar</button>':'')+'</div></div>';
  }
  function rxPage(){
    var f=[['pending','Por validar'],['rejected','Rechazadas'],['approved','Aprobadas'],['','Todas']];
    var filt='<div class="reqActions" style="justify-content:flex-start">'+f.map(function(x){return '<button class="'+(RX_FILTER===x[0]?'btnOk':'btnGhost')+'" data-act="pmrxfilter" data-st="'+x[0]+'">'+x[1]+'</button>'}).join('')+'</div>';
    var msg=RX_MSG?'<div class="notice"><span>ⓘ</span><div>'+e(RX_MSG)+'</div></div>':'';
    if(!RX)return msg+filt+'<section class="card"><div class="empty"><div class="emptyIcon">◷</div>Cargando recetas…</div></section>';
    return msg+filt+'<section class="card"><h2>Recetas ('+RX.length+')</h2><div class="cardSub">Un pedido con receta no se puede despachar hasta que la receta esté aprobada. Si la rechazas, el comprador ve el motivo y puede subir otra.</div>'+
      (RX.length?RX.map(rxCard).join(''):'<div class="empty"><div class="emptyIcon">✓</div>No hay recetas en esta vista.</div>')+'</section>';
  }
  async function loadRx(){
    if(!SB||!ADMIN||LOADING.r)return;LOADING.r=true;RX=null;if(CURRENT==='prescriptions')render('prescriptions');
    var r=await SB.rpc('admin_list_prescriptions',{p_status:RX_FILTER||null});LOADING.r=false;
    if(r.error){RX=[];RX_MSG=friendly(r.error)}else RX=r.data||[];
    if(CURRENT==='prescriptions')render('prescriptions');
  }
  window.loadPrescriptions=loadRx;

  /* ---------- Gestión de vendedores ---------- */
  function sellerCard(v){
    var type=v.seller_type==='empresa'?'Empresa':v.seller_type==='persona_natural'?'Persona natural':'—';
    var can=v.status==='submitted'||v.status==='approved'||v.status==='rejected';
    return '<div class="reqCard" data-app="'+e(v.application_id)+'"><h3>'+e(v.business_name)+' '+badge(v.status==='submitted'||v.status==='incomplete'?'pending':v.status,v.status_label)+'</h3>'+
      '<div class="reqMeta">Cuenta: '+e(v.application_status_label||'—')+(v.seller_status?' · tienda '+(v.seller_status==='active'?'activa':v.seller_status==='closed'?'cerrada (cuenta eliminada)':'suspendida'):'')+' · '+Number(v.products||0)+' producto(s), '+Number(v.rx_products||0)+' con receta'+(v.submitted_at?' · verificación enviada el '+fdate(v.submitted_at):'')+'</div>'+
      '<div class="reqGrid"><div><b>Tipo:</b> '+e(type)+'</div><div><b>'+(v.seller_type==='persona_natural'?'Nombre':'Razón social')+':</b> '+e(v.legal_name||'—')+'</div>'+
      '<div><b>RUT:</b> '+e(v.rut||'—')+'</div>'+(v.seller_type==='empresa'?'<div><b>Representante legal:</b> '+e(v.legal_rep_name||'—')+'</div>':'')+
      '<div><b>Giro:</b> '+e(v.business_activity||'—')+'</div><div><b>Dirección:</b> '+e(v.fiscal_address||'—')+(v.fiscal_region?', '+e(v.fiscal_region):'')+'</div>'+
      '<div><b>Contacto:</b> '+e(v.contact_name||'—')+' · '+e(v.email||'—')+(v.phone?' · '+e(v.phone):'')+'</div>'+
      '<div><b>Vende medicamentos:</b> '+(v.sells_medicines?'Sí'+(v.sanitary_auth_number?' · autorización '+e(v.sanitary_auth_number):''):'No')+'</div>'+
      (v.technical_director?'<div><b>Director técnico:</b> '+e(v.technical_director)+'</div>':'')+
      (v.notes?'<div style="grid-column:1/-1"><b>Pedido de corrección:</b> '+e(v.notes)+'</div>':'')+'</div>'+
      '<div class="reqActions">'+fileBtn('seller-documents',v.business_doc_path,'Ver documento del negocio')+fileBtn('seller-documents',v.sanitary_doc_path,'Ver autorización sanitaria')+
      (can&&v.status!=='approved'?'<button class="btnOk" data-act="pmver" data-id="'+e(v.application_id)+'" data-dec="approved" data-name="'+e(v.business_name)+'">Aprobar verificación</button>':'')+
      (can&&v.status!=='rejected'?'<button class="btnNo" data-act="pmver" data-id="'+e(v.application_id)+'" data-dec="rejected" data-name="'+e(v.business_name)+'">Pedir corrección</button>':'')+'</div></div>';
  }
  function sellersPage(){
    var msg=SELL_MSG?'<div class="notice"><span>ⓘ</span><div>'+e(SELL_MSG)+'</div></div>':'';
    if(!SELLERS)return msg+'<section class="card"><div class="empty"><div class="emptyIcon">◷</div>Cargando vendedores…</div></section>';
    return msg+'<section class="card"><h2>Vendedores ('+SELLERS.length+')</h2><div class="cardSub">Primero aparecen las verificaciones por revisar. Un vendedor puede publicar productos con receta solo si su verificación está aprobada e incluye la autorización sanitaria. Si edita sus datos, la verificación vuelve a revisión.</div>'+
      (SELLERS.length?SELLERS.map(sellerCard).join(''):'<div class="empty"><div class="emptyIcon">✓</div>Aún no hay vendedores.</div>')+
      '</section><div class="reqActions"><button class="btnGhost" data-act="pmsellreload">Actualizar</button></div>';
  }
  async function loadSellers(){
    if(!SB||!ADMIN||LOADING.s)return;LOADING.s=true;SELLERS=null;if(CURRENT==='sellers')render('sellers');
    var r=await SB.rpc('admin_list_sellers');LOADING.s=false;
    if(r.error){SELLERS=[];SELL_MSG=friendly(r.error)}else SELLERS=r.data||[];
    if(CURRENT==='sellers')render('sellers');
  }
  window.loadSellers=loadSellers;
  window.pmSellersList=function(){return SELLERS};

  /* ---------- Solicitudes de vendedores: verificación en cada tarjeta ---------- */
  var VER_LABEL={incomplete:'Aún no envía su verificación',submitted:'Verificación enviada',approved:'Verificado',rejected:'Verificación con corrección pedida'};
  var baseReq=sellerRequestsPage;
  sellerRequestsPage=function(){
    var html=baseReq.apply(this,arguments);if(!PENDING)return html;
    PENDING.seller_applications.forEach(function(a){
      var key='<div class="reqActions"><button class="btnOk" data-act="seller" data-id="'+esc(a.id)+'"';
      var st=a.verification_status||'incomplete';
      var info='<div class="reqGrid" style="margin-top:8px;border-top:1px dashed var(--line);padding-top:8px"><div style="grid-column:1/-1"><b>Verificación:</b> '+badge(st==='approved'?'approved':st==='rejected'?'rejected':'pending',VER_LABEL[st]||st)+'</div>'+
        (st==='incomplete'?'<div style="grid-column:1/-1">Para aprobarlo, primero debe enviar su RUT y documentos desde su cuenta. Puede entrar con su correo y contraseña aunque esté pendiente.</div>':
        '<div><b>Tipo:</b> '+e(a.seller_type==='empresa'?'Empresa':'Persona natural')+'</div><div><b>Nombre legal:</b> '+e(a.legal_name||'—')+'</div><div><b>RUT:</b> '+e(a.rut_normalized||'—')+'</div>'+
        '<div><b>Vende medicamentos:</b> '+(a.sells_medicines?'Sí':'No')+'</div><div style="grid-column:1/-1">'+fileBtn('seller-documents',a.business_doc_path,'Ver documento del negocio')+' '+fileBtn('seller-documents',a.sanitary_doc_path,'Ver autorización sanitaria')+'</div>')+'</div>';
      html=html.replace(key,info+key);
    });
    return html;
  };

  /* ---------- Revisión de productos: requiere receta ---------- */
  var baseProd=productReviewPage;
  productReviewPage=function(){
    var html=baseProd.apply(this,arguments);if(!PENDING)return html;
    PENDING.products.forEach(function(p){
      var key='<div class="reqActions"><button class="btnOk" data-act="product" data-id="'+esc(p.id)+'"';
      var rx=!!p.requires_prescription;
      var info='<div class="reqGrid" style="margin-top:8px"><div style="grid-column:1/-1"><b>Requiere receta:</b> '+(rx?'Sí':'No')+' <button class="btnGhost" data-act="pmrxprod" data-id="'+esc(p.id)+'" data-rx="'+(rx?'0':'1')+'">'+(rx?'Marcar sin receta':'Marcar con receta')+'</button>'+
        (p.active_ingredient?' · Principio activo: '+e(p.active_ingredient):'')+'</div></div>';
      html=html.replace(key,info+key);
    });
    return html;
  };

  /* ---------- clics ---------- */
  async function openFile(bucket,path){
    var w=window.open('','_blank');
    var r=await SB.storage.from(bucket).createSignedUrl(path,300);
    if(r.error||!r.data||!r.data.signedUrl){if(w)w.close();alert('No pude abrir el archivo: '+friendly(r.error||'sin enlace'));return}
    if(w){w.opener=null;w.location.href=r.data.signedUrl}else location.href=r.data.signedUrl;
  }
  document.addEventListener('click',async function(ev){
    var b=ev.target.closest('button[data-act="pmfile"],button[data-act="pmrx"],button[data-act="pmrxfilter"],button[data-act="pmver"],button[data-act="pmsellreload"],button[data-act="pmrxprod"]');if(!b)return;
    ev.stopImmediatePropagation();
    var act=b.dataset.act;
    if(act==='pmfile'){openFile(b.dataset.bucket,b.dataset.path);return}
    if(act==='pmrxfilter'){RX_FILTER=b.dataset.st||'';RX_MSG='';loadRx();return}
    if(act==='pmsellreload'){SELL_MSG='';loadSellers();return}
    if(act==='pmrxprod'){
      b.disabled=true;var r0=await SB.rpc('admin_set_product_prescription',{p_product_id:b.dataset.id,p_required:b.dataset.rx==='1'});
      if(r0.error){b.disabled=false;alert('No se pudo cambiar: '+friendly(r0.error));return}
      await loadPending();return;
    }
    var dec=b.dataset.dec,name=b.dataset.name,notes=null;
    if(dec==='rejected'){
      notes=prompt(act==='pmrx'?'Vas a rechazar la receta del pedido '+name+'.\nEscribe el motivo (lo verá el comprador para corregirla):':'Vas a pedir a «'+name+'» que corrija su verificación.\nEscribe qué debe corregir (lo verá el vendedor):','');
      if(notes===null)return;notes=notes.trim();if(!notes){alert('Escribe el motivo.');return}
    }else if(!confirm(act==='pmrx'?'¿Aprobar la receta del pedido '+name+'? Confirma que la revisaste y corresponde a los productos.':'¿Aprobar la verificación de «'+name+'»?'))return;
    b.closest('.reqActions').querySelectorAll('button').forEach(function(x){x.disabled=true});
    var res=act==='pmrx'?await SB.rpc('review_prescription',{p_id:b.dataset.id,p_decision:dec,p_notes:notes}):
      await SB.rpc('admin_review_seller_verification',{p_application_id:b.dataset.id,p_decision:dec,p_notes:notes});
    if(act==='pmrx'){RX_MSG=res.error?'No se pudo guardar: '+friendly(res.error):'Receta del pedido '+name+(dec==='approved'?' aprobada.':' rechazada.');loadRx()}
    else{SELL_MSG=res.error?'No se pudo guardar: '+friendly(res.error):(dec==='approved'?'Verificación de «'+name+'» aprobada.':'Le pedimos a «'+name+'» que corrija su verificación.');loadSellers()}
  },true);
})();
