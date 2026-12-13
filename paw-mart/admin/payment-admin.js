/* Paw Mart admin: «Datos para transferencia».
   Arreglo provisorio hasta conectar Webpay: el superadministrador escribe los datos
   de su cuenta y sube el QR; el comprador los ve al pagar. También el costo del
   despacho en Talca. Se carga después de revenue-admin.js. */
(function(){
  'use strict';
  titles.payment='Datos para transferencia';
  descriptions.payment='Lo que ve el comprador al pagar: los datos de tu cuenta y tu QR. También el costo del despacho en Talca.';
  var PS=null,MSG='',BUSY=false,NEWQR=null;
  function e(v){return esc(v)}
  function qrUrl(path){if(!SB||!path)return '';try{return SB.storage.from('payment-qr').getPublicUrl(path).data.publicUrl}catch(x){return ''}}

  (function addNav(){
    if(document.querySelector('.navBtn[data-page="payment"]'))return;
    var after=document.querySelector('.navBtn[data-page="pricing"]')||document.querySelector('.navBtn[data-page="orders"]');if(!after)return;
    var b=document.createElement('button');b.className='navBtn';b.dataset.page='payment';
    b.innerHTML='<span class="ico">⇄</span><span class="navText">Datos para transferencia</span>';
    after.insertAdjacentElement('afterend',b);
    b.addEventListener('click',function(){MSG='';render('payment')});
  })();

  var baseRender=render;
  render=function(key){
    if(key!=='payment')return baseRender(key);
    CURRENT=key;document.getElementById('crumbName').textContent=titles[key];
    document.getElementById('pageContent').innerHTML=pageHead(key)+(MSG?'<div class="notice"><span>ⓘ</span><div>'+e(MSG)+'</div></div>':'')+page();
    document.querySelectorAll('.navBtn[data-page]').forEach(function(x){x.classList.toggle('active',x.dataset.page===key)});
    if(SB&&ADMIN&&!PS&&!BUSY)load();
  };

  async function load(){
    BUSY=true;
    try{var r=await SB.rpc('admin_get_payment_settings');if(r.error){PS={error:true};MSG='No se pudieron cargar los datos: '+friendly(r.error)}else PS=r.data||{}}
    catch(x){PS={error:true};MSG=friendly(x)}
    BUSY=false;if(CURRENT==='payment')render('payment');
  }

  function page(){
    if(!PS)return '<section class="card"><div class="empty"><div class="emptyIcon">◷</div>Cargando…</div></section>';
    if(PS.error)return '<section class="card"><div class="empty">No se pudieron cargar los datos para transferencia.</div></section>';
    var qr=NEWQR?NEWQR.preview:PS.qr_path?qrUrl(PS.qr_path):'';
    var comm=PS.commission_percent==null?'aún no está definida (puedes fijarla en «Tarifas y planes»)':String(Number(PS.commission_percent)).replace('.',',')+' %';
    return '<section class="card"><h2>Datos de tu cuenta</h2><div class="cardSub">El comprador ve este texto tal cual al registrar su pedido y en «Mis pedidos» mientras esté pendiente de pago. Escribe solo lo que quieras mostrar.</div>'+
      '<textarea id="pmTrDetails" maxlength="800" rows="6" style="width:100%;padding:11px;border:1px solid var(--line);border-radius:10px;font:inherit" placeholder="Ej.:\nTitular: …\nRUT: …\nCuenta: …\nCorreo: …">'+e(PS.transfer_details||'')+'</textarea>'+
      '<small class="pmHelp">Si lo dejas vacío y sin QR, el comprador verá: «Te enviaremos los datos para la transferencia por correo o teléfono».</small></section>'+
      '<section class="card"><h2>Código QR</h2><div class="cardSub">Imagen JPG, PNG o WebP de hasta 2 MB. Es pública: cualquiera que vaya a pagar la puede ver.</div>'+
      (qr?'<img src="'+e(qr)+'" alt="QR de pago" style="width:200px;max-width:100%;border:1px solid var(--line);border-radius:10px;display:block;margin:8px 0">':'<div class="empty" style="padding:14px">Aún no subes un QR.</div>')+
      '<div class="reqActions"><label class="btnGhost" style="cursor:pointer">'+(qr?'Cambiar QR':'Subir QR')+'<input id="pmQrFile" type="file" accept="image/jpeg,image/png,image/webp" style="display:none"></label>'+
      (qr?'<button class="btnNo" data-act="pmqrdel">Quitar QR</button>':'')+'</div>'+(NEWQR?'<small class="pmHelp">QR nuevo listo. Se publica cuando guardes.</small>':'')+'</section>'+
      '<section class="card"><h2>Despacho</h2><div class="reqGrid"><div class="field"><label for="pmFee">Costo del despacho en '+e(PS.delivery_commune||'Talca')+' (pesos)</label><input id="pmFee" inputmode="numeric" value="'+e(PS.delivery_fee==null?'':String(PS.delivery_fee))+'"><small class="pmHelp">Un solo cobro por pedido, aunque tenga productos de varias tiendas.</small></div>'+
      '<div><label><input type="checkbox" id="pmLocal"'+(PS.local_delivery?' checked':'')+'> Despacho en '+e(PS.delivery_commune||'Talca')+' por Paw Mart como única opción</label><small class="pmHelp" style="display:block">Si lo desmarcas, vuelve el despacho que define cada vendedor.</small></div></div>'+
      '<div class="cardSub" style="margin-top:8px">Al retirar en cada tienda, pagas el precio de venta menos la comisión de Paw Mart, que hoy '+(PS.commission_percent==null?'':'es ')+e(comm)+'. Cada pedido muestra cuánto pagar en cada tienda.</div></section>'+
      '<div class="reqActions"><button class="btnOk" data-act="pmpaysave">Guardar</button>'+(PS.updated_at?'<small style="color:var(--muted)">Último cambio: '+fdate(PS.updated_at)+'</small>':'')+'</div>';
  }

  var EXT={'image/jpeg':'jpg','image/png':'png','image/webp':'webp'};
  document.addEventListener('change',function(ev){
    if(!ev.target||ev.target.id!=='pmQrFile')return;
    var f=ev.target.files&&ev.target.files[0];if(!f)return;
    if(!EXT[f.type]){MSG='El QR debe ser JPG, PNG o WebP.';render('payment');return}
    if(f.size>2*1024*1024){MSG='El QR puede pesar hasta 2 MB.';render('payment');return}
    if(NEWQR&&NEWQR.preview)URL.revokeObjectURL(NEWQR.preview);
    NEWQR={file:f,preview:URL.createObjectURL(f)};MSG='';render('payment');
  });

  document.addEventListener('click',async function(ev){
    var b=ev.target.closest&&ev.target.closest('button[data-act="pmpaysave"],button[data-act="pmqrdel"]');if(!b)return;
    ev.stopImmediatePropagation();ev.preventDefault();
    if(b.dataset.act==='pmqrdel'){
      if(!confirm('¿Quitar el QR? El comprador dejará de verlo cuando guardes.'))return;
      NEWQR={remove:true,preview:''};PS.qr_path_pending_removal=true;MSG='El QR se quitará cuando guardes.';render('payment');return;
    }
    var details=document.getElementById('pmTrDetails').value,fee=document.getElementById('pmFee').value.replace(/[.\s$]/g,'').trim(),local=document.getElementById('pmLocal').checked;
    b.disabled=true;var oldQr=PS.qr_path||null,qrPath=oldQr,uploaded=null;
    try{
      if(NEWQR&&NEWQR.remove)qrPath=null;
      else if(NEWQR&&NEWQR.file){
        uploaded='qr-'+Date.now()+'.'+EXT[NEWQR.file.type];
        var up=await SB.storage.from('payment-qr').upload(uploaded,NEWQR.file,{contentType:NEWQR.file.type,upsert:false});
        if(up.error)throw up.error;qrPath=uploaded;
      }
      var r=await SB.rpc('admin_save_payment_settings',{p:{transfer_details:details,qr_path:qrPath,delivery_fee:fee,local_delivery:local}});
      if(r.error)throw r.error;
      if(oldQr&&oldQr!==qrPath)SB.storage.from('payment-qr').remove([oldQr]).catch(function(){});
      if(NEWQR&&NEWQR.preview)URL.revokeObjectURL(NEWQR.preview);
      PS=r.data;NEWQR=null;MSG='Guardado. El comprador ya ve estos datos al pagar.';
    }catch(x){
      if(uploaded)SB.storage.from('payment-qr').remove([uploaded]).catch(function(){});
      MSG='No se guardó: '+friendly(x);b.disabled=false;
    }
    render('payment');
  },true);
})();
