/* Paw Mart admin: «Reseñas». Las reseñas de productos y tiendas se publican
   al tiro; aquí Paw Mart las revisa y puede ocultar las que tengan insultos,
   datos personales o publicidad (con un motivo que ve el autor) o volver a
   publicarlas. Se carga después de revenue-admin.js. */
(function(){
  'use strict';
  titles.reviews='Reseñas';
  descriptions.reviews='Reseñas de productos y tiendas. Se publican apenas el comprador las escribe; puedes ocultar las que no correspondan y el autor recibe un aviso con el motivo.';
  var LIST=null,FILTER='all',MSG='',LOADING=false;
  function e(v){return esc(v)}
  function fd(v){return v?new Date(v).toLocaleDateString('es-CL',{day:'numeric',month:'short',year:'numeric'}):''}
  function stars(n){n=Number(n)||0;var s='';for(var i=1;i<=5;i++)s+=i<=n?'★':'☆';return '<span style="color:#e0a100;letter-spacing:1px">'+s+'</span>'}

  var after=document.querySelector('.navBtn[data-page="claims"]')||document.querySelector('.navBtn[data-page="support"]');
  if(after&&!document.querySelector('.navBtn[data-page="reviews"]')){
    var b=document.createElement('button');b.className='navBtn';b.dataset.page='reviews';
    b.innerHTML='<span class="ico">★</span><span class="navText">Reseñas</span>';
    after.insertAdjacentElement('afterend',b);
    b.addEventListener('click',function(){LIST=null;render('reviews')});
  }

  var baseRender=render;
  render=function(key){
    if(key!=='reviews')return baseRender(key);
    if(!LIST&&!LOADING&&SB&&ADMIN)setTimeout(load,0);
    document.getElementById('crumbName').textContent=titles.reviews;CURRENT='reviews';
    document.getElementById('pageContent').innerHTML=pageHead('reviews')+page();
    document.querySelectorAll('.navBtn[data-page]').forEach(function(x){x.classList.toggle('active',x.dataset.page==='reviews')});
  };

  async function load(){
    if(!SB||LOADING)return;LOADING=true;
    var r=await SB.rpc('admin_list_reviews',{p_filter:FILTER});LOADING=false;
    if(r.error){MSG=friendly(r.error);LIST=[]}else LIST=r.data||[];
    if(CURRENT==='reviews')render('reviews');
  }

  function card(x){
    var hidden=x.status==='hidden';
    return '<div class="reqCard"><h3>'+stars(x.rating)+' '+(x.kind==='seller'?'Tienda '+e(x.seller_name||''):e(x.product_name||'Producto'))+
      ' <span style="display:inline-block;border-radius:999px;padding:2px 10px;font-size:12px;font-weight:700;background:'+(hidden?'#fde8e8;color:#8a1f1f">Oculta':'#e7f2e9;color:#1d5a3a">Publicada')+'</span></h3>'+
      '<div class="reqMeta">'+e(x.author)+(x.order_code?' · Pedido '+e(x.order_code):'')+(x.kind==='product'&&x.seller_name?' · Vende '+e(x.seller_name):'')+' · '+fd(x.created_at)+(x.edited?' · editada':'')+'</div>'+
      (x.comment?'<p>'+e(x.comment)+'</p>':'<p style="color:#5b6b62">Sin comentario, solo estrellas.</p>')+
      (x.seller_reply?'<p style="background:#f4f8f5;border-left:3px solid #1d5a3a;padding:6px 10px;border-radius:6px"><b>Respuesta de la tienda:</b> '+e(x.seller_reply)+'</p>':'')+
      (hidden&&x.hidden_reason?'<p><b>Motivo para ocultarla:</b> '+e(x.hidden_reason)+'</p>':'')+
      '<div class="reqActions">'+(hidden?'<button class="btnOk" data-act="rvshow" data-id="'+e(x.id)+'">Volver a publicar</button>':
        '<button class="btnNo" data-act="rvhide" data-id="'+e(x.id)+'">Ocultar</button>')+'</div></div>';
  }
  function page(){
    var tabs=[['all','Todas'],['low','1 o 2 estrellas'],['hidden','Ocultas']].map(function(t){
      return '<button class="'+(FILTER===t[0]?'btnOk':'btnGhost')+'" data-act="rvfilter" data-f="'+t[0]+'">'+t[1]+'</button>'}).join(' ');
    var body=!LIST?'<div class="empty">Cargando reseñas…</div>':LIST.length?LIST.map(card).join(''):
      '<div class="empty">'+(FILTER==='hidden'?'No hay reseñas ocultas.':FILTER==='low'?'No hay reseñas publicadas con 1 o 2 estrellas.':'Todavía no hay reseñas. Los compradores pueden calificar cuando reciben su pedido.')+'</div>';
    return '<div class="card"><div class="reqActions" style="margin:0 0 10px">'+tabs+'</div>'+(MSG?'<div class="notice">'+e(MSG)+'</div>':'')+body+'</div>';
  }

  document.addEventListener('click',async function(ev){
    var b=ev.target.closest('button[data-act^="rv"]');if(!b||CURRENT!=='reviews')return;
    var act=b.dataset.act;
    if(act==='rvfilter'){FILTER=b.dataset.f;LIST=null;MSG='';render('reviews');return}
    var reason=null;
    if(act==='rvhide'){
      reason=prompt('¿Por qué ocultas esta reseña? El autor verá este motivo (por ejemplo: insultos, datos personales o publicidad).');
      if(reason===null)return;
      if(!reason.trim()){alert('Escribe un motivo para ocultarla.');return}
    }
    b.disabled=true;
    var r=await SB.rpc('admin_set_review_status',{p_id:b.dataset.id,p_status:act==='rvhide'?'hidden':'published',p_reason:reason});
    b.disabled=false;
    MSG=r.error?friendly(r.error):(r.data||'Listo.');
    if(!r.error)LIST=null;
    render('reviews');
  });
})();
