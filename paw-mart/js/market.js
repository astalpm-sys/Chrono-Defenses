/* Paw Mart: catálogo con especies, categorías editables, precios, orden,
   agotados con aviso, datos opcionales del producto y avisos de vencimiento
   para el vendedor. Se carga después del script principal de la tienda y
   reemplaza algunas de sus funciones. */
(function(){
  var CATALOG={species:['Perros','Gatos','Aves','Roedores','Conejos','Peces','Reptiles'],categories:[]};
  var esc=profileEscape;
  function $(id){return document.getElementById(id)}

  /* ---------- estilos ---------- */
  var css=document.createElement('style');
  css.textContent=
    '.pmRange{display:flex;gap:6px}.pmRange input{width:100%;min-width:0;padding:10px;border:1px solid #d8dfd9;border-radius:10px;background:#fff;font:inherit}'+
    '.product.soldOut .pic{opacity:.55}.product.soldOut .badge{background:#5b6770}'+
    '.product button.pmAlert{background:#fff;color:var(--g2);border:2px solid var(--g2)}'+
    '.product button.pmOwn{background:#e6ebe7;color:#56645b;cursor:not-allowed}'+
    '.pmExtra{font-size:12px;color:#445;margin:4px 0;line-height:1.35}.pmExtra a{color:var(--g2);font-weight:700}'+
    '.pmSpecies{border:1px solid #ddd;border-radius:8px;margin:5px;padding:8px 10px}.pmSpecies legend{font-size:13px;font-weight:700;padding:0 4px}'+
    '.pmNeedsFix{border-color:#c0392b!important;box-shadow:0 0 0 2px #c0392b33;background-color:#fff6f5}.pmFieldErr{display:block;color:#a12b1f;font-size:12px;font-weight:700;margin:-2px 5px 8px}fieldset .pmFieldErr{margin:6px 0 0}.pmFormProblem{color:#a12b1f;font-weight:700}.pmFormHint{color:#80551b;font-weight:700}#pmSpeciesWarn{margin:6px 0 2px;font-size:13px}'+
    '.pmSpecies label{display:inline-flex;align-items:center;gap:5px;margin:3px 10px 3px 0;font-size:14px}.pmSpecies input{margin:0!important;padding:0!important}'+
    '.pmSuggest{display:flex;flex-wrap:wrap;gap:6px;align-items:center;margin:2px 5px 8px;font-size:13px}.pmSuggest input{flex:1 1 180px}'+
    '.pmSuggest button{padding:9px 12px;border-radius:8px;background:#eaf2ec;color:var(--g2);font-weight:700}'+
    '.pmExtras{margin:5px;border:1px solid #ddd;border-radius:8px;padding:6px 10px}.pmExtras summary{cursor:pointer;font-weight:700;font-size:14px;padding:4px 0}'+
    '.pmNote{display:block;font-size:12px;margin-top:5px;padding:6px 8px;border-radius:8px}'+
    '.pmNote.bad{background:#fde8e8;color:#8a1f1f}.pmNote.warn{background:#fff2d8;color:#80551b}.pmNote.info{background:#e7f2e9;color:#1d5a3a}'+
    '.pmBanner{background:#fde8e8;color:#8a1f1f;border-radius:10px;padding:10px 12px;margin:8px 0;font-size:14px}'+
    '.pmAlertsList p{margin:6px 0}'+
    '.pmRxTag{display:inline-block;background:#eef2ff;color:#3730a3;border-radius:999px;padding:3px 10px;font-size:12px;font-weight:700;margin:2px 0 4px}'+
    '.pmRxCheck{display:flex;gap:8px;align-items:center;margin:5px;font-size:14px;font-weight:600}.pmRxCheck input{margin:0!important;width:auto!important}#pxRxHint{display:block;margin:0 5px 8px;font-size:12px;color:#556}';
  document.head.appendChild(css);

  /* ---------- filtros de la tienda ---------- */
  function setupFilters(){
    var legacy=$('category');if(legacy){legacy.value='';legacy.style.display='none'}
    var intro=document.querySelector('.categoryFilters .filterIntro p');
    if(intro)intro.textContent='Filtra por especie, categoría, precio, vencimiento y ciudad. Puedes combinar varios filtros.';
    var clear=document.querySelector('.categoryFilters .clearFilters');
    if(clear&&!$('priceMin')){
      var l1=document.createElement('label');l1.innerHTML='Precio (CLP)<span class="pmRange"><input id="priceMin" type="number" min="0" step="500" placeholder="Desde" oninput="render()"><input id="priceMax" type="number" min="0" step="500" placeholder="Hasta" oninput="render()"></span>';
      var l2=document.createElement('label');l2.innerHTML='Ordenar por<select id="sortBy" onchange="render()"><option value="">Destacados primero</option><option value="priceAsc">Menor precio</option><option value="priceDesc">Mayor precio</option><option value="discount">Mayor descuento</option><option value="expiry">Vence antes</option><option value="new">Más recientes</option></select>';
      var l3=document.createElement('label');l3.innerHTML='Disponibilidad<select id="stockFilter" onchange="render()"><option value="">Todos</option><option value="in">Con stock</option><option value="out">Agotados</option></select>';
      clear.parentNode.insertBefore(l1,clear);clear.parentNode.insertBefore(l2,clear);clear.parentNode.insertBefore(l3,clear);
    }
    var a=$('animalType'),t=$('productType');
    if(a){a.previousSibling&&a.previousSibling.nodeType===3&&(a.previousSibling.textContent='Especie');}
    if(t){t.previousSibling&&t.previousSibling.nodeType===3&&(t.previousSibling.textContent='Categoría');}
    fillFilterOptions();
  }
  function fillSelect(el,first,values,keep){
    if(!el)return;var cur=keep?el.value:'';
    el.innerHTML=(first?'<option value="">'+esc(first)+'</option>':'')+values.map(function(v){return '<option value="'+esc(v)+'">'+esc(v)+'</option>'}).join('');
    if(cur&&values.indexOf(cur)>=0)el.value=cur;
  }
  function fillFilterOptions(){
    fillSelect($('animalType'),'Todas las especies',CATALOG.species,true);
    if(CATALOG.categories.length)fillSelect($('productType'),'Todas las categorías',CATALOG.categories,true);
  }
  async function loadCatalogOptions(){
    if(!sb)return;
    var r=await sb.rpc('list_catalog_options');
    if(r.error){console.error(r.error);return}
    if(r.data){CATALOG.species=r.data.species||CATALOG.species;CATALOG.categories=r.data.categories||[]}
    fillFilterOptions();setupSellerForm();render();
  }
  window.loadCatalogOptions=loadCatalogOptions;

  /* ---------- productos ---------- */
  var baseMap=mapProduct;
  mapProduct=function(r){
    var p=baseMap(r);
    p.speciesList=Array.isArray(r.species_list)?r.species_list:(r.species?[r.species]:[]);
    p.species=p.speciesList.join(', ');
    p.sellerId=r.seller_id||null;p.sellerName=r.seller_name||'';
    p.packageSize=r.package_size||'';p.weight=r.weight||'';p.activeIngredient=r.active_ingredient||'';
    p.dose=r.dose||'';p.datasheet=r.datasheet_url||'';
    p.createdAt=r.created_at||r.updated_at||'';
    p.daysToExpiry=(r.days_to_expiry==null?null:Number(r.days_to_expiry));p.expired=!!r.expired;
    p.rx=!!r.requires_prescription;p.rxHidden=!!r.rx_hidden;
    return p;
  };
  function mySellerId(){var s=getSession();return s&&s.profile&&s.profile.seller_id||null}
  function isOwn(p){var id=mySellerId();return !!(id&&p.sellerId&&p.sellerId===id)}
  function extrasHtml(p){
    var parts=[];
    if(p.packageSize)parts.push('Presentación: '+esc(p.packageSize));
    if(p.weight)parts.push('Peso: '+esc(p.weight));
    if(p.activeIngredient)parts.push('Principio activo: '+esc(p.activeIngredient));
    if(p.dose)parts.push('Dosis: '+esc(p.dose));
    var h=parts.length?'<p class="pmExtra">'+parts.join(' · ')+'</p>':'';
    if(p.datasheet&&/^https:\/\//i.test(p.datasheet))h+='<p class="pmExtra"><a href="'+esc(p.datasheet)+'" target="_blank" rel="noopener noreferrer">Ver ficha técnica</a></p>';
    return h;
  }
  function cardHtml(p){
    var i=products.indexOf(p),off=discountPercent(p),sold=Number(p.stock)<1,own=isOwn(p);
    var badge=sold?'AGOTADO':(off>0?'-'+off+'%':'OFERTA');
    var btn=own?'<button class="pmOwn" type="button" disabled title="No puedes comprar tus propios productos">Es tu producto</button>':
      sold?'<button class="pmAlert" type="button" onclick="requestStockAlert(\''+esc(p.id)+'\')">Avísame cuando vuelva</button>':
      '<button onclick="addCart('+i+')">Agregar al carrito</button>';
    return '<article class="product'+(sold?' soldOut':'')+'"><span class="badge">'+badge+'</span>'+productPicBlock(p)+
      '<h3>'+esc(p.name)+'</h3>'+(p.rx?'<span class="pmRxTag" title="Al comprar se pide la receta. La revisa un médico veterinario antes del envío.">℞ Requiere receta veterinaria</span>':'')+'<p class="productMeta"><strong>Marca:</strong> '+esc(p.brand||'No especificada')+'</p>'+
      '<p class="productMeta">📍 '+esc(p.city||'Ciudad no indicada')+(p.sellerName?' · Vende '+esc(p.sellerName):'')+'</p>'+
      '<div class="price">'+money(p.price)+' <span class="old">'+money(p.old||p.price)+'</span></div>'+
      '<span class="expiry">Vence: '+esc(formatExp(p.exp))+' · '+expiryRemaining(p.exp)+'</span>'+
      '<p class="productMeta">'+esc(p.type||'')+' · '+esc(p.species||'Uso general')+(p.stage?' · '+esc(p.stage):'')+'</p>'+
      extrasHtml(p)+
      '<p class="productMeta">Lote: '+esc(p.lot)+' · '+(sold?'Sin stock por ahora':'Stock: '+Number(p.stock))+'</p>'+btn+'</article>';
  }
  render=function(){
    var brandEl=$('brandFilter');
    if(brandEl){var brands=[...new Set(products.map(function(p){return (p.brand||'').trim()}).filter(Boolean))].sort(function(a,b){return a.localeCompare(b,'es')});fillSelect(brandEl,'Todas las marcas',brands,true)}
    var cityEl=$('cityFilter');
    if(cityEl&&products.some(function(p){return p.id})){var cities=[...new Set(products.map(function(p){return (p.city||'').trim()}).filter(Boolean))].sort(function(a,b){return a.localeCompare(b,'es')});fillSelect(cityEl,'Todas las ciudades',cities,true)}
    function v(id){var e=$(id);return e?e.value:''}
    var q=normalizeSearch(v('search')),t=v('productType'),a=v('animalType'),st=v('lifeStage'),city=v('cityFilter'),brand=v('brandFilter'),
        expiry=v('expiryFilter'),discount=Number(v('discountFilter')||0),min=v('priceMin')===''?null:Number(v('priceMin')),
        max=v('priceMax')===''?null:Number(v('priceMax')),stock=v('stockFilter'),sort=v('sortBy'),legacy=v('category');
    var filtered=products.filter(function(p){
      var days=expiryDays(p.exp),off=discountPercent(p);
      var expiryMatch=!expiry||(expiry==='weeks'?days>=0&&days<=28:expiry==='1month'?days>28&&days<=60:expiry==='2months'?days>60&&days<=90:expiry==='3plus'?days>90:false);
      var searchable=[p.name,p.brand,p.city,p.cat,p.species,p.type,p.stage,p.lot,p.exp,p.activeIngredient,p.sellerName].map(normalizeSearch).join(' ');
      var sp=p.speciesList||[];
      return (!q||searchable.indexOf(q)>=0)&&(!legacy||p.cat===legacy)&&(!t||p.type===t)&&(!a||!sp.length||sp.indexOf(a)>=0)&&
        (!st||p.stage===st||p.stage==='Todas las etapas')&&(!city||p.city===city)&&(!brand||p.brand===brand)&&expiryMatch&&off>=discount&&
        (min==null||Number(p.price)>=min)&&(max==null||Number(p.price)<=max)&&
        (!stock||(stock==='in'?Number(p.stock)>0:Number(p.stock)<1));
    });
    var order=filtered.slice();
    if(sort){order.sort(function(x,y){
      if(sort==='priceAsc')return x.price-y.price;if(sort==='priceDesc')return y.price-x.price;
      if(sort==='discount')return discountPercent(y)-discountPercent(x);
      if(sort==='expiry')return (expiryDays(x.exp)||0)-(expiryDays(y.exp)||0);
      if(sort==='new')return String(y.createdAt).localeCompare(String(x.createdAt));return 0})}
    $('products').innerHTML=order.map(cardHtml).join('')||'<p>No encontramos productos con esos filtros. Prueba con otra combinación.</p>';
    var sold=filtered.filter(function(p){return Number(p.stock)<1}).length;
    $('filterSummary').textContent=filtered.length+' producto(s) encontrados'+(sold?' ('+sold+' agotado'+(sold>1?'s':'')+')':'');
    refreshOfferItems();
  };
  clearFilters=function(){
    ['search','category','productType','animalType','lifeStage','cityFilter','brandFilter','expiryFilter','discountFilter','priceMin','priceMax','sortBy','stockFilter'].forEach(function(id){var e=$(id);if(e)e.value=''});
    render();
  };
  var baseAddCart=addCart;
  addCart=function(i){
    var p=products[i];
    if(p&&isOwn(p)){alert('No puedes comprar tus propios productos. Puedes comprar productos de otros vendedores con esta misma cuenta.');return}
    return baseAddCart(i);
  };
  window.requestStockAlert=async function(id){
    if(!requireBackend())return;
    if(!getSession()){alert('Inicia sesión o crea tu cuenta y te avisaremos cuando este producto vuelva a tener stock.');openAccount();return}
    var r=await sb.rpc('request_stock_alert',{p_product_id:id});
    alert(r.error?friendlyError(r.error,'No pudimos guardar el aviso. Inténtalo nuevamente.'):r.data+' Lo verás en «Mi cuenta», en «Avisos de stock».');
  };

  /* ---------- avisos de stock en «Mi cuenta» ---------- */
  async function renderStockAlerts(){
    var host=$('buyerPanel');if(!host||!sb||!getSession())return;
    var box=$('pmStockAlerts');
    if(!box){box=document.createElement('section');box.id='pmStockAlerts';box.className='pmAlertsList';host.appendChild(box)}
    var r=await sb.rpc('list_my_stock_alerts');
    if(r.error){console.error(r.error);box.innerHTML='';return}
    var list=r.data||[];
    box.innerHTML=list.length?'<h3>Avisos de stock</h3>'+list.map(function(a){return '<p>'+(a.in_stock?'✅ <b>'+esc(a.product_name)+'</b> ya tiene stock. Búscalo en la tienda.':'⏳ '+esc(a.product_name)+': te avisaremos cuando vuelva.')+'</p>'}).join(''):'';
  }
  window.renderStockAlerts=renderStockAlerts;
  var baseOpenProfile=openMyProfile;
  openMyProfile=function(){var r=baseOpenProfile.apply(this,arguments);renderStockAlerts();return r};

  /* ---------- formulario del vendedor ---------- */
  function setupSellerForm(){
    var form=$('sellerProductForm');if(!form)return;form.noValidate=true;
    var pc=$('pc');if(pc){pc.style.display='none';pc.required=false}
    var fs=$('pmSpeciesBox');
    if(!fs&&pc){fs=document.createElement('fieldset');fs.id='pmSpeciesBox';fs.className='pmSpecies';pc.insertAdjacentElement('afterend',fs)}
    if(fs){var checked=selectedSpecies();fs.innerHTML='<legend>Especies (elige una o más)</legend>'+CATALOG.species.map(function(s){return '<label><input type="checkbox" name="pmSpecies" value="'+esc(s)+'"'+(checked.indexOf(s)>=0?' checked':'')+'> '+esc(s)+'</label>'}).join('')}
    var pt=$('pt');
    if(pt&&CATALOG.categories.length){var cur=pt.value;pt.innerHTML='<option value="">Elige una categoría</option>'+CATALOG.categories.map(function(c){return '<option value="'+esc(c)+'">'+esc(c)+'</option>'}).join('');pt.required=true;if(CATALOG.categories.indexOf(cur)>=0)pt.value=cur}
    if(pt&&!$('pmSuggest')){
      var d=document.createElement('div');d.id='pmSuggest';d.className='pmSuggest';
      d.innerHTML='<span>¿Falta una categoría?</span><input id="pmSuggestName" maxlength="60" placeholder="Nombre de la categoría"><button type="button" onclick="suggestCategory()">Sugerir</button><small id="pmSuggestMsg" aria-live="polite"></small>';
      pt.insertAdjacentElement('afterend',d);
    }
    var ps=$('ps');if(ps){ps.min='0';ps.placeholder='Unidades disponibles (0 = agotado)'}
    if(!$('pxRx')&&fs){
      var rx=document.createElement('div');
      rx.innerHTML='<label class="pmRxCheck"><input type="checkbox" id="pxRx"> Requiere receta médica veterinaria</label><small id="pxRxHint"></small>';
      fs.insertAdjacentElement('afterend',rx);
      if(window.pmRefreshRxHint)window.pmRefreshRxHint();
    }
    if(!$('pmExtras')){
      var anchor=$('pimg')?$('pimg').previousElementSibling:null;
      var det=document.createElement('details');det.id='pmExtras';det.className='pmExtras';
      det.innerHTML='<summary>Información adicional (opcional)</summary>'+
        '<input id="pxSize" maxlength="80" placeholder="Presentación (ej.: 10 comprimidos, 1 L)">'+
        '<input id="pxWeight" maxlength="40" placeholder="Peso o volumen (ej.: 3 kg)">'+
        '<input id="pxIngredient" maxlength="120" placeholder="Principio activo">'+
        '<input id="pxDose" maxlength="200" placeholder="Dosis recomendada">'+
        '<input id="pxSheet" type="url" maxlength="500" placeholder="Enlace a la ficha técnica (https://…)">';
      if(anchor)form.insertBefore(det,anchor);else form.appendChild(det);
    }
  }
  function selectedSpecies(){return Array.prototype.map.call(document.querySelectorAll('input[name="pmSpecies"]:checked'),function(x){return x.value})}
  window.suggestCategory=async function(){
    var inp=$('pmSuggestName'),msg=$('pmSuggestMsg');var name=(inp.value||'').trim();
    if(name.length<2){msg.textContent='Escribe el nombre de la categoría.';return}
    var r=await sb.rpc('suggest_category',{p_name:name});
    msg.textContent=r.error?friendlyError(r.error,'No pudimos enviar la sugerencia.'):r.data;
    if(!r.error)inp.value='';
  };
  /* ---------- campos que faltan, en rojo ---------- */
  function fieldBox(el){return el&&el.type==='checkbox'&&el.closest?(el.closest('fieldset')||el):el}
  function markField(el,text){
    el=fieldBox(el);if(!el)return;el.classList.add('pmNeedsFix');el.setAttribute('aria-invalid','true');
    var id=(el.id||'f')+'Err',m=document.getElementById(id);
    if(!m){m=document.createElement('small');m.id=id;m.className='pmFieldErr';m.setAttribute('aria-live','polite');
      if(el.tagName==='FIELDSET')el.appendChild(m);else el.insertAdjacentElement('afterend',m)}
    m.textContent=text||'Falta completar este campo.';
  }
  function clearField(el){
    el=fieldBox(el);if(!el)return;el.classList.remove('pmNeedsFix');el.removeAttribute('aria-invalid');
    var m=document.getElementById((el.id||'f')+'Err');if(m)m.remove();
  }
  window.pmMarkField=markField;window.pmClearField=clearField;
  function nativeMessage(el){var v=el.validity||{};
    if(v.valueMissing)return el.type==='checkbox'?'Debes marcar esta casilla.':el.tagName==='SELECT'?'Elige una opción.':'Falta completar este campo.';
    if(v.typeMismatch)return el.type==='email'?'Escribe un correo válido (ej.: nombre@correo.cl).':'Revisa el formato de este dato.';
    if(v.tooShort)return 'Debe tener al menos '+el.minLength+' caracteres.';
    if(v.rangeUnderflow)return 'Debe ser '+el.min+' o más.';
    return el.validationMessage||'Revisa este dato.'}
  // Cualquier formulario de la tienda: lo que falta queda en rojo con su aviso
  document.addEventListener('invalid',function(e){var el=e.target;if(el&&el.classList)markField(el,nativeMessage(el))},true);
  function recheck(e){var el=e.target;if(!el||!el.classList)return;var box=fieldBox(el);
    if(box&&box.classList&&box.classList.contains('pmNeedsFix')){
      if(box.id==='pmSpeciesBox'){if(selectedSpecies().length){clearField(box);var w=$('pmSpeciesWarn');if(w)w.remove()}return}
      if(el.checkValidity&&el.checkValidity()&&String(el.value||'').trim()!=='')clearField(el)}}
  document.addEventListener('input',recheck,true);document.addEventListener('change',recheck,true);
  var SELLER_FIELDS=[['pn','el nombre'],['pb','la marca'],['sellerCity','la ciudad'],['pt','la categoría'],['pp','el precio oferta'],['po','el precio normal'],['pe','la fecha de vencimiento'],['pl','el lote'],['ps','las unidades disponibles']];
  function checkSellerForm(){
    var missing=[],first=null,msg=$('sellerMessage');
    function bad(el,text,name){markField(el,text);if(name)missing.push(name);if(!first)first=fieldBox(el)}
    SELLER_FIELDS.forEach(function(f){var el=$(f[0]);if(!el)return;clearField(el);
      if(!String(el.value||'').trim())bad(el,'Falta completar este campo.',f[1]);
      else if(el.checkValidity&&!el.checkValidity())bad(el,nativeMessage(el),f[1])});
    var box=$('pmSpeciesBox');if(box){clearField(box);if(!selectedSpecies().length){var w0=$('pmSpeciesWarn');if(w0)w0.remove();bad(box,'Elige al menos una especie.','la especie')}}
    var price=+$('pp').value,old=+$('po').value,d=$('pe').value;
    if(price>0&&old>0&&old<=price)bad($('po'),'Debe ser mayor que el precio oferta.','');
    if(d&&expiryDays(d)<0)bad($('pe'),'No se puede enviar un producto vencido.','');
    var sheet=$('pxSheet');if(sheet){clearField(sheet);if(sheet.value.trim()&&!/^https:\/\//i.test(sheet.value.trim())){var det=$('pmExtras');if(det)det.open=true;bad(sheet,'El enlace debe empezar con https://','')}}
    var pimg=$('pimg');if(pimg){clearField(pimg);if(sellerPhotos.length<PRODUCT_PHOTO_MIN)bad(pimg,'Agrega al menos una foto.','al menos una foto');
      else if(sellerPhotos.length>PRODUCT_PHOTO_LIMIT)bad(pimg,'Puedes subir hasta '+PRODUCT_PHOTO_LIMIT+' fotos.','')}
    if(!first)return true;
    var text=missing.length?'Falta completar: '+missing.join(', ')+'. Lo marcamos en rojo.':'Revisa los datos marcados en rojo.';
    if(missing.length&&missing.length<SELLER_FIELDS.length&&document.querySelectorAll('#sellerProductForm .pmNeedsFix').length>missing.length)text+=' También hay datos por corregir.';
    formProblem(text,first);return false;
  }
  window.pmCheckSellerForm=checkSellerForm;
  function formProblem(text,el){
    var msg=$('sellerMessage');if(msg){msg.textContent=text;msg.className='pmFormProblem'}
    if(el){if(!el.classList.contains('pmNeedsFix'))el.classList.add('pmNeedsFix');if(el.scrollIntoView)el.scrollIntoView({behavior:'smooth',block:'center'});
      var f=el.matches&&el.matches('input,select')?el:el.querySelector&&el.querySelector('input,select');if(f&&f.focus)try{f.focus({preventScroll:true})}catch(x){f.focus()}}
  }
  window.pmFormProblem=formProblem;
  document.addEventListener('change',function(){var m=$('sellerMessage');if(m&&m.className==='pmFormProblem'&&!document.querySelector('#sellerProductForm .pmNeedsFix')){m.textContent='';m.className=''}});
  function photosChangedNote(){
    var id=$('sellerEditId'),msg=$('sellerMessage');if(!id||!id.value||!msg)return;
    var now=sellerPhotos.map(function(ph){return ph.url||'new'}).join('|'),before=(sellerPhotosOriginal||[]).join('|');
    if(now!==before){msg.textContent='Cambiaste las fotos. Presiona «Guardar y reenviar a revisión» para enviar el cambio a Paw Mart.';msg.className='pmFormHint'}
    else if(msg.className==='pmFormHint'){msg.textContent='';msg.className=''}
  }
  var baseResetForm=resetSellerProductForm;
  resetSellerProductForm=function(){var r=baseResetForm.apply(this,arguments);var w=$('pmSpeciesWarn');if(w)w.remove();
    Array.prototype.forEach.call(document.querySelectorAll('#sellerProductForm .pmNeedsFix'),function(x){clearField(x);x.classList.remove('pmNeedsFix')});
    var m=$('sellerMessage');if(m&&(m.className==='pmFormHint'||m.className==='pmFormProblem')){m.textContent='';m.className=''}return r};
  var baseRenderPhotos=renderPhotoPreview;
  renderPhotoPreview=function(){var r=baseRenderPhotos.apply(this,arguments);if(sellerPhotos.length&&$('pimg'))clearField($('pimg'));photosChangedNote();return r};
  addProduct=async function(e){
    e.preventDefault();if(!requireBackend())return;
    var session=getSession();if(!session||session.role!=='seller')return;
    var msg=$('sellerMessage'),d=$('pe').value,price=+$('pp').value,old=+$('po').value;
    if(msg)msg.className='';
    if(!checkSellerForm())return;
    var species=selectedSpecies(),type=$('pt').value,sheet=$('pxSheet').value.trim();
    var editId=$('sellerEditId').value;
    var row={name:$('pn').value.trim(),brand:$('pb').value.trim(),city:$('sellerCity').value.trim(),species:species,product_type:type,
      life_stage:$('pa').value,price:price,regular_price:old,expiry:d,lot:$('pl').value.trim(),stock:+$('ps').value,
      package_size:$('pxSize').value.trim(),weight:$('pxWeight').value.trim(),active_ingredient:$('pxIngredient').value.trim(),
      dose:$('pxDose').value.trim(),datasheet_url:sheet,requires_prescription:!!($('pxRx')&&$('pxRx').checked)};
    if(sellerPhotos.length<PRODUCT_PHOTO_MIN){msg.textContent=PRODUCT_PHOTO_MIN===1?'Agrega al menos una foto del producto.':'Agrega al menos '+PRODUCT_PHOTO_MIN+' fotos del producto.';return}
    if(sellerPhotos.length>PRODUCT_PHOTO_LIMIT){msg.textContent='Puedes subir hasta '+PRODUCT_PHOTO_LIMIT+' fotos por producto.';return}
    var uploaded=[],urls=[],toUpload=sellerPhotos.filter(function(ph){return ph.file}).length,done=0;
    for(var k=0;k<sellerPhotos.length;k++){var ph=sellerPhotos[k];if(ph.url){urls.push(ph.url);continue}
      done++;msg.textContent=toUpload>1?'Subiendo foto '+done+' de '+toUpload+'…':'Subiendo foto…';
      try{var up=await uploadProductImage(ph.file);uploaded.push(up.url);urls.push(up.url)}
      catch(err){uploaded.forEach(function(u){removeProductImage(u)});msg.textContent=(err&&err.userMessage)||'No pudimos subir una de las fotos. Inténtalo nuevamente.';return}}
    row.image_urls=urls;var previous=sellerPhotosOriginal.slice();msg.textContent='Enviando…';
    var res=await sb.rpc('save_my_product',{p_id:editId||null,p_product:row});
    if(res.error){uploaded.forEach(function(u){removeProductImage(u)});msg.textContent=friendlyError(res.error,'No pudimos enviar el producto. Inténtalo nuevamente.');return}
    previous.filter(function(u){return urls.indexOf(u)<0}).forEach(function(u){removeProductImage(u)});
    msg.textContent=editId?'Cambios enviados a revisión. El producto quedará pendiente de aprobación.':'Producto enviado a Paw Mart. Quedará pendiente de aprobación y no aparecerá en la tienda hasta ser aprobado.';
    resetSellerProductForm();renderSeller();loadProducts();
  };
  var baseEdit=editSellerProduct;
  editSellerProduct=function(id){
    baseEdit(id);var p=sellerProductsCache.find(function(x){return x.id===id});if(!p)return;
    var sp=p.speciesList||[];document.querySelectorAll('input[name="pmSpecies"]').forEach(function(c){c.checked=sp.indexOf(c.value)>=0});
    var oldW=$('pmSpeciesWarn');if(oldW)oldW.remove();var sbox=$('pmSpeciesBox');if(sbox)sbox.classList.remove('pmNeedsFix');
    if(!sp.length&&sbox){var w=document.createElement('p');w.id='pmSpeciesWarn';w.className='pmFormProblem';w.textContent='Este producto aún no tiene especie. Elige al menos una para poder guardar los cambios.';sbox.appendChild(w);sbox.classList.add('pmNeedsFix')}
    var pt=$('pt');if(pt&&p.type&&!Array.prototype.some.call(pt.options,function(o){return o.value===p.type})){var o=document.createElement('option');o.value=p.type;o.textContent=p.type+' (ya no está en la lista)';pt.appendChild(o)}
    if(pt)pt.value=p.type||'';
    $('pxSize').value=p.packageSize||'';$('pxWeight').value=p.weight||'';$('pxIngredient').value=p.activeIngredient||'';$('pxDose').value=p.dose||'';$('pxSheet').value=p.datasheet||'';
    if(p.packageSize||p.weight||p.activeIngredient||p.dose||p.datasheet)$('pmExtras').open=true;
    var rx=$('pxRx');if(rx){rx.checked=!!p.rx;if(window.pmRefreshRxHint)window.pmRefreshRxHint()}
  };

  /* ---------- avisos de vencimiento para el vendedor ---------- */
  function suggestedDiscount(days){return days<=15?50:days<=30?40:days<=60?25:0}
  function sellerNote(p){
    var days=p.daysToExpiry!=null?p.daysToExpiry:expiryDays(p.exp);
    if(p.expired||days<0)return '<span class="pmNote bad">Vencido: ya no se muestra en la tienda. Retíralo de tu stock.</span>';
    var sug=suggestedDiscount(days),off=discountPercent(p),out='';
    if(sug&&off<sug)out+='<span class="pmNote warn">Vence en '+days+' día'+(days===1?'':'s')+'. Te sugerimos un descuento de al menos '+sug+'% (hoy tiene '+off+'%). Si quieres, edítalo; el precio no cambia solo.</span>';
    if(p.rxHidden)out+='<span class="pmNote warn">Requiere receta: no se muestra en la tienda hasta que Paw Mart apruebe tu verificación con autorización sanitaria.</span>';
    else if(p.rx)out+='<span class="pmNote info">Requiere receta: el comprador sube la receta y se valida antes del envío.</span>';
    if(Number(p.stock)<1)out+='<span class="pmNote info">Agotado: se muestra en la tienda como agotado. Edítalo para reponer stock.</span>';
    return out;
  }
  var baseRenderSeller=renderSeller;
  renderSeller=async function(){
    await baseRenderSeller();
    var listEl=$('sellerProductList');if(!listEl||!sellerProductsCache.length)return;
    var rows=listEl.querySelectorAll('.sellerProductRow');
    sellerProductsCache.forEach(function(p,i){var row=rows[i];if(!row)return;var host=row.querySelector('.sellerRowMain > div');if(host)host.insertAdjacentHTML('beforeend',sellerNote(p))});
    var expired=sellerProductsCache.filter(function(p){return p.expired}).length;
    if(expired)listEl.insertAdjacentHTML('afterbegin','<div class="pmBanner">'+expired+' producto'+(expired>1?'s vencidos ya no se muestran':' vencido ya no se muestra')+' en la tienda.</div>');
  };

  /* Al entrar o salir de una cuenta se redibuja (para marcar «Es tu producto»). */
  var baseHeader=updateAccountHeader;
  updateAccountHeader=function(){var r=baseHeader.apply(this,arguments);try{render()}catch(e){console.error(e)}return r};

  /* ---------- inicio ---------- */
  setupFilters();setupSellerForm();render();
  loadCatalogOptions();
})();
