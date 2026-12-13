/* Paw Mart admin: ingresos de la plataforma.
   «Cobros e ingresos»: cobros a vendedores (planes, destacados, comisiones),
   marcar pagado o anular, ingresos por mes y planes de cada vendedor.
   «Tarifas y planes»: comisión, tarifa de destacados, precios de los planes.
   «Promociones»: destacados pagados vigentes y pasados.
   Solo el superadministrador (o un administrador con permiso de finanzas).
   Se carga después de claims-admin.js. */
(function(){
  'use strict';
  titles.revenue='Cobros e ingresos';
  descriptions.revenue='Cobros a vendedores por planes, destacados y comisiones. Marca cada cobro como pagado cuando recibas el dinero.';
  titles.pricing='Tarifas y planes';
  descriptions.pricing='Define la comisión por venta, la tarifa para destacar productos y el precio de los planes mensual y anual.';
  titles.promotions='Promociones y destacados';
  descriptions.promotions='Productos destacados pagados por los vendedores. Se activan cuando marcas su cobro como pagado.';
  var CH=null,SUM=null,SET=null,FEAT=null,ST='pending',KIND='',FFILT='current',MSG='',BUSY={};
  function e(v){return esc(v)}
  function clp(v){return v==null||v===''?'<span class="pmUndef">Por definir</span>':money(v)}
  function day(v){if(!v)return '—';var d=new Date(v);return isNaN(d)?e(v):d.toLocaleDateString('es-CL',{timeZone:'America/Santiago'})}
  function badge(s,label){var c=s==='paid'||s==='Activo'?'#e7f2e9;color:#1d5a3a':s==='cancelled'||s==='Rechazado'||s==='Cancelado'||s==='Terminado por Paw Mart'||s==='Finalizado'?'#eef2f7;color:#334155':'#fff2d8;color:#80551b';
    return '<span style="display:inline-block;border-radius:999px;padding:2px 10px;font-size:12px;font-weight:700;background:'+c+'">'+e(label)+'</span>'}
  function msgBox(){return MSG?'<div class="notice"><span>ⓘ</span><div>'+e(MSG)+'</div></div>':''}

  function addNav(page,icon,text,afterSel){
    if(document.querySelector('.navBtn[data-page="'+page+'"]'))return;
    var after=document.querySelector(afterSel);if(!after)return;
    var b=document.createElement('button');b.className='navBtn';b.dataset.page=page;
    b.innerHTML='<span class="ico">'+icon+'</span><span class="navText">'+text+'</span>';
    after.insertAdjacentElement('afterend',b);
    b.addEventListener('click',function(){MSG='';render(page)});
  }
  addNav('revenue','$','Cobros e ingresos','.navBtn[data-page="orders"]');
  addNav('pricing','⚖','Tarifas y planes','.navBtn[data-page="revenue"]');
  var promoBtn=document.querySelector('.navBtn[data-page="promotions"] .navText');if(promoBtn)promoBtn.textContent='Promociones y destacados';
  var promoNav=document.querySelector('.navBtn[data-page="promotions"]');
  if(promoNav)promoNav.addEventListener('click',function(){FEAT=null;MSG='';render('promotions')});

  var baseRender=render;
  render=function(key){
    if(key!=='revenue'&&key!=='pricing'&&key!=='promotions')return baseRender(key);
    CURRENT=key;document.getElementById('crumbName').textContent=titles[key];
    var body=key==='revenue'?revenuePage():key==='pricing'?pricingPage():featuredPage();
    document.getElementById('pageContent').innerHTML=pageHead(key)+msgBox()+body;
    document.querySelectorAll('.navBtn[data-page]').forEach(function(x){x.classList.toggle('active',x.dataset.page===key)});
    if(SB&&ADMIN){
      if(key==='revenue'&&(!CH||!SUM)&&!BUSY.rev)loadRevenue();
      if(key==='pricing'&&!SET&&!BUSY.set)loadSettings();
      if(key==='promotions'&&!FEAT&&!BUSY.feat)loadFeatured();
    }
  };

  /* ---------- carga ---------- */
  async function loadRevenue(){
    BUSY.rev=true;
    try{
      var r=await Promise.all([SB.rpc('admin_list_charges',{p_status:ST,p_kind:KIND||null}),SB.rpc('admin_revenue_summary'),SET?{data:SET}:SB.rpc('admin_get_revenue_settings')]);
      var err=r[0].error||r[1].error||r[2].error;
      if(err){CH=[];SUM={};MSG=friendly(err)}else{CH=r[0].data||[];SUM=r[1].data||{};SET=r[2].data}
    }catch(x){CH=[];SUM={};MSG=friendly(x)}
    BUSY.rev=false;if(CURRENT==='revenue')render('revenue');
  }
  async function loadSettings(){
    BUSY.set=true;var r=await SB.rpc('admin_get_revenue_settings');BUSY.set=false;
    if(r.error){SET={error:true};MSG=friendly(r.error)}else SET=r.data;
    if(CURRENT==='pricing')render('pricing');
  }
  async function loadFeatured(){
    BUSY.feat=true;var r=await SB.rpc('admin_list_featured',{p_filter:FFILT});BUSY.feat=false;
    if(r.error){FEAT=[];MSG=friendly(r.error)}else FEAT=r.data||[];
    if(CURRENT==='promotions')render('promotions');
  }

  /* ---------- Cobros e ingresos ---------- */
  function missing(){
    if(!SET||SET.error)return [];var m=[];
    if(SET.commission_percent==null)m.push('la comisión por venta');
    if(SET.featured_price_per_day==null)m.push('la tarifa diaria de destacados');
    (SET.plans||[]).forEach(function(p){if(p.is_active&&p.price==null)m.push('el precio del '+p.name.toLowerCase())});
    return m;
  }
  function stat(label,icon,value,sub){return '<div class="stat"><div class="statTop"><span>'+label+'</span><span class="statIcon">'+icon+'</span></div><strong>'+value+'</strong><small>'+sub+'</small></div>'}
  function chargeRow(c){
    var acts=c.status==='pending'?'<button class="btnOk" data-act="pmpaid" data-id="'+e(c.id)+'" data-code="'+e(c.code)+'" data-amount="'+e(c.amount)+'" data-seller="'+e(c.seller)+'" data-desc="'+e(c.description)+'" data-kind="'+e(c.kind)+'">Marcar pagado</button> <button class="btnNo" data-act="pmcancelch" data-id="'+e(c.id)+'" data-code="'+e(c.code)+'">Anular</button>':(c.note?'<small>'+e(c.note)+'</small>':'');
    return '<tr><td><b>'+e(c.code)+'</b><br><small>'+day(c.created_at)+'</small></td><td>'+e(c.seller)+'</td><td>'+e(c.kind_label)+': '+e(c.description)+(c.kind==='commission'&&c.base_amount!=null?'<br><small>Base '+money(c.base_amount)+'</small>':'')+'</td><td class="num"><b>'+money(c.amount)+'</b></td><td>'+badge(c.status,c.status_label)+(c.paid_at?'<br><small>'+day(c.paid_at)+'</small>':'')+'</td><td>'+acts+'</td></tr>';
  }
  function revenuePage(){
    if(!CH||!SUM)return '<section class="card"><div class="empty"><div class="emptyIcon">◷</div>Cargando cobros…</div></section>';
    var m=missing();
    var warn=m.length?'<div class="notice"><span>!</span><div><b>Faltan montos por definir</b>Aún no defines '+e(m.join(', '))+'. Mientras falten, los vendedores no pueden pedir ese plan o destacado, y no se calculan comisiones. <a href="#" data-go="pricing">Ir a Tarifas y planes →</a></div></div>':'';
    var stats='<div class="stats">'+stat('Por cobrar','⏳',money(SUM.pending_total||0),(SUM.pending_count||0)+' cobro(s) pendientes')+stat('Cobrado este mes','$',money(SUM.paid_month||0),'Marcado como pagado')+
      stat('Cobrado este año','Σ',money(SUM.paid_year||0),'Planes, destacados y comisiones')+stat('Planes activos','★',Number(SUM.active_plans||0),Number(SUM.active_featured||0)+' destacado(s) activos')+'</div>';
    var sts=[['pending','Por cobrar'],['paid','Pagados'],['cancelled','Anulados'],['all','Todos']],kinds=[['','Todos'],['subscription','Planes'],['featured','Destacados'],['commission','Comisiones']];
    var filt='<div class="reqActions" style="justify-content:flex-start;flex-wrap:wrap">'+sts.map(function(x){return '<button class="'+(ST===x[0]?'btnOk':'btnGhost')+'" data-act="pmchst" data-v="'+x[0]+'">'+x[1]+'</button>'}).join('')+'<span style="width:16px"></span>'+
      kinds.map(function(x){return '<button class="'+(KIND===x[0]?'btnOk':'btnGhost')+'" data-act="pmchkind" data-v="'+x[0]+'">'+x[1]+'</button>'}).join('')+'</div>';
    var table=CH.length?'<div class="tableWrap"><table class="table"><thead><tr><th>Cobro</th><th>Vendedor</th><th>Concepto</th><th>Monto</th><th>Estado</th><th></th></tr></thead><tbody>'+CH.map(chargeRow).join('')+'</tbody></table></div>':'<div class="empty"><div class="emptyIcon">✓</div>No hay cobros en esta vista.</div>';
    var months=(SUM.months||[]);
    var mTable=months.length?'<div class="tableWrap"><table class="table"><thead><tr><th>Mes</th><th>Planes</th><th>Destacados</th><th>Comisiones</th><th>Total</th></tr></thead><tbody>'+months.map(function(x){return '<tr><td>'+e(x.month)+'</td><td>'+money(x.subscription)+'</td><td>'+money(x.featured)+'</td><td>'+money(x.commission)+'</td><td><b>'+money(x.total)+'</b></td></tr>'}).join('')+'</tbody></table></div>':'<div class="empty">Aún no hay cobros pagados.</div>';
    var sellers=(SUM.sellers||[]);
    var planOpts=((SET&&SET.plans)||[]).map(function(p){return '<option value="'+e(p.code)+'">'+e(p.name)+'</option>'}).join('');
    var sTable=sellers.length?'<div class="tableWrap"><table class="table"><thead><tr><th>Vendedor</th><th>Plan</th><th>Vence</th><th>Debe</th><th></th></tr></thead><tbody>'+sellers.map(function(s){return '<tr><td>'+e(s.seller)+'</td><td>'+(s.has_plan?badge('paid',s.plan_name||'Activo'):badge('pending',s.pending_plan?'Esperando pago':'Sin plan'))+'</td><td>'+day(s.plan_until)+'</td><td>'+money(s.owed)+'</td><td><select class="pmGrantPlan" data-seller="'+e(s.seller_id)+'">'+planOpts+'</select> <button class="btnGhost" data-act="pmgrant" data-id="'+e(s.seller_id)+'" data-name="'+e(s.seller)+'">Dar plan sin costo</button></td></tr>'}).join('')+'</tbody></table></div>':'<div class="empty">No hay vendedores activos.</div>';
    return warn+stats+'<section class="card"><h2>Cobros a vendedores</h2><div class="cardSub">Los cobros se crean solos: cuando un vendedor pide un plan o un destacado, y cuando marcas un pedido como pagado (comisión). Marca «pagado» solo cuando recibas el dinero: un plan o destacado se activa en ese momento. Cada cambio queda en la auditoría.</div>'+filt+table+'</section>'+
      '<div class="grid2"><section class="card"><h2>Ingresos por mes</h2><div class="cardSub">Cobros marcados como pagados, últimos 12 meses. Solo tú ves estos montos.</div>'+mTable+'</section>'+
      '<section class="card"><h2>Planes de vendedores</h2><div class="cardSub">Puedes dar un plan sin costo, por ejemplo a tu propia tienda o como período de prueba.'+(SET&&SET.plan_required?' Exigir plan está <b>activado</b>: las tiendas sin plan no se muestran.':'')+'</div>'+sTable+'</section></div>'+
      '<div class="reqActions"><button class="btnGhost" data-act="pmrevreload">Actualizar</button></div>';
  }

  /* ---------- Tarifas y planes ---------- */
  function num(v){return v==null?'':String(v)}
  function pricingPage(){
    if(!SET)return '<section class="card"><div class="empty"><div class="emptyIcon">◷</div>Cargando tarifas…</div></section>';
    if(SET.error)return '<section class="card"><div class="empty">No se pudieron cargar las tarifas.</div></section>';
    var plans=(SET.plans||[]).map(function(p){return '<div class="reqCard pmPlanEdit" data-code="'+e(p.code)+'"><h3>'+(p.months===1?'Plan mensual':'Plan anual')+' <small style="color:var(--muted)">('+p.months+(p.months===1?' mes':' meses')+')</small></h3>'+
      '<div class="reqGrid"><div class="field"><label>Nombre que ve el vendedor</label><input class="pmPName" maxlength="60" value="'+e(p.name)+'"></div>'+
      '<div class="field"><label>Precio en pesos (vacío = por definir)</label><input class="pmPPrice" inputmode="numeric" placeholder="Ej.: 9990" value="'+e(num(p.price))+'"></div>'+
      '<div class="field" style="grid-column:1/-1"><label>Descripción</label><input class="pmPDesc" maxlength="400" value="'+e(p.description||'')+'"></div>'+
      '<div><label><input type="checkbox" class="pmPActive"'+(p.is_active?' checked':'')+'> Disponible para contratar</label></div></div></div>'}).join('');
    return '<section class="card"><h2>Comisión y destacados</h2><div class="cardSub">Deja un campo vacío si aún no defines el monto. Los cambios valen para cobros nuevos; los cobros ya creados mantienen su monto.</div>'+
      '<div class="reqGrid"><div class="field"><label for="pmComm">Comisión por venta (%)</label><input id="pmComm" inputmode="decimal" placeholder="Ej.: 8" value="'+e(num(SET.commission_percent))+'"><small class="pmHelp">Se calcula sobre el valor de los productos de cada vendedor (sin despacho) cuando marcas un pedido como pagado. Máximo 50 %.</small></div>'+
      '<div class="field"><label for="pmPpd">Destacar un producto: precio por día (pesos)</label><input id="pmPpd" inputmode="numeric" placeholder="Ej.: 1000" value="'+e(num(SET.featured_price_per_day))+'"><small class="pmHelp">El vendedor elige 3, 7, 14 o 30 días y ve el total antes de pedirlo.</small></div></div></section>'+
      '<section class="card"><h2>Planes de suscripción</h2><div class="cardSub">Cada vendedor ve estos planes en «Mi plan». El plan se activa cuando marcas su cobro como pagado.</div>'+plans+
      '<label style="display:block;margin-top:10px"><input type="checkbox" id="pmPlanReq"'+(SET.plan_required?' checked':'')+'> Exigir plan para vender: los productos de tiendas sin plan vigente no se muestran en la tienda.</label>'+
      '<small class="pmHelp">Hoy hay '+Number(SET.sellers_without_plan||0)+' tienda(s) activa(s) sin plan. Antes de activarlo, puedes darles un plan sin costo desde «Cobros e ingresos».</small></section>'+
      '<section class="card"><h2>Cómo pagan los vendedores</h2><div class="cardSub">Este texto aparece en «Mi plan» junto a cada cobro. Por ejemplo, los datos de transferencia. Lo ven solo los vendedores.</div>'+
      '<textarea id="pmPayInstr" maxlength="1500" rows="5" style="width:100%;padding:11px;border:1px solid var(--line);border-radius:10px;font:inherit" placeholder="Ej.: Transferencia a [banco, tipo y número de cuenta, RUT, correo]. Indica el código del cobro en el comentario.">'+e(SET.payment_instructions||'')+'</textarea></section>'+
      '<div class="reqActions"><button class="btnOk" data-act="pmsaveset">Guardar tarifas</button>'+(SET.updated_at?'<small style="color:var(--muted)">Último cambio: '+fdate(SET.updated_at)+'</small>':'')+'</div>';
  }
  async function saveSettings(btn){
    var plans=[].map.call(document.querySelectorAll('.pmPlanEdit'),function(c){return {code:c.dataset.code,name:c.querySelector('.pmPName').value.trim(),
      price:c.querySelector('.pmPPrice').value.replace(/[.\s$]/g,'').trim(),description:c.querySelector('.pmPDesc').value.trim(),is_active:c.querySelector('.pmPActive').checked}});
    var payload={commission_percent:document.getElementById('pmComm').value.replace(',','.').replace('%','').trim(),
      featured_price_per_day:document.getElementById('pmPpd').value.replace(/[.\s$]/g,'').trim(),
      plan_required:document.getElementById('pmPlanReq').checked,payment_instructions:document.getElementById('pmPayInstr').value,plans:plans};
    if(payload.plan_required&&!SET.plan_required&&Number(SET.sellers_without_plan||0)>0&&
       !confirm('Vas a exigir plan para vender. Hoy '+SET.sellers_without_plan+' tienda(s) no tienen plan vigente y sus productos dejarán de mostrarse.\n¿Continuar?'))return;
    btn.disabled=true;var r=await SB.rpc('admin_save_revenue_settings',{p:payload});btn.disabled=false;
    if(r.error){MSG='No se guardó: '+friendly(r.error)}else{SET=r.data;CH=null;SUM=null;MSG='Tarifas guardadas.'}
    render('pricing');
  }

  /* ---------- Promociones y destacados ---------- */
  function featuredPage(){
    var f=[['current','Esperando pago y activos'],['past','Pasados'],['all','Todos']];
    var filt='<div class="reqActions" style="justify-content:flex-start">'+f.map(function(x){return '<button class="'+(FFILT===x[0]?'btnOk':'btnGhost')+'" data-act="pmfeatfilter" data-v="'+x[0]+'">'+x[1]+'</button>'}).join('')+'</div>';
    if(!FEAT)return filt+'<section class="card"><div class="empty"><div class="emptyIcon">◷</div>Cargando destacados…</div></section>';
    var rows=FEAT.length?FEAT.map(function(x){
      var acts=x.status==='pending'&&x.charge_id?'<button class="btnOk" data-act="pmpaid" data-id="'+e(x.charge_id)+'" data-code="'+e(x.charge_code)+'" data-amount="'+e(x.price)+'" data-seller="'+e(x.seller)+'" data-desc="Destacar «'+e(x.product)+'» por '+e(x.days)+' días" data-kind="featured">Marcar pagado y activar</button> <button class="btnNo" data-act="pmcancelch" data-id="'+e(x.charge_id)+'" data-code="'+e(x.charge_code)+'">Rechazar</button>':
        x.live?'<button class="btnNo" data-act="pmendfeat" data-id="'+e(x.id)+'" data-name="'+e(x.product)+'">Terminar ahora</button>':'';
      return '<div class="reqCard"><h3>'+e(x.product)+' '+badge(x.status_label,x.status_label)+'</h3><div class="reqMeta">Pedido el '+fdate(x.created_at)+(x.charge_code?' · cobro '+e(x.charge_code):'')+'</div>'+
        '<div class="reqGrid"><div><b>Vendedor:</b> '+e(x.seller)+'</div><div><b>Duración:</b> '+e(x.days)+' días</div><div><b>Monto:</b> '+(x.price==null?'—':money(x.price))+'</div><div><b>Producto:</b> '+e(x.product_status)+'</div>'+
        (x.starts_at?'<div><b>Desde:</b> '+fdate(x.starts_at)+'</div><div><b>Hasta:</b> '+fdate(x.ends_at)+'</div>':'')+(x.notes?'<div style="grid-column:1/-1"><b>Nota:</b> '+e(x.notes)+'</div>':'')+'</div>'+
        (acts?'<div class="reqActions">'+acts+'</div>':'')+'</div>'}).join(''):'<div class="empty"><div class="emptyIcon">✓</div>No hay destacados en esta vista.</div>';
    return filt+'<section class="card"><h2>Destacados ('+FEAT.length+')</h2><div class="cardSub">Un producto destacado aparece primero en el banner principal y en la tienda, con la etiqueta «Oferta patrocinada» y sin el nombre del vendedor. Al marcar el cobro como pagado empieza a correr el plazo.</div>'+rows+'</section>'+
      '<div class="reqActions"><button class="btnGhost" data-act="pmfeatreload">Actualizar</button></div>';
  }

  /* ---------- clics ---------- */
  function refreshAll(){CH=null;SUM=null;FEAT=null;render(CURRENT)}
  document.addEventListener('click',async function(ev){
    var a=ev.target.closest('#pageContent a[data-go="pricing"]');if(a){ev.preventDefault();ev.stopImmediatePropagation();MSG='';render('pricing');return}
    var b=ev.target.closest('button[data-act^="pm"]');if(!b)return;
    var act=b.dataset.act,known=['pmpaid','pmcancelch','pmchst','pmchkind','pmrevreload','pmsaveset','pmgrant','pmfeatfilter','pmfeatreload','pmendfeat'];
    if(known.indexOf(act)<0)return;
    ev.stopImmediatePropagation();
    var r;
    if(act==='pmchst'){ST=b.dataset.v;CH=null;MSG='';render('revenue');return}
    if(act==='pmchkind'){KIND=b.dataset.v;CH=null;MSG='';render('revenue');return}
    if(act==='pmrevreload'){CH=null;SUM=null;SET=null;MSG='';render('revenue');return}
    if(act==='pmfeatfilter'){FFILT=b.dataset.v;FEAT=null;MSG='';render('promotions');return}
    if(act==='pmfeatreload'){FEAT=null;MSG='';render('promotions');return}
    if(act==='pmsaveset'){MSG='';saveSettings(b);return}
    if(act==='pmpaid'){
      var extra=b.dataset.kind==='subscription'?'\nEl plan se activa ahora (o al terminar el plan vigente).':b.dataset.kind==='featured'?'\nEl destacado se activa ahora.':'';
      if(!confirm('¿Confirmas que recibiste '+money(b.dataset.amount)+' de «'+b.dataset.seller+'»?\nCobro '+b.dataset.code+': '+b.dataset.desc+extra))return;
      var note=prompt('Nota opcional (por ejemplo, el número de la transferencia). Queda en la auditoría:','');if(note===null)return;
      b.disabled=true;r=await SB.rpc('admin_mark_charge_paid',{p_charge_id:b.dataset.id,p_note:note.trim()||null});
      MSG=r.error?'No se pudo marcar: '+friendly(r.error):'Cobro '+r.data.code+' pagado. '+r.data.message;refreshAll();return;
    }
    if(act==='pmcancelch'){
      var why=prompt('Vas a anular el cobro '+b.dataset.code+'. Si es un plan o destacado, la solicitud del vendedor queda cancelada.\nEscribe el motivo (lo verá el vendedor):','');
      if(why===null)return;why=why.trim();if(!why){alert('Escribe el motivo.');return}
      b.disabled=true;r=await SB.rpc('admin_cancel_charge',{p_charge_id:b.dataset.id,p_note:why});
      MSG=r.error?'No se pudo anular: '+friendly(r.error):r.data.message;refreshAll();return;
    }
    if(act==='pmgrant'){
      var sel=document.querySelector('.pmGrantPlan[data-seller="'+b.dataset.id+'"]'),code=sel&&sel.value,label=sel&&sel.options[sel.selectedIndex]?sel.options[sel.selectedIndex].text:'';
      var reason=prompt('Vas a dar el '+label+' sin costo a «'+b.dataset.name+'».\nEmpieza ahora o al terminar su plan vigente. Escribe el motivo (queda en la auditoría):','');
      if(reason===null)return;reason=reason.trim();if(!reason){alert('Escribe el motivo.');return}
      b.disabled=true;r=await SB.rpc('admin_grant_plan',{p_seller_id:b.dataset.id,p_plan_code:code,p_note:reason});
      MSG=r.error?'No se pudo: '+friendly(r.error):b.dataset.name+': '+r.data.message;SET=null;refreshAll();return;
    }
    if(act==='pmendfeat'){
      var why2=prompt('Vas a terminar ahora el destacado de «'+b.dataset.name+'». Si corresponde devolver dinero, hazlo por fuera.\nEscribe el motivo:','');
      if(why2===null)return;why2=why2.trim();if(!why2){alert('Escribe el motivo.');return}
      b.disabled=true;r=await SB.rpc('admin_end_featured',{p_id:b.dataset.id,p_note:why2});
      MSG=r.error?'No se pudo: '+friendly(r.error):r.data;refreshAll();return;
    }
  },true);

  var css=document.createElement('style');
  css.textContent='.pmUndef{color:#80551b;font-weight:700}.pmHelp{display:block;color:var(--muted);font-size:11px;margin-top:5px;line-height:1.4}.table td.num{white-space:nowrap}.pmGrantPlan{padding:6px;border:1px solid var(--line);border-radius:8px}';
  document.head.appendChild(css);
})();
