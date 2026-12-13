/* Paw Mart admin: «Reclamos» (el vendedor responde primero; si no hay acuerdo,
   Paw Mart decide), advertencias y suspensión de vendedores, y la boleta o
   factura que cada vendedor sube a sus pedidos. Se carga después de rx-admin.js. */
(function(){
  'use strict';
  titles.claims='Reclamos';
  descriptions.claims='Revisa los reclamos de los compradores. El vendedor responde primero; si no llegan a acuerdo, decides tú.';
  var CLAIMS=null,FILTER='escalated',MSG='',LOADING=false,INVOICES={};
  function e(v){return esc(v)}
  function badge(c){var bg=c.status==='resolved'||c.status==='decided_buyer'?'#e7f2e9;color:#1d5a3a':c.status==='decided_seller'||c.status==='withdrawn'?'#eef2f7;color:#334155':c.status==='escalated'||c.status==='seller_rejected'?'#fde8e8;color:#8a1f1f':'#fff2d8;color:#80551b';
    return '<span style="display:inline-block;border-radius:999px;padding:2px 10px;font-size:12px;font-weight:700;background:'+bg+'">'+e(c.status_label)+'</span>'}
  function fileBtn(bucket,path,label){return '<button class="btnGhost" data-act="pmfile" data-bucket="'+e(bucket)+'" data-path="'+e(path)+'">'+e(label)+'</button>'}

  var support=document.querySelector('.navBtn[data-page="support"]');
  if(support&&!document.querySelector('.navBtn[data-page="claims"]')){
    var b=document.createElement('button');b.className='navBtn';b.dataset.page='claims';
    b.innerHTML='<span class="ico">⚖</span><span class="navText">Reclamos</span>';
    support.insertAdjacentElement('afterend',b);
    b.addEventListener('click',function(){CLAIMS=null;render('claims')});
  }

  var baseRender=render;
  render=function(key){
    if(key!=='claims'){var out=baseRender(key);if(key==='sellers')try{decorateSellers()}catch(err){console.error(err)}return out}
    if(!CLAIMS&&!LOADING&&SB&&ADMIN)setTimeout(loadClaims,0);
    document.getElementById('crumbName').textContent=titles.claims;CURRENT='claims';
    document.getElementById('pageContent').innerHTML=pageHead('claims')+claimsPage();
    document.querySelectorAll('.navBtn[data-page]').forEach(function(x){x.classList.toggle('active',x.dataset.page==='claims')});
  };

  /* ---------- Reclamos ---------- */
  function claimCard(c){
    var active=c.active;
    return '<div class="reqCard"><h3>Reclamo '+e(c.code)+' '+badge(c)+'</h3>'+
      '<div class="reqMeta">Pedido '+e(c.order_code)+' ('+e(c.order_status_label)+') · abierto el '+fdate(c.created_at)+(active?' · hace '+Number(c.days_open||0)+' día(s)':c.closed_at?' · cerrado el '+fdate(c.closed_at):'')+'</div>'+
      '<div class="reqGrid"><div><b>Vendedor:</b> '+e(c.seller||'—')+(c.seller_status&&c.seller_status!=='active'?' ('+(c.seller_status==='closed'?'cerrado':'suspendido')+')':'')+(Number(c.seller_warnings)?' · '+Number(c.seller_warnings)+' advertencia(s)':'')+'</div>'+
      '<div><b>Comprador:</b> '+e(c.buyer_name||'—')+(c.guest?' (invitado)':'')+' · '+e(c.buyer_email||'—')+(c.buyer_phone?' · '+e(c.buyer_phone):'')+'</div>'+
      '<div><b>Motivo:</b> '+e(c.reason_label)+'</div><div><b>Pide:</b> '+e(c.requested_label)+'</div>'+
      '<div style="grid-column:1/-1"><b>Productos del vendedor:</b> '+e((c.items||[]).map(function(i){return i.quantity+' × '+i.product_name}).join(', ')||'—')+'</div>'+
      '<div style="grid-column:1/-1"><b>Lo que cuenta el comprador:</b> '+e(c.description)+'</div>'+
      (c.seller_response?'<div style="grid-column:1/-1"><b>Respuesta del vendedor:</b> '+e(c.seller_response)+'</div>':(c.status==='open'?'<div style="grid-column:1/-1"><b>Respuesta del vendedor:</b> aún no responde.</div>':''))+
      (c.buyer_escalation?'<div style="grid-column:1/-1"><b>Por qué el comprador pide tu decisión:</b> '+e(c.buyer_escalation)+'</div>':'')+
      (c.admin_decision?'<div style="grid-column:1/-1"><b>Tu decisión:</b> '+e(c.admin_decision)+(c.warned?' · se registró una advertencia al vendedor':'')+'</div>':'')+'</div>'+
      '<div class="reqActions">'+(c.photos||[]).map(function(p,i){return fileBtn('claim-photos',p,'Ver foto '+(i+1))}).join('')+
      (active?'<button class="btnOk" data-act="pmclaim" data-id="'+e(c.id)+'" data-dec="buyer" data-name="'+e(c.code)+'" data-seller="'+e(c.seller||'')+'">Dar la razón al comprador</button>'+
        '<button class="btnNo" data-act="pmclaim" data-id="'+e(c.id)+'" data-dec="seller" data-name="'+e(c.code)+'">Dar la razón al vendedor</button>':'')+'</div></div>';
  }
  function claimsPage(){
    var f=[['escalated','Para decidir'],['active','Abiertos'],['closed','Cerrados'],['all','Todos']];
    var filt='<div class="reqActions" style="justify-content:flex-start">'+f.map(function(x){return '<button class="'+(FILTER===x[0]?'btnOk':'btnGhost')+'" data-act="pmclaimfilter" data-st="'+x[0]+'">'+x[1]+'</button>'}).join('')+'</div>';
    var msg=MSG?'<div class="notice"><span>ⓘ</span><div>'+e(MSG)+'</div></div>':'';
    if(!CLAIMS)return msg+filt+'<section class="card"><div class="empty"><div class="emptyIcon">◷</div>Cargando reclamos…</div></section>';
    return msg+filt+'<section class="card"><h2>Reclamos ('+CLAIMS.length+')</h2><div class="cardSub">«Para decidir» muestra los reclamos que el comprador te pidió resolver y los que el vendedor no aceptó. Tu decisión la ven el comprador y el vendedor. Recuerda que, por la Ley del Consumidor, un producto dañado o distinto al comprado da derecho a cambio, reparación o devolución del dinero.</div>'+
      (CLAIMS.length?CLAIMS.map(claimCard).join(''):'<div class="empty"><div class="emptyIcon">✓</div>No hay reclamos en esta vista.</div>')+'</section>';
  }
  async function loadClaims(){
    if(!SB||!ADMIN||LOADING)return;LOADING=true;CLAIMS=null;if(CURRENT==='claims')render('claims');
    var r=await SB.rpc('admin_list_claims',{p_filter:FILTER});LOADING=false;
    if(r.error){CLAIMS=[];MSG=friendly(r.error)}else CLAIMS=r.data||[];
    if(CURRENT==='claims')render('claims');
  }
  window.loadClaims=loadClaims;

  /* ---------- Gestión de vendedores: advertencias y suspensión ---------- */
  function decorateSellers(){
    var list=typeof window.pmSellersList==='function'?window.pmSellersList():null;if(!list)return;
    document.querySelectorAll('#pageContent .reqCard[data-app]').forEach(function(card){
      var v=list.find(function(x){return x.application_id===card.getAttribute('data-app')});
      if(!v||!v.seller_id||card.querySelector('.pmWarnInfo'))return;
      var div=document.createElement('div');div.className='reqGrid pmWarnInfo';div.style.cssText='margin-top:8px;border-top:1px dashed var(--line);padding-top:8px';
      div.innerHTML='<div><b>Reclamos:</b> '+Number(v.active_claims||0)+' abierto(s) de '+Number(v.claims||0)+'</div>'+
        '<div><b>Advertencias:</b> '+Number(v.warnings||0)+(v.last_warning?' · última el '+fdate(v.last_warning.created_at)+': '+e(v.last_warning.reason):'')+'</div>'+
        (v.seller_status==='closed'?'':'<div style="grid-column:1/-1" class="reqActions">'+
          '<button class="btnGhost" data-act="pmwarn" data-id="'+e(v.seller_id)+'" data-name="'+e(v.business_name)+'">Enviar advertencia</button>'+
          (v.seller_status==='suspended'?'<button class="btnOk" data-act="pmsuspend" data-st="active" data-id="'+e(v.seller_id)+'" data-name="'+e(v.business_name)+'">Reactivar tienda</button>':
            '<button class="btnNo" data-act="pmsuspend" data-st="suspended" data-id="'+e(v.seller_id)+'" data-name="'+e(v.business_name)+'">Suspender tienda</button>')+'</div>');
      card.appendChild(div);
    });
  }

  /* ---------- Pedidos: boleta o factura de cada vendedor ---------- */
  if(typeof orderCard==='function'){
    var baseCard=orderCard;
    orderCard=function(o){
      var html=baseCard(o),docs=INVOICES[o.code]||[];
      if(!docs.length)return html;
      var extra='<div class="reqGrid pmInvAdmin" style="margin-top:6px">'+docs.map(function(v){
        return '<div><b>'+e(v.doc_label)+' N° '+e(v.doc_number)+'</b> ('+e(v.seller||'—')+') '+fileBtn('invoices',v.file,'Ver')+'</div>'}).join('')+'</div>';
      var i=html.indexOf('<table class="orderItems">');
      return i>=0?html.slice(0,i)+extra+html.slice(i):html+extra;
    };
  }
  if(typeof loadOrders==='function'){
    var baseLoad=loadOrders;
    loadOrders=async function(){
      try{var r=await SB.rpc('admin_list_invoices');INVOICES={};(r.error?[]:(r.data||[])).forEach(function(v){(INVOICES[v.code]=INVOICES[v.code]||[]).push(v)})}catch(err){console.error(err)}
      return baseLoad.apply(this,arguments);
    };
  }

  /* ---------- clics ---------- */
  document.addEventListener('click',async function(ev){
    var b=ev.target.closest('button[data-act="pmclaim"],button[data-act="pmclaimfilter"],button[data-act="pmwarn"],button[data-act="pmsuspend"]');if(!b)return;
    ev.stopImmediatePropagation();
    var act=b.dataset.act,name=b.dataset.name,res;
    if(act==='pmclaimfilter'){FILTER=b.dataset.st;MSG='';loadClaims();return}
    if(act==='pmclaim'){
      var buyer=b.dataset.dec==='buyer';
      var notes=prompt((buyer?'Vas a dar la razón al comprador en el reclamo '+name+'.\nEscribe tu decisión y qué debe hacer el vendedor (cambio, devolución u otra). La verán ambos:':
        'Vas a dar la razón al vendedor en el reclamo '+name+'.\nEscribe tu decisión y el motivo. La verán ambos:'),'');
      if(notes===null)return;notes=notes.trim();if(notes.length<5){alert('Escribe tu decisión.');return}
      var warn=buyer&&confirm('¿Registrar también una advertencia a «'+(b.dataset.seller||'el vendedor')+'» por este reclamo?\nAceptar = sí, con advertencia. Cancelar = sin advertencia.');
      b.closest('.reqActions').querySelectorAll('button[data-act="pmclaim"]').forEach(function(x){x.disabled=true});
      res=await SB.rpc('admin_decide_claim',{p_claim_id:b.dataset.id,p_decision:b.dataset.dec,p_notes:notes,p_warn:warn});
      MSG=res.error?'No se pudo guardar: '+friendly(res.error):'Reclamo '+name+' resuelto a favor del '+(buyer?'comprador':'vendedor')+(warn?', con advertencia al vendedor.':'.');
      loadClaims();return;
    }
    if(act==='pmwarn'){
      var reason=prompt('Advertencia para «'+name+'».\nEscribe el motivo (lo verá el vendedor en su panel):','');
      if(reason===null)return;reason=reason.trim();if(reason.length<5){alert('Escribe el motivo.');return}
      b.disabled=true;res=await SB.rpc('admin_warn_seller',{p_seller_id:b.dataset.id,p_reason:reason});
    }else{
      var st=b.dataset.st,why=null;
      if(st==='suspended'){why=prompt('Vas a suspender la tienda «'+name+'». Sus productos dejarán de mostrarse y no podrá vender.\nEscribe el motivo:','');if(why===null)return;why=why.trim();if(!why){alert('Escribe el motivo.');return}}
      else if(!confirm('¿Reactivar la tienda «'+name+'»? Sus productos aprobados vuelven a la tienda.'))return;
      b.disabled=true;res=await SB.rpc('admin_set_seller_status',{p_seller_id:b.dataset.id,p_status:st,p_notes:why});
    }
    alert(res.error?'No se pudo guardar: '+friendly(res.error):res.data);
    if(typeof window.loadSellers==='function')window.loadSellers();
  },true);
})();
