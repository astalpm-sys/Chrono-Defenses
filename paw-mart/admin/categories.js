/* Paw Mart admin: página «Categorías» (lista editable y sugerencias de vendedores). */
(function(){
  titles.categories='Categorías';
  descriptions.categories='Edita la lista de categorías de la tienda y revisa las que sugieren los vendedores.';
  var CATS=null,CAT_MSG='';
  var ST={active:'Activa',pending:'Sugerida (en revisión)',rejected:'Rechazada',hidden:'Oculta'};
  var nav=document.querySelector('.navBtn[data-page="orders"]');
  if(nav&&!document.querySelector('.navBtn[data-page="categories"]')){
    var b=document.createElement('button');b.className='navBtn';b.dataset.page='categories';
    b.innerHTML='<span class="ico">☰</span><span class="navText">Categorías</span>';
    nav.insertAdjacentElement('afterend',b);
    b.addEventListener('click',function(){render('categories');loadCategories()});
  }
  var baseRender=render;
  render=function(key){
    if(key!=='categories')return baseRender(key);
    document.getElementById('crumbName').textContent=titles.categories;CURRENT=key;
    document.getElementById('pageContent').innerHTML=pageHead(key)+categoriesPage();
    document.querySelectorAll('.navBtn[data-page]').forEach(function(x){x.classList.toggle('active',x.dataset.page===key)});
  };
  function row(c){
    var opts=Object.keys(ST).map(function(k){return '<option value="'+k+'"'+(c.status===k?' selected':'')+'>'+ST[k]+'</option>'}).join('');
    return '<div class="catRow" data-id="'+esc(c.id)+'" style="display:flex;gap:8px;flex-wrap:wrap;align-items:center;padding:10px 0;border-top:1px solid var(--line)">'+
      '<input class="catName" value="'+esc(c.name)+'" maxlength="60" style="flex:1 1 200px;padding:8px;border:1px solid var(--line);border-radius:8px" aria-label="Nombre">'+
      '<select class="catStatus" style="padding:8px;border:1px solid var(--line);border-radius:8px" aria-label="Estado">'+opts+'</select>'+
      '<input class="catSort" type="number" value="'+Number(c.sort_order||0)+'" style="width:80px;padding:8px;border:1px solid var(--line);border-radius:8px" aria-label="Orden" title="Orden en la lista">'+
      '<button class="btnGhost" data-act="catsave">Guardar</button>'+
      '<small style="flex-basis:100%;color:#667">'+Number(c.products||0)+' producto(s)'+(c.suggested_by?' · sugerida por '+esc(c.suggested_by):'')+'</small></div>';
  }
  function categoriesPage(){
    if(!CATS)return '<section class="card"><div class="empty"><div class="emptyIcon">◷</div>Cargando categorías…</div></section>';
    var pend=CATS.filter(function(c){return c.status==='pending'}),rest=CATS.filter(function(c){return c.status!=='pending'});
    return (CAT_MSG?'<div class="notice"><span>ⓘ</span><div>'+esc(CAT_MSG)+'</div></div>':'')+
      '<section class="card"><h2>Sugerencias de vendedores ('+pend.length+')</h2><div class="cardSub">Cambia el estado a «Activa» para aprobarla o a «Rechazada». Puedes corregir el nombre antes de guardar.</div>'+
      (pend.length?pend.map(row).join(''):'<div class="empty"><div class="emptyIcon">✓</div>No hay sugerencias pendientes.</div>')+'</section>'+
      '<section class="card"><h2>Categorías de la tienda</h2><div class="cardSub">Las activas aparecen en los filtros y en el formulario del vendedor. Si cambias un nombre, los productos de esa categoría se actualizan solos. Una categoría oculta deja de ofrecerse, pero sus productos no se borran.</div>'+
      rest.map(row).join('')+
      '<div class="catRow" data-id="" style="display:flex;gap:8px;flex-wrap:wrap;align-items:center;padding:10px 0;border-top:1px solid var(--line)"><input class="catName" placeholder="Nueva categoría" maxlength="60" style="flex:1 1 200px;padding:8px;border:1px solid var(--line);border-radius:8px"><select class="catStatus" style="display:none"><option value="active" selected>Activa</option></select><input class="catSort" type="number" value="100" style="width:80px;padding:8px;border:1px solid var(--line);border-radius:8px" aria-label="Orden"><button class="btnGhost" data-act="catsave">Agregar</button></div>'+
      '</section><div class="reqActions"><button class="btnGhost" data-act="catreload">Actualizar</button></div>';
  }
  async function loadCategories(){
    if(!SB||!ADMIN)return;
    var r=await SB.rpc('admin_list_categories');
    if(r.error){CATS=[];CAT_MSG=friendly(r.error);}else{CATS=r.data||[];}
    if(CURRENT==='categories')render('categories');
  }
  window.loadCategories=loadCategories;
  document.addEventListener('click',async function(e){
    var b=e.target.closest('button[data-act="catsave"],button[data-act="catreload"]');if(!b)return;
    e.stopImmediatePropagation();
    if(b.dataset.act==='catreload'){CAT_MSG='';loadCategories();return}
    var r=b.closest('.catRow'),name=r.querySelector('.catName').value.trim();
    if(name.length<2){CAT_MSG='Escribe un nombre de al menos 2 letras.';render('categories');return}
    b.disabled=true;
    var res=await SB.rpc('admin_save_category',{p_id:r.dataset.id||null,p_name:name,p_status:r.querySelector('.catStatus').value,p_sort:Number(r.querySelector('.catSort').value)||0});
    CAT_MSG=res.error?friendly(res.error):'Categoría «'+name+'» guardada.';
    loadCategories();
  },true);
})();
