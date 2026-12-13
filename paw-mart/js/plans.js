/* Paw Mart · «Mi plan» del vendedor (planes mensual y anual, comisión por
   venta y cobros) y destacados pagados. Paw Mart marca cada pago a mano
   mientras no exista pago en línea. Se carga después de claims.js. */
(function(){
  'use strict';
  function $(id){return document.getElementById(id)}
  function esc(v){return String(v==null?'':v).replace(/[&<>"']/g,function(c){return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]})}
  function errMsg(e,f){return typeof friendlyError==='function'?friendlyError(e,f):(e&&e.message)||f}
  function client(){return typeof sb!=='undefined'&&sb?sb:null}
  function sess(){return typeof getSession==='function'?getSession():null}
  function clp(v){var n=Number(v);return v==null||v===''||!isFinite(n)?'Por definir':'$'+n.toLocaleString('es-CL',{maximumFractionDigits:0})}
  function fday(v){return v?new Date(v).toLocaleDateString('es-CL',{timeZone:'America/Santiago'}):''}
  function pct(v){return v==null?'Por definir':String(Number(v)).replace('.',',')+' %'}
  function stCls(s){return s==='paid'?'ok':s==='cancelled'?'bad':'warn'}
  var PLAN=null,LOADING=null;

  /* ---------- menú y sección ---------- */
  function ensureUi(){
    var after=$('sellerSalesMenu');
    if(after&&!$('sellerPlanMenu')){
      var b=document.createElement('button');b.id='sellerPlanMenu';b.type='button';b.textContent='Mi plan';b.style.display=after.style.display;
      b.addEventListener('click',showMyPlan);after.insertAdjacentElement('afterend',b);
    }
    var sales=$('salesSection');
    if(sales&&!$('planSection')){
      var s=document.createElement('section');s.className='profileData';s.id='planSection';s.style.display='none';
      s.innerHTML='<h2>Mi plan</h2><div id="planContent"></div>';sales.insertAdjacentElement('afterend',s);
    }
  }
  function isSeller(){var s=sess();return !!(s&&s.role==='seller')}
  function syncMenu(){ensureUi();var b=$('sellerPlanMenu');if(b)b.style.display=isSeller()?'block':'none'}

  function loadPlan(){
    var c=client();if(!c||!isSeller()){PLAN=null;return Promise.resolve(null)}
    if(LOADING)return LOADING;
    LOADING=c.rpc('get_my_plan').then(function(r){PLAN=r.error?{error:errMsg(r.error,'No pudimos cargar tu plan.')}:r.data;return PLAN},
      function(e){PLAN={error:errMsg(e,'No pudimos cargar tu plan.')};return PLAN}).then(function(v){LOADING=null;sponsorPrice();return v});
    return LOADING;
  }

  function planStatusLine(p){
    if(p.current)return '<span class="pmRxSt ok">'+esc(p.current.plan_name)+'</span> vigente hasta el <b>'+fday(p.current.ends_at)+'</b> ('+Number(p.current.days_left)+' días).'+
      (p.next?' Luego sigue '+esc(p.next.plan_name)+' hasta el '+fday(p.next.ends_at)+'.':'');
    return '<span class="pmRxSt '+(p.plan_required?'bad':'warn')+'">Sin plan activo</span>'+
      (p.plan_required?' Tus productos no se muestran en la tienda hasta que actives un plan.':'');
  }
  function howToPay(p){
    return p.payment_instructions?'<div class="pmPlanPay"><b>Cómo pagar</b><p>'+esc(p.payment_instructions).replace(/\n/g,'<br>')+'</p><p class="pmHint">Indica el código del cobro al pagar. Paw Mart lo marca como pagado cuando lo recibe.</p></div>':
      '<div class="pmPlanPay"><b>Cómo pagar</b><p>Paw Mart te contactará para coordinar el pago. Lo marca como pagado cuando lo recibe.</p></div>';
  }

  /* ---------- tarjeta corta en el panel del vendedor ---------- */
  async function renderPlanCard(){
    var panel=$('sellerPanel');if(!panel||!isSeller())return;
    var box=$('pmPlanCard');
    if(!box){box=document.createElement('section');box.id='pmPlanCard';box.className='pmVerifyCard';
      var anchor=$('pmVerifyCard')||panel.querySelector('h2');if(anchor)anchor.insertAdjacentElement('afterend',box);else panel.prepend(box)}
    var p=await loadPlan();
    if(!p||p.error){box.innerHTML=p&&p.error?'<p class="pmHint">'+esc(p.error)+'</p>':'';return}
    box.innerHTML='<div class="pmVerifyTop"><b>Mi plan</b></div><p>'+planStatusLine(p)+'</p>'+
      (Number(p.pending_total)>0?'<p class="pmHint">Tienes '+clp(p.pending_total)+' por pagar a Paw Mart.</p>':'')+
      '<button type="button" class="navbtn" id="pmPlanOpen">Ver Mi plan</button>';
    $('pmPlanOpen').addEventListener('click',showMyPlan);
  }

  /* ---------- sección «Mi plan» ---------- */
  function planCards(p){
    var blocked=!!p.pending;
    return '<div class="pmPlanGrid">'+(p.plans||[]).map(function(pl){
      var noPrice=pl.price==null;
      return '<div class="pmPlanCardItem"><b>'+esc(pl.name)+'</b><div class="pmPlanPrice">'+clp(pl.price)+(noPrice?'':'<small> / '+(pl.months===1?'mes':pl.months+' meses')+'</small>')+'</div>'+
        (pl.description?'<p>'+esc(pl.description)+'</p>':'')+
        '<button type="button" class="green" data-plan="'+esc(pl.code)+'" data-name="'+esc(pl.name)+'" data-price="'+esc(pl.price)+'"'+(noPrice||blocked?' disabled':'')+'>'+
        (noPrice?'Precio por definir':p.current?'Renovar con este plan':'Elegir este plan')+'</button></div>';
    }).join('')+'</div>'+(blocked?'<p class="pmHint">Ya tienes una solicitud esperando pago. Cancélala si quieres cambiar de plan.</p>':'')+
      (p.current?'<p class="pmHint">Si renuevas, el nuevo período empieza cuando termine el actual.</p>':'');
  }
  function chargesTable(list){
    if(!list||!list.length)return '<p class="pmHint">Aún no tienes cobros.</p>';
    return '<div class="pmPlanTable"><table><thead><tr><th>Código</th><th>Concepto</th><th>Monto</th><th>Estado</th><th>Fecha</th></tr></thead><tbody>'+
      list.map(function(c){return '<tr><td>'+esc(c.code)+'</td><td>'+esc(c.kind_label)+': '+esc(c.description)+'</td><td>'+clp(c.amount)+'</td><td><span class="pmRxSt '+stCls(c.status)+'">'+esc(c.status_label)+'</span></td><td>'+fday(c.paid_at||c.created_at)+'</td></tr>'}).join('')+
      '</tbody></table></div>';
  }
  function planHtml(p){
    if(!p)return '<p>Inicia sesión con tu cuenta de vendedor para ver tu plan.</p>';
    if(p.error)return '<p class="pmBad">'+esc(p.error)+'</p>';
    return '<div class="pmPlanBox"><p>'+planStatusLine(p)+'</p></div>'+
      (p.pending?'<div class="pmPlanBox pmPlanPending"><p><b>Solicitud esperando pago:</b> '+esc(p.pending.plan_name)+' · '+clp(p.pending.price)+(p.pending.charge_code?' · código <b>'+esc(p.pending.charge_code)+'</b>':'')+'</p>'+howToPay(p)+
        '<button type="button" class="navbtn" id="pmPlanCancel">Cancelar solicitud</button></div>':'')+
      '<h3>Planes</h3>'+planCards(p)+
      '<h3>Comisión y destacados</h3><ul class="pmPlanFacts"><li><b>Comisión por venta:</b> '+pct(p.commission_percent)+(p.commission_percent!=null?' del valor de tus productos en cada pedido pagado (sin el despacho).':'.')+'</li>'+
      '<li><b>Destacar un producto:</b> '+clp(p.featured_price_per_day)+(p.featured_price_per_day!=null?' por día.':'.')+' Lo pides más abajo en tu panel, en «Promocionar un producto en Paw Mart».</li></ul>'+
      '<h3>Mis cobros</h3>'+(Number(p.pending_total)>0?'<p>Por pagar: <b>'+clp(p.pending_total)+'</b></p>'+(p.pending?'':howToPay(p)):'')+chargesTable(p.charges);
  }
  async function showMyPlan(){
    ensureUi();var sec=$('planSection'),out=$('planContent');if(!sec||!out)return;
    sec.style.display='block';out.innerHTML='<p>Cargando…</p>';sec.scrollIntoView({behavior:'smooth',block:'start'});
    out.innerHTML=planHtml(await loadPlan());
  }
  window.showMyPlan=showMyPlan;

  document.addEventListener('click',async function(ev){
    var b=ev.target.closest('#planContent button[data-plan]');
    if(b){
      var name=b.dataset.name,price=Number(b.dataset.price);
      if(!confirm('Vas a solicitar el '+name+' por '+clp(price)+'.\nPaw Mart te indicará cómo pagar y activa el plan cuando confirme tu pago. Aquí no se cobra nada.\n¿Continuar?'))return;
      b.disabled=true;var r=await client().rpc('request_my_plan',{p_plan_code:b.dataset.plan});
      if(r.error){alert(errMsg(r.error,'No pudimos registrar tu solicitud.'));b.disabled=false;return}
      alert('Solicitud registrada. Código de cobro: '+r.data.charge_code+' por '+clp(r.data.amount)+'.');
      showMyPlan();renderPlanCard();return;
    }
    if(ev.target.closest('#pmPlanCancel')){
      if(!confirm('¿Cancelar tu solicitud de plan?'))return;
      var r2=await client().rpc('cancel_my_plan_request');
      alert(r2.error?errMsg(r2.error,'No pudimos cancelar.'):r2.data);showMyPlan();renderPlanCard();return;
    }
    var cb=ev.target.closest('button[data-sponsor-cancel]');
    if(cb){
      if(!confirm('¿Cancelar esta solicitud para destacar el producto?'))return;
      cb.disabled=true;var r3=await client().rpc('cancel_my_sponsorship_request',{p_id:cb.dataset.sponsorCancel});
      alert(r3.error?errMsg(r3.error,'No pudimos cancelar.'):r3.data);renderSponsorPanel();renderPlanCard();
    }
  });

  /* ---------- destacados con tarifa ---------- */
  function sponsorPrice(){
    var el=$('pmSponsorPrice'),dur=$('sponsorDuration');if(!el||!dur)return;
    var ppd=PLAN&&!PLAN.error?PLAN.featured_price_per_day:undefined,btn=document.querySelector('.sponsorForm button[type="submit"],.sponsorForm button:not([type])');
    if(ppd==null){el.textContent=PLAN?'Paw Mart aún no define la tarifa para destacar productos.':'';if(btn&&PLAN)btn.disabled=true;return}
    if(btn)btn.disabled=false;
    var d=Number(dur.value)||0;el.innerHTML='Total: <b>'+clp(ppd*d)+'</b> ('+d+' días × '+clp(ppd)+')';
  }
  function prepSponsorForm(){
    var dur=$('sponsorDuration');
    if(dur&&!dur.querySelector('option[value="30"]')){var o=document.createElement('option');o.value='30';o.textContent='30 días';dur.appendChild(o)}
    if(dur&&!dur.dataset.pmPrice){dur.dataset.pmPrice='1';dur.addEventListener('change',sponsorPrice)}
    var form=document.querySelector('.sponsorForm');
    if(form&&!$('pmSponsorPrice')){var p=document.createElement('p');p.id='pmSponsorPrice';p.className='pmHint';form.insertAdjacentElement('afterend',p)}
    var note=document.querySelector('#sellerSponsorPanel .sponsorNote');
    if(note)note.textContent='Al enviar la solicitud queda un cobro por pagar a Paw Mart. El destacado se activa cuando Paw Mart confirma tu pago y dura los días que elegiste. Puedes cancelarla mientras espera el pago. Este formulario no cobra nada.';
  }
  window.renderSponsorPanel=renderSponsorPanel=async function(){
    var select=$('sponsorProduct'),list=$('sponsorRequests');if(!select||!list)return;
    prepSponsorForm();
    var cache=typeof sellerProductsCache!=='undefined'?sellerProductsCache:[];
    var mine=cache.filter(function(p){return p.status==='Aprobado'}),selected=select.value;
    select.innerHTML='<option value="">Selecciona una publicación propia</option>'+mine.map(function(p){return '<option value="'+esc(p.id)+'">'+esc(p.name)+'</option>'}).join('');
    if(mine.some(function(p){return p.id===selected}))select.value=selected;
    if(!isSeller()||!client()){list.innerHTML='<b>Mis solicitudes</b><p class="sponsorNote">Todavía no has enviado solicitudes de promoción.</p>';return}
    if(!PLAN)await loadPlan();sponsorPrice();
    var r=await client().rpc('list_my_sponsorship_requests');if(r.error){console.error(r.error);return}
    var names={};cache.forEach(function(p){names[p.id]=p.name});
    var reqs=r.data||[];
    list.innerHTML='<b>Mis solicitudes</b>'+(reqs.length?reqs.map(function(q){
      var when=q.status_code==='active'&&q.starts_at?(q.live?' · hasta el '+fday(q.ends_at):new Date(q.starts_at)>new Date()?' · desde el '+fday(q.starts_at):''):'';
      return '<div class="sponsorRequest"><span>'+esc(names[q.product_id]||'Producto')+' · '+q.days+' días'+(q.price!=null?' · '+clp(q.price):'')+(q.charge_code&&q.status_code==='pending'?' · código '+esc(q.charge_code):'')+when+'</span>'+
        '<span><span class="sponsorStatus">'+esc(q.status)+'</span>'+(q.status_code==='pending'?' <button type="button" class="navbtn" data-sponsor-cancel="'+esc(q.id)+'">Cancelar</button>':'')+'</span></div>'}).join(''):'<p class="sponsorNote">Todavía no has enviado solicitudes de promoción.</p>');
  };
  window.requestSponsoredCampaign=requestSponsoredCampaign=async function(e){
    e.preventDefault();if(typeof requireBackend==='function'&&!requireBackend())return;
    if(!isSeller()){alert('Ingresa con un perfil de vendedor para solicitar promoción.');return}
    var cache=typeof sellerProductsCache!=='undefined'?sellerProductsCache:[];
    var product=cache.find(function(p){return p.id===$('sponsorProduct').value&&p.status==='Aprobado'});
    if(!product){alert('Selecciona una de tus publicaciones aprobadas.');return}
    var days=Number($('sponsorDuration').value),ppd=PLAN&&PLAN.featured_price_per_day;
    if(ppd!=null&&!confirm('Vas a pedir destacar «'+product.name+'» por '+days+' días.\nTotal: '+clp(ppd*days)+'. Se activa cuando Paw Mart confirme tu pago. Aquí no se cobra nada.\n¿Continuar?'))return;
    var r=await client().rpc('request_sponsorship',{p_product_id:product.id,p_days:days});
    if(r.error){alert(errMsg(r.error,'No pudimos registrar la solicitud. Inténtalo nuevamente.'));return}
    PLAN=null;await loadPlan();renderSponsorPanel();renderPlanCard();
    alert('Solicitud registrada. Revisa «Mi plan» para ver el código del cobro y cómo pagar. No se ha realizado ningún cobro.');
  };

  /* ---------- enganches ---------- */
  if(typeof renderSeller==='function'){
    var baseRenderSeller=renderSeller;
    renderSeller=function(){var out=baseRenderSeller.apply(this,arguments);syncMenu();PLAN=null;renderPlanCard().catch(function(e){console.error(e)});return out};
  }
  if(typeof openMyProfile==='function'){
    var baseOpen=openMyProfile;
    openMyProfile=function(){var s=$('planSection');if(s)s.style.display='none';var out=baseOpen.apply(this,arguments);syncMenu();return out};
  }
  ensureUi();

  var css=document.createElement('style');
  css.textContent='.pmPlanGrid{display:grid;grid-template-columns:repeat(auto-fit,minmax(220px,1fr));gap:12px;margin:10px 0}'+
    '.pmPlanCardItem{border:1px solid #e2e8e3;border-radius:14px;padding:16px;background:#fff;display:flex;flex-direction:column;gap:8px}'+
    '.pmPlanCardItem p{margin:0;color:#53645a;font-size:13px}.pmPlanCardItem button{margin-top:auto}.pmPlanCardItem button:disabled{opacity:.55;cursor:not-allowed}'+
    '.pmPlanPrice{font-size:22px;font-weight:800;color:#06452f}.pmPlanPrice small{font-size:13px;font-weight:600;color:#5b6b62}'+
    '.pmPlanBox{border:1px solid #e2e8e3;border-radius:12px;padding:12px 14px;margin:8px 0;background:#fafcf9}.pmPlanPending{background:#fffaf0;border-color:#ead9b6}'+
    '.pmPlanPay{margin:8px 0}.pmPlanPay p{margin:4px 0}.pmPlanFacts{margin:6px 0 4px;padding-left:18px;line-height:1.6}'+
    '.pmPlanTable{overflow:auto}.pmPlanTable table{width:100%;border-collapse:collapse;font-size:13px;min-width:520px}.pmPlanTable th,.pmPlanTable td{text-align:left;padding:8px;border-bottom:1px solid #e8ece8}.pmPlanTable th{color:#597064;font-size:12px}';
  document.head.appendChild(css);
})();
