/* Paw Mart: reseñas de productos y tiendas, favoritos con aviso de baja de
   precio y bandeja de avisos (baja de precio, vuelta de stock, pedido
   recibido, respuestas a reseñas). Se carga después de los demás scripts
   de la tienda y solo agrega cosas: no cambia cómo se compra. */
(function(){
  'use strict';
  function $(id){return document.getElementById(id)}
  function esc(v){return String(v==null?'':v).replace(/[&<>"']/g,function(c){return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]})}
  function client(){return typeof sb!=='undefined'&&sb?sb:null}
  function sess(){return typeof getSession==='function'?getSession():null}
  function clp(n){return '$'+Math.round(Number(n)||0).toLocaleString('es-CL')}
  function fdate(v){return v?new Date(v).toLocaleDateString('es-CL',{day:'numeric',month:'short',year:'numeric'}):''}
  function errMsg(e,f){return typeof friendlyError==='function'?friendlyError(e,f):(f||'Ocurrió un problema.')}
  function stars(n){n=Math.round(Number(n)||0);var s='';for(var i=1;i<=5;i++)s+=i<=n?'★':'☆';return '<span class="pmStars" aria-label="'+n+' de 5 estrellas">'+s+'</span>'}
  function plural(n,a,b){return n+' '+(n===1?a:b)}

  var RATINGS={products:{},sellers:{}},FAVS={},UNREAD=0,LOADING_FAVS=null;

  /* ---------- estilos ---------- */
  var css=document.createElement('style');
  css.textContent=
    '.product{position:relative}.pmFav{position:absolute;top:10px;right:10px;z-index:3;width:38px;height:38px;border-radius:50%;border:1px solid #dfe6e1;background:#fff;color:#b4233c;font-size:20px;line-height:1;cursor:pointer;padding:0;box-shadow:0 2px 6px rgba(0,0,0,.08)}'+
    '.pmFav.on{background:#fdecef;border-color:#f3b9c4}.pmFav:focus-visible{outline:3px solid #f3b9c4}'+
    '.pmRate{display:flex;flex-wrap:wrap;gap:4px 10px;align-items:center;margin:4px 0 2px;font-size:13px}'+
    '.pmRate button{background:none;border:0;padding:0;color:#3d4b43;font:inherit;cursor:pointer;text-decoration:underline;text-underline-offset:2px}'+
    '.pmStars{color:#e0a100;letter-spacing:1px;font-size:14px}'+
    '.pmRvBox{max-width:620px}.pmRvHead{display:flex;gap:18px;align-items:center;flex-wrap:wrap;margin:8px 0 14px}.pmRvAvg{font-size:38px;font-weight:800;color:#06452f;line-height:1}'+
    '.pmRvBars{flex:1 1 220px;font-size:12px}.pmRvBars div{display:flex;align-items:center;gap:6px;margin:2px 0}.pmRvBars i{flex:1;height:8px;border-radius:4px;background:#eef1ee;overflow:hidden;display:block}.pmRvBars i b{display:block;height:100%;background:#e0a100}'+
    '.pmRvItem{border-top:1px solid #e8ece8;padding:10px 0}.pmRvItem p{margin:4px 0}.pmRvMeta{font-size:12px;color:#5b6b62}'+
    '.pmRvReply{background:#f4f8f5;border-left:3px solid #1d5a3a;padding:6px 10px;margin:6px 0 0;border-radius:6px;font-size:13px}'+
    '.pmVerified{display:inline-block;background:#e7f2e9;color:#1d5a3a;border-radius:999px;padding:1px 8px;font-size:11px;font-weight:700;margin-left:6px}'+
    '.pmRateBox{border:1px solid #e2e8e3;border-radius:12px;padding:10px 12px;margin:10px 0 4px;background:#fafcf9}.pmRateBox h4{margin:0 0 6px;font-size:15px}'+
    '.pmRateRow{border-top:1px dashed #dfe6e1;padding:8px 0}.pmRateRow:first-of-type{border-top:0}.pmRateRow textarea{width:100%;min-height:60px;margin:6px 0;padding:8px;border:1px solid #d8dfd9;border-radius:8px;font:inherit;box-sizing:border-box}'+
    '.pmStarPick{display:inline-flex;gap:2px}.pmStarPick button{background:none;border:0;padding:2px;font-size:24px;color:#c9ced0;cursor:pointer;line-height:1}.pmStarPick button.on{color:#e0a100}'+
    '.pmRowActs{display:flex;gap:8px;flex-wrap:wrap;align-items:center}.pmRowActs button{padding:8px 12px;border-radius:8px}'+
    '.pmTag{display:inline-block;border-radius:999px;padding:1px 8px;font-size:11px;font-weight:700;background:#eef2f7;color:#334155;margin-left:6px}.pmTag.warn{background:#fde8e8;color:#8a1f1f}'+
    '.pmFavItem{display:flex;gap:12px;align-items:flex-start;border:1px solid #e2e8e3;border-radius:12px;padding:10px;margin:8px 0;background:#fff}'+
    '.pmFavItem img,.pmFavItem .pmNoPic{width:70px;height:70px;object-fit:cover;border-radius:10px;background:#f1f4f2;flex:none;display:flex;align-items:center;justify-content:center;font-size:28px}'+
    '.pmFavItem p{margin:3px 0}.pmDrop{color:#1d5a3a;font-weight:700}.pmFavActs{display:flex;gap:8px;flex-wrap:wrap;margin-top:6px}.pmFavActs button{padding:7px 12px;border-radius:8px}'+
    '.pmNotice{border:1px solid #e2e8e3;border-radius:12px;padding:10px 12px;margin:8px 0;background:#fff}.pmNotice.unread{border-color:#9fc7ad;background:#f4faf5}.pmNotice p{margin:3px 0}'+
    '.pmNotice button{margin-top:4px}.pmBell{position:relative}.pmBell b{display:inline-block;min-width:18px;border-radius:9px;background:#b4233c;color:#fff;font-size:11px;padding:1px 5px;margin-left:4px}'+
    '.pmPrefs{border:1px solid #e2e8e3;border-radius:12px;padding:10px 12px;margin:14px 0;background:#fafcf9}.pmPrefs label{display:flex;gap:8px;align-items:center;margin:5px 0;font-size:14px}.pmPrefs input{width:auto!important;margin:0!important}'+
    '.pmMsg{font-size:13px;margin:6px 0;min-height:1em}';
  document.head.appendChild(css);

  /* ---------- datos ---------- */
  async function loadRatings(){
    var c=client();if(!c)return;
    var r=await c.rpc('list_rating_summaries');
    if(r.error){console.error(r.error);return}
    RATINGS=r.data||{products:{},sellers:{}};
    try{render()}catch(e){console.error(e)}
  }
  function loadFavs(){
    var c=client();if(!c||!sess()){FAVS={};return Promise.resolve([])}
    if(LOADING_FAVS)return LOADING_FAVS;
    LOADING_FAVS=c.rpc('list_my_favorites').then(function(r){
      LOADING_FAVS=null;if(r.error){console.error(r.error);return []}
      FAVS={};(r.data||[]).forEach(function(f){FAVS[f.product_id]=f});return r.data||[];
    },function(e){LOADING_FAVS=null;console.error(e);return []});
    return LOADING_FAVS;
  }
  async function loadUnread(){
    var c=client();if(!c||!sess()){UNREAD=0;paintBell();return}
    var r=await c.rpc('list_my_notifications',{p_limit:1});
    if(r.error){console.error(r.error);return}
    UNREAD=Number(r.data&&r.data.unread)||0;paintBell();
  }

  /* ---------- tarjetas de la tienda: corazón y estrellas ---------- */
  var basePic=window.productPicBlock;
  if(typeof basePic==='function'){
    window.productPicBlock=function(p){
      var out=basePic.apply(this,arguments);
      if(!p||!p.id)return out;
      var on=!!FAVS[p.id],pr=RATINGS.products&&RATINGS.products[p.id],sr=p.sellerId&&RATINGS.sellers&&RATINGS.sellers[p.sellerId];
      var heart='<button type="button" class="pmFav'+(on?' on':'')+'" data-fav="'+esc(p.id)+'" aria-pressed="'+on+'" aria-label="'+(on?'Quitar de favoritos':'Guardar en favoritos')+'" title="'+(on?'Quitar de favoritos':'Guardar en favoritos')+'">'+(on?'♥':'♡')+'</button>';
      var rate='';
      if(pr&&pr.count)rate+='<button type="button" data-rv-kind="product" data-rv-id="'+esc(p.id)+'" data-rv-name="'+esc(p.name)+'">'+stars(pr.average)+' '+esc(String(pr.average).replace('.',','))+' ('+plural(Number(pr.count),'reseña','reseñas')+')</button>';
      if(sr&&sr.count)rate+='<button type="button" data-rv-kind="seller" data-rv-id="'+esc(p.sellerId)+'" data-rv-name="'+esc(p.sellerName||'la tienda')+'">Tienda ★ '+esc(String(sr.average).replace('.',','))+' ('+Number(sr.count)+')</button>';
      return heart+out+(rate?'<div class="pmRate">'+rate+'</div>':'');
    };
  }

  async function toggleFav(id,btn){
    if(typeof requireBackend==='function'&&!requireBackend())return;
    if(!sess()){alert('Inicia sesión o crea tu cuenta para guardar favoritos y saber cuando bajen de precio.');if(typeof openAccount==='function')openAccount();return}
    if(btn)btn.disabled=true;
    var r=await client().rpc('toggle_favorite',{p_product_id:id});
    if(btn)btn.disabled=false;
    if(r.error){alert(errMsg(r.error,'No pudimos guardar el favorito. Inténtalo nuevamente.'));return}
    if(r.data&&r.data.favorite)FAVS[id]={product_id:id,notify_price:true};else delete FAVS[id];
    document.querySelectorAll('.pmFav[data-fav="'+id+'"]').forEach(function(b){
      var on=!!FAVS[id];b.classList.toggle('on',on);b.textContent=on?'♥':'♡';b.setAttribute('aria-pressed',on);
      b.setAttribute('aria-label',on?'Quitar de favoritos':'Guardar en favoritos');b.title=b.getAttribute('aria-label');
    });
    if($('pmFavSection')&&$('pmFavSection').style.display!=='none')showFavorites();
  }
  window.pmToggleFavorite=toggleFav;

  /* ---------- ventana de reseñas ---------- */
  function buildReviewsModal(){
    if($('pmReviews'))return;
    var m=document.createElement('div');m.className='modal';m.id='pmReviews';
    m.innerHTML='<div class="box pmRvBox" role="dialog" aria-labelledby="pmRvTitle"><button class="close" type="button" aria-label="Cerrar">×</button><h2 id="pmRvTitle">Reseñas</h2><div id="pmRvBody"></div></div>';
    document.body.appendChild(m);
    m.querySelector('.close').addEventListener('click',function(){closeModal('pmReviews')});
    m.addEventListener('click',function(e){if(e.target===m)closeModal('pmReviews')});
  }
  async function openReviews(kind,id,name,offset){
    buildReviewsModal();
    var body=$('pmRvBody');offset=offset||0;
    $('pmRvTitle').textContent=(kind==='seller'?'Opiniones sobre ':'Reseñas de ')+name;
    if(!offset)body.innerHTML='<p>Cargando…</p>';
    $('pmReviews').classList.add('show');
    var r=await client().rpc('list_reviews',{p_kind:kind,p_target:id,p_limit:20,p_offset:offset});
    if(r.error){body.innerHTML='<p>'+esc(errMsg(r.error,'No pudimos cargar las reseñas.'))+'</p>';return}
    var d=r.data||{},s=d.summary||{},items=d.items||[],count=Number(s.count)||0;
    var list=items.map(function(x){
      return '<div class="pmRvItem"><p>'+stars(x.rating)+' <b>'+esc(x.author)+'</b>'+(x.verified?'<span class="pmVerified">Compra verificada</span>':'')+'</p>'+
        (x.comment?'<p>'+esc(x.comment)+'</p>':'')+'<p class="pmRvMeta">'+fdate(x.created_at)+(x.edited?' · editada':'')+'</p>'+
        (x.seller_reply?'<div class="pmRvReply"><b>Respuesta de '+esc(x.seller_name||'la tienda')+':</b> '+esc(x.seller_reply)+'</div>':'')+'</div>'}).join('');
    var more=items.length===20?'<button type="button" class="navbtn" id="pmRvMore">Ver más reseñas</button>':'';
    if(offset){var old=$('pmRvMore');if(old)old.remove();body.insertAdjacentHTML('beforeend',list+more)}
    else{
      var bars=[5,4,3,2,1].map(function(n){var c=Number((s.stars||[])[n-1])||0;return '<div><span>'+n+' ★</span><i><b style="width:'+(count?Math.round(c*100/count):0)+'%"></b></i><span>'+c+'</span></div>'}).join('');
      body.innerHTML=count?'<div class="pmRvHead"><div><div class="pmRvAvg">'+esc(String(s.average).replace('.',','))+'</div>'+stars(s.average)+'<div class="pmRvMeta">'+plural(count,'reseña','reseñas')+'</div></div><div class="pmRvBars">'+bars+'</div></div>'+list+more:
        '<p>Todavía no hay reseñas.</p>';
      body.insertAdjacentHTML('beforeend','<p class="pmRvMeta">Solo pueden opinar personas que compraron y recibieron su pedido en Paw Mart.</p>');
    }
    var mb=$('pmRvMore');if(mb)mb.addEventListener('click',function(){openReviews(kind,id,name,offset+20)});
  }
  window.pmOpenReviews=openReviews;

  document.addEventListener('click',function(e){
    var f=e.target.closest('.pmFav[data-fav]');
    if(f){e.preventDefault();e.stopPropagation();toggleFav(f.getAttribute('data-fav'),f);return}
    var rv=e.target.closest('[data-rv-kind]');
    if(rv){e.preventDefault();openReviews(rv.getAttribute('data-rv-kind'),rv.getAttribute('data-rv-id'),rv.getAttribute('data-rv-name'))}
  },true);

  /* ---------- Mi cuenta: menú y secciones ---------- */
  function ensureUi(){
    var orders=document.querySelector('.side button[onclick="showMyOrders()"]');
    if(orders&&!$('pmFavMenu')){
      var b1=document.createElement('button');b1.id='pmFavMenu';b1.type='button';b1.textContent='Mis favoritos';b1.addEventListener('click',showFavorites);
      var b2=document.createElement('button');b2.id='pmNotifMenu';b2.type='button';b2.textContent='Mis avisos';b2.addEventListener('click',showNotices);
      orders.insertAdjacentElement('afterend',b2);orders.insertAdjacentElement('afterend',b1);
    }
    var sales=$('sellerPlanMenu')||$('sellerSalesMenu');
    if(sales&&!$('pmSellerRevMenu')){
      var b3=document.createElement('button');b3.id='pmSellerRevMenu';b3.type='button';b3.textContent='Reseñas';b3.style.display='none';b3.addEventListener('click',showSellerReviews);
      sales.insertAdjacentElement('afterend',b3);
    }
    var anchor=$('ordersSection');
    [['pmFavSection','Mis favoritos','pmFavContent'],['pmNotifSection','Mis avisos','pmNotifContent'],['pmSellerRevSection','Reseñas de tu tienda','pmSellerRevContent']].forEach(function(x){
      if(anchor&&!$(x[0])){var s=document.createElement('section');s.className='profileData';s.id=x[0];s.style.display='none';
        s.innerHTML='<h2>'+x[1]+'</h2><div id="'+x[2]+'"></div>';anchor.insertAdjacentElement('afterend',s);anchor=s}
    });
  }
  function hideMine(){['pmFavSection','pmNotifSection','pmSellerRevSection'].forEach(function(id){var s=$(id);if(s)s.style.display='none'})}
  function syncMenu(){ensureUi();var s=sess(),b=$('pmSellerRevMenu');if(b)b.style.display=s&&s.role==='seller'?'block':'none'}
  function openSection(id){
    if(!$('dashboard')||!$('dashboard').classList.contains('show')){if(typeof openMyProfile==='function')openMyProfile()}
    ensureUi();var s=$(id);if(s){s.style.display='block';s.scrollIntoView({behavior:'smooth',block:'start'})}return s;
  }

  async function showFavorites(){
    var s=openSection('pmFavSection'),out=$('pmFavContent');if(!s||!out)return;
    if(!sess()||!client()){out.innerHTML='<p>Inicia sesión para ver tus favoritos.</p>';return}
    out.innerHTML='<p>Cargando…</p>';
    var list=await loadFavs();
    if(!list.length){out.innerHTML='<p>Aún no guardas favoritos. Toca el ♡ de un producto en la tienda y te avisaremos si baja de precio.</p>';return}
    out.innerHTML='<p class="pmRvMeta">Te avisamos en «Mis avisos» cuando un favorito baja de precio.</p>'+list.map(function(f){
      var drop=Number(f.saved_price)-Number(f.price),idx=(typeof products!=='undefined'?products.findIndex(function(p){return p.id===f.product_id}):-1);
      var sold=Number(f.stock)<1,status=!f.available?'<span class="pmTag warn">No disponible por ahora</span>':sold?'<span class="pmTag">Agotado</span>':'';
      var buy=f.available&&!sold&&idx>=0?'<button type="button" class="green" data-fav-buy="'+idx+'">Agregar al carrito</button>':
        f.available&&sold?'<button type="button" class="navbtn" data-fav-alert="'+esc(f.product_id)+'">Avísame cuando vuelva</button>':'';
      return '<div class="pmFavItem">'+(f.image_url?'<img src="'+esc(f.image_url)+'" alt="">':'<span class="pmNoPic">🐾</span>')+'<div style="flex:1">'+
        '<p><b>'+esc(f.name)+'</b> '+status+'</p><p class="pmRvMeta">'+esc(f.brand||'')+(f.seller_name?' · Vende '+esc(f.seller_name):'')+'</p>'+
        '<p><b>'+clp(f.price)+'</b>'+(drop>0?' <span class="pmDrop">Bajó '+clp(drop)+'</span>':'')+'</p>'+
        '<label class="pmRvMeta" style="display:flex;gap:6px;align-items:center"><input type="checkbox" data-fav-notice="'+esc(f.product_id)+'"'+(f.notify_price?' checked':'')+' style="width:auto;margin:0"> Avisarme si baja de precio</label>'+
        '<div class="pmFavActs">'+buy+'<button type="button" class="navbtn" data-fav-remove="'+esc(f.product_id)+'">Quitar</button></div><p class="pmMsg" aria-live="polite"></p></div></div>'}).join('');
  }
  window.showMyFavorites=showFavorites;
  document.addEventListener('click',async function(e){
    var b=e.target.closest('[data-fav-buy],[data-fav-alert],[data-fav-remove]');if(!b||!$('pmFavContent')||!$('pmFavContent').contains(b))return;
    if(b.hasAttribute('data-fav-buy')){addCart(Number(b.getAttribute('data-fav-buy')));return}
    if(b.hasAttribute('data-fav-alert')){if(window.requestStockAlert)window.requestStockAlert(b.getAttribute('data-fav-alert'));return}
    toggleFav(b.getAttribute('data-fav-remove'),b);
  });
  document.addEventListener('change',async function(e){
    var c=e.target.closest('[data-fav-notice]');if(!c)return;
    var msg=c.closest('.pmFavItem').querySelector('.pmMsg');
    var r=await client().rpc('set_favorite_notice',{p_product_id:c.getAttribute('data-fav-notice'),p_on:c.checked});
    if(r.error){c.checked=!c.checked;msg.textContent=errMsg(r.error,'No pudimos guardar el cambio.');return}
    msg.textContent=r.data||'';
  });

  /* ---------- Mis avisos ---------- */
  var PREF_LABELS=[['email_price_drop','Cuando un favorito baja de precio'],['email_back_in_stock','Cuando un producto agotado vuelve'],
    ['email_orders','Cuando recibes un pedido'],['email_reviews','Respuestas y novedades de reseñas']];
  async function showNotices(){
    var s=openSection('pmNotifSection'),out=$('pmNotifContent');if(!s||!out)return;
    if(!sess()||!client()){out.innerHTML='<p>Inicia sesión para ver tus avisos.</p>';return}
    out.innerHTML='<p>Cargando…</p>';
    var all=await Promise.all([client().rpc('list_my_notifications',{p_limit:50}),client().rpc('get_my_notification_settings')]);
    if(all[0].error){out.innerHTML='<p>'+esc(errMsg(all[0].error,'No pudimos cargar tus avisos.'))+'</p>';return}
    var d=all[0].data||{},items=d.items||[],pref=all[1].error?null:all[1].data;
    UNREAD=Number(d.unread)||0;paintBell();
    out.innerHTML=(UNREAD?'<button type="button" class="navbtn" id="pmReadAll">Marcar todo como leído</button>':'')+
      (items.length?items.map(function(n){
        return '<div class="pmNotice'+(n.read?'':' unread')+'" data-nid="'+esc(n.id)+'"><p><b>'+esc(n.title)+'</b>'+(n.read?'':' <span class="pmTag">Nuevo</span>')+'</p>'+
          (n.body?'<p>'+esc(n.body)+'</p>':'')+'<p class="pmRvMeta">'+fdate(n.created_at)+'</p>'+
          (n.product_id&&n.kind!=='review_hidden'?'<button type="button" class="navbtn" data-go-product="'+esc(n.product_id)+'">Ver producto</button> ':'')+
          (n.order_code||n.kind==='review_reply'||n.kind==='review_hidden'?'<button type="button" class="navbtn" data-go-orders="1">Ir a «Mis pedidos»</button> ':'')+
          (n.kind==='new_review'?'<button type="button" class="navbtn" data-go-sellerrev="1">Ver y responder</button>':'')+'</div>'}).join(''):
        '<p>No tienes avisos todavía. Aquí verás cuando un favorito baje de precio, cuando vuelva un producto agotado y cuando recibas tus pedidos.</p>')+
      (pref?'<div class="pmPrefs"><b>Avisos por correo</b><p class="pmRvMeta">Por ahora los avisos se ven aquí y en la campana 🔔. Cuando Paw Mart active el envío de correos, te llegarán los que marques.</p>'+
        PREF_LABELS.map(function(p){return '<label><input type="checkbox" data-pref="'+p[0]+'"'+(pref[p[0]]?' checked':'')+'> '+p[1]+'</label>'}).join('')+
        '<button type="button" class="navbtn" id="pmPrefSave">Guardar preferencias</button><p class="pmMsg" id="pmPrefMsg" aria-live="polite"></p></div>':'');
    var ra=$('pmReadAll');if(ra)ra.addEventListener('click',async function(){ra.disabled=true;var r=await client().rpc('mark_my_notifications_read',{p_ids:null});if(r.error){ra.disabled=false;alert(errMsg(r.error));return}showNotices()});
    var ps=$('pmPrefSave');if(ps)ps.addEventListener('click',async function(){
      var p={};out.querySelectorAll('[data-pref]').forEach(function(c){p[c.getAttribute('data-pref')]=c.checked});
      var r=await client().rpc('save_my_notification_settings',{p:p});$('pmPrefMsg').textContent=r.error?errMsg(r.error,'No pudimos guardar.'):r.data;
    });
    var unreadIds=items.filter(function(n){return !n.read}).map(function(n){return n.id});
    if(unreadIds.length)setTimeout(function(){client().rpc('mark_my_notifications_read',{p_ids:unreadIds}).then(function(r){if(!r.error){UNREAD=Math.max(0,UNREAD-unreadIds.length);paintBell()}})},4000);
  }
  window.showMyNotices=showNotices;
  document.addEventListener('click',function(e){
    var b=e.target.closest('[data-go-product],[data-go-orders],[data-go-sellerrev]');if(!b||!$('pmNotifContent')||!$('pmNotifContent').contains(b))return;
    if(b.hasAttribute('data-go-orders')){showMyOrders();return}
    if(b.hasAttribute('data-go-sellerrev')){showSellerReviews();return}
    var id=b.getAttribute('data-go-product'),p=(typeof products!=='undefined'?products:[]).find(function(x){return x.id===id});
    if(typeof returnToStore==='function')returnToStore();
    var q=$('search');if(q&&p){q.value=p.name;render()}
    var t=$('products');if(t)t.scrollIntoView({behavior:'smooth',block:'start'});
    if(!p)alert('Este producto no está disponible en la tienda por ahora.');
  });

  /* ---------- campana en la cabecera ---------- */
  function paintBell(){
    var host=$('accountNav');if(!host)return;
    var b=$('pmBell');
    if(!sess()){if(b)b.remove();return}
    if(!b){b=document.createElement('button');b.id='pmBell';b.type='button';b.className='navbtn pmBell';b.addEventListener('click',showNotices);
      var prof=host.querySelector('.profileNav');if(prof)prof.insertAdjacentElement('beforebegin',b);else host.appendChild(b)}
    b.innerHTML='🔔'+(UNREAD?'<b>'+(UNREAD>99?'99+':UNREAD)+'</b>':'');
    b.setAttribute('aria-label',UNREAD?'Avisos: '+UNREAD+' sin leer':'Avisos');b.title=b.getAttribute('aria-label');
  }
  if(typeof updateAccountHeader==='function'){
    var baseHeader=updateAccountHeader,lastUser=null;
    updateAccountHeader=function(){
      var out=baseHeader.apply(this,arguments),s=sess(),uid=s&&(s.id||s.email)||null;
      paintBell();
      if(uid!==lastUser){lastUser=uid;FAVS={};
        if(uid){loadFavs().then(function(){try{render()}catch(e){console.error(e)}});loadUnread()}
        else{UNREAD=0;try{render()}catch(e){console.error(e)}}}
      return out;
    };
  }
  setInterval(function(){if(document.visibilityState==='visible'&&sess())loadUnread()},120000);

  /* ---------- Mis pedidos: calificar ---------- */
  function articleFor(root,code){var found=null;root.querySelectorAll('.profileCase').forEach(function(a){var b=a.querySelector('.profileCaseTop b');if(b&&b.textContent.trim()===code)found=a});return found}
  function starPick(val){var h='<span class="pmStarPick" role="radiogroup" aria-label="Estrellas">';for(var i=1;i<=5;i++)h+='<button type="button" role="radio" aria-checked="'+(i===val)+'" aria-label="'+i+' estrella'+(i>1?'s':'')+'" data-star="'+i+'" class="'+(i<=val?'on':'')+'">★</button>';return h+'</span>'}
  function rateRow(x){
    var rv=x.review,label=x.kind==='seller'?'Tienda':'Producto';
    var view=rv?'<p>'+stars(rv.rating)+(rv.comment?' '+esc(rv.comment):'')+(rv.status==='hidden'?'<span class="pmTag warn">Oculta por Paw Mart</span>':'')+'</p>'+
        (rv.status==='hidden'&&rv.hidden_reason?'<p class="pmRvMeta">Motivo: '+esc(rv.hidden_reason)+'</p>':'')+
        (rv.seller_reply?'<div class="pmRvReply"><b>Respuesta de la tienda:</b> '+esc(rv.seller_reply)+'</div>':''):'';
    return '<div class="pmRateRow" data-kind="'+esc(x.kind)+'" data-target="'+esc(x.target)+'" data-val="'+(rv?rv.rating:0)+'"'+(rv?' data-rid="'+esc(rv.id)+'"':'')+'>'+
      '<p><b>'+esc(x.name)+'</b> <span class="pmTag">'+label+'</span></p>'+view+
      '<div class="pmRateEdit"'+(rv?' style="display:none"':'')+'>'+starPick(rv?rv.rating:0)+
      '<textarea maxlength="1000" placeholder="'+(x.kind==='seller'?'¿Cómo fue la atención y el despacho? (opcional)':'¿Qué te pareció el producto? (opcional)')+'">'+esc(rv&&rv.comment||'')+'</textarea>'+
      '<div class="pmRowActs"><button type="button" class="green" data-rate-save="1">'+(rv?'Guardar cambios':'Publicar reseña')+'</button>'+(rv?'<button type="button" class="navbtn" data-rate-cancel="1">Cancelar</button>':'')+'</div></div>'+
      (rv?'<div class="pmRowActs"><button type="button" class="navbtn" data-rate-edit="1">Editar</button><button type="button" class="navbtn" data-rate-del="1">Borrar</button></div>':'')+
      '<p class="pmMsg" aria-live="polite"></p></div>';
  }
  async function decorateOrders(){
    var root=$('ordersContent'),c=client();if(!root||!c||!sess()||!root.querySelector('.profileCase'))return;
    var r=await c.rpc('list_my_reviewables');if(r.error){console.error(r.error);return}
    var by={};(r.data||[]).forEach(function(x){(by[x.code]=by[x.code]||[]).push(x)});
    Object.keys(by).forEach(function(code){
      var art=articleFor(root,code);if(!art)return;
      var old=art.querySelector('.pmRateBox');if(old)old.remove();
      var list=by[code],done=list.filter(function(x){return x.review}).length;
      var box=document.createElement('div');box.className='pmRateBox';
      box.innerHTML='<h4>'+(done===list.length?'Tus reseñas':'Califica tu compra')+'</h4><p class="pmRvMeta">Tu opinión se publica con tu nombre y la inicial de tu apellido.</p>'+list.map(rateRow).join('');
      art.appendChild(box);
    });
  }
  if(typeof window.showMyOrders==='function'){
    var baseOrders=window.showMyOrders;
    window.showMyOrders=async function(){
      hideMine();var out=await baseOrders.apply(this,arguments);
      try{await decorateOrders()}catch(e){console.error(e)}
      return out;
    };
    try{showMyOrders=window.showMyOrders}catch(e){}
  }
  document.addEventListener('click',async function(e){
    var row=e.target.closest('.pmRateRow');if(!row)return;
    var st=e.target.closest('[data-star]');
    if(st){var v=Number(st.getAttribute('data-star'));row.setAttribute('data-val',v);row.querySelectorAll('[data-star]').forEach(function(b){var n=Number(b.getAttribute('data-star'));b.classList.toggle('on',n<=v);b.setAttribute('aria-checked',n===v)});return}
    var msg=row.querySelector('.pmMsg'),edit=row.querySelector('.pmRateEdit');
    if(e.target.closest('[data-rate-edit]')){edit.style.display='block';return}
    if(e.target.closest('[data-rate-cancel]')){edit.style.display='none';return}
    if(e.target.closest('[data-rate-del]')){
      if(!confirm('¿Borrar tu reseña?'))return;
      var d=await client().rpc('delete_my_review',{p_id:row.getAttribute('data-rid')});
      if(d.error){msg.textContent=errMsg(d.error,'No pudimos borrar la reseña.');return}
      loadRatings();decorateOrders();return;
    }
    var save=e.target.closest('[data-rate-save]');
    if(save){
      var val=Number(row.getAttribute('data-val'))||0;if(!val){msg.textContent='Elige de 1 a 5 estrellas.';return}
      save.disabled=true;msg.textContent='Guardando…';
      var r=await client().rpc('save_my_review',{p_kind:row.getAttribute('data-kind'),p_target:row.getAttribute('data-target'),p_rating:val,p_comment:row.querySelector('textarea').value});
      save.disabled=false;
      if(r.error){msg.textContent=errMsg(r.error,'No pudimos guardar tu reseña.');return}
      var text=r.data&&r.data.message||'Listo.';
      await decorateOrders();loadRatings();
      var again=document.querySelector('.pmRateRow[data-kind="'+row.getAttribute('data-kind')+'"][data-target="'+row.getAttribute('data-target')+'"] .pmMsg');if(again)again.textContent=text;
    }
  });

  /* ---------- Vendedor: reseñas de su tienda ---------- */
  async function showSellerReviews(){
    var s=openSection('pmSellerRevSection'),out=$('pmSellerRevContent');if(!s||!out)return;
    out.innerHTML='<p>Cargando…</p>';
    var r=await client().rpc('list_my_seller_reviews');
    if(r.error){out.innerHTML='<p>'+esc(errMsg(r.error,'No pudimos cargar tus reseñas.'))+'</p>';return}
    var d=r.data||{},sm=d.summary||{},st=sm.store||{},pr=sm.products||{},items=d.items||[];
    out.innerHTML='<p>'+(Number(st.count)?'Tu tienda: '+stars(st.average)+' '+esc(String(st.average).replace('.',','))+' ('+plural(Number(st.count),'opinión','opiniones')+')':'Tu tienda aún no tiene opiniones.')+
      (Number(pr.count)?' · Tus productos: '+stars(pr.average)+' '+esc(String(pr.average).replace('.',','))+' ('+plural(Number(pr.count),'reseña','reseñas')+')':'')+'</p>'+
      '<p class="pmRvMeta">Puedes responder cada reseña una vez; tu respuesta se publica debajo y el comprador recibe un aviso. Si una reseña tiene insultos o datos personales, escríbenos desde el Centro de ayuda.</p>'+
      (items.length?items.map(function(x){
        return '<div class="pmRvItem" data-rid="'+esc(x.id)+'"><p>'+stars(x.rating)+' <b>'+esc(x.author)+'</b> · '+(x.kind==='seller'?'Tu tienda':esc(x.product_name||'Producto'))+
          (x.status==='hidden'?'<span class="pmTag warn">Oculta por Paw Mart</span>':'')+'</p>'+(x.comment?'<p>'+esc(x.comment)+'</p>':'')+
          '<p class="pmRvMeta">'+fdate(x.created_at)+'</p>'+
          (x.seller_reply?'<div class="pmRvReply"><b>Tu respuesta:</b> '+esc(x.seller_reply)+'</div>':'')+
          '<details><summary>'+(x.seller_reply?'Editar o quitar tu respuesta':'Responder')+'</summary><textarea maxlength="1000" style="width:100%;min-height:60px;margin:6px 0;box-sizing:border-box">'+esc(x.seller_reply||'')+'</textarea>'+
          '<div class="pmRowActs"><button type="button" class="green" data-reply-save="1">Publicar respuesta</button>'+(x.seller_reply?'<button type="button" class="navbtn" data-reply-del="1">Quitar respuesta</button>':'')+'</div></details><p class="pmMsg" aria-live="polite"></p></div>'}).join(''):
        '<p>Cuando tus compradores reciban sus pedidos podrán calificar tus productos y tu tienda.</p>');
  }
  window.showMySellerReviews=showSellerReviews;
  document.addEventListener('click',async function(e){
    var b=e.target.closest('[data-reply-save],[data-reply-del]');if(!b)return;
    var item=b.closest('.pmRvItem'),msg=item.querySelector('.pmMsg'),text=b.hasAttribute('data-reply-del')?'':item.querySelector('textarea').value;
    if(!b.hasAttribute('data-reply-del')&&!text.trim()){msg.textContent='Escribe tu respuesta.';return}
    b.disabled=true;
    var r=await client().rpc('seller_reply_review',{p_id:item.getAttribute('data-rid'),p_text:text});
    b.disabled=false;
    if(r.error){msg.textContent=errMsg(r.error,'No pudimos guardar tu respuesta.');return}
    await showSellerReviews();
  });

  /* ---------- enganches ---------- */
  if(typeof openMyProfile==='function'){
    var baseOpen=openMyProfile;
    openMyProfile=function(){hideMine();var out=baseOpen.apply(this,arguments);syncMenu();return out};
  }
  ['showMySales','showProfileData'].forEach(function(n){
    if(typeof window[n]==='function'){var base=window[n];window[n]=function(){hideMine();return base.apply(this,arguments)};try{if(n==='showMySales')showMySales=window[n];else showProfileData=window[n]}catch(e){}}
  });
  ensureUi();syncMenu();
  if(client())loadRatings();
})();
