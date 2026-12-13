/* Paw Mart · Verificación del vendedor (empresa o persona natural, RUT,
   documento del negocio y, si vende medicamentos, autorización sanitaria).
   Los documentos van a un espacio privado: solo los ve el vendedor y Paw Mart.
   Se carga después de market.js y checkout.js. */
(function(){
  'use strict';
  function $(id){return document.getElementById(id)}
  function esc(v){return String(v==null?'':v).replace(/[&<>"']/g,function(c){return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]})}
  function errMsg(e,f){return typeof friendlyError==='function'?friendlyError(e,f):(e&&e.message)||f}
  function client(){return typeof sb!=='undefined'&&sb?sb:null}
  var BUCKET='seller-documents',MAX=10*1024*1024,TYPES={'application/pdf':'pdf','image/jpeg':'jpg','image/png':'png','image/webp':'webp'};
  var VER=null;
  function fmtRut(n){if(!n||n.indexOf('-')<0)return n||'';var p=n.split('-');return p[0].replace(/\B(?=(\d{3})+(?!\d))/g,'.')+'-'+p[1]}

  async function getVerification(force){
    if(VER&&!force)return VER;
    var c=client(),s=typeof getSession==='function'?getSession():null;
    if(!c||!s||(s.role!=='seller'&&s.role!=='applicant')){VER=null;return null}
    var r=await c.rpc('get_my_seller_verification');
    VER=r.error?null:r.data;return VER;
  }
  window.pmGetVerification=getVerification;

  /* Abre un archivo privado con un enlace temporal (5 minutos). */
  async function openPrivateFile(bucket,path){
    var c=client();if(!c||!path)return;
    var w=window.open('','_blank');
    var r=await c.storage.from(bucket).createSignedUrl(path,300);
    if(r.error||!r.data||!r.data.signedUrl){if(w)w.close();alert('No pudimos abrir el archivo. Inténtalo nuevamente.');return}
    if(w){w.opener=null;w.location.href=r.data.signedUrl}else location.href=r.data.signedUrl;
  }
  window.pmOpenPrivateFile=openPrivateFile;

  /* ---------- sesión: la postulación pendiente puede entrar a completar su verificación ---------- */
  loadSession=async function(){
    currentUser=null;if(!sb)return {status:'none'};
    var got=await sb.auth.getSession(),session=got.data&&got.data.session,user=session&&session.user;
    if(!user)return {status:'none'};
    var res=await sb.rpc('get_my_profile'),prof=res.data;
    if(res.error||!prof){if(res.error)console.error(res.error);return {status:'noprofile'}}
    var app=null,name=prof.full_name||prof.email;
    if(prof.role==='seller'){
      app=prof.application||null;
      if(!app||app.status!=='Aprobado'){
        var st=app?app.status:'Pendiente de revisión';
        if(app&&(st==='Pendiente de revisión'||st==='En revisión')){
          currentUser={id:user.id,role:'applicant',email:prof.email,name:app.business||app.contact_name||name,profile:prof,application:app};
          VER=null;return {status:'pending',appStatus:st};
        }
        await sb.auth.signOut();return {status:'pending',appStatus:st};
      }
      name=app.business||app.contact_name||name;
    }
    currentUser={id:user.id,role:prof.role,email:prof.email,name:name,profile:prof,application:app};VER=null;
    return {status:'ok'};
  };

  var baseFeedback=showAuthFeedback;
  showAuthFeedback=function(title,message){
    var out=baseFeedback.apply(this,arguments),el=$('authFeedback');if(!el)return out;
    var s=getSession();
    if(title==='Solicitud recibida'){
      el.querySelector('p').insertAdjacentHTML('afterend','<p>Después, entra con tu correo y contraseña en el Portal de vendedores para completar tu verificación: RUT, documento del negocio y, si vendes medicamentos, tu autorización sanitaria. Paw Mart revisa tu solicitud con esos datos.</p>');
    }else if(s&&s.role==='applicant'){
      el.querySelector('p').textContent='Para revisar tu solicitud, Paw Mart necesita tu verificación: RUT, documento del negocio y, si vendes medicamentos, tu autorización sanitaria.';
      var b=document.createElement('button');b.type='button';b.className='green';b.textContent='Completar verificación';b.style.marginRight='8px';
      b.addEventListener('click',function(){closeModal('auth');updateAccountHeader();openVerification()});
      var ok=el.querySelector('button');el.insertBefore(b,ok);
      updateAccountHeader();
    }
    return out;
  };

  var baseOpenProfile=openMyProfile;
  openMyProfile=function(){
    var s=getSession();
    if(s&&s.role==='applicant'){openVerification();return}
    var out=baseOpenProfile.apply(this,arguments);
    if(s&&s.role==='seller')renderVerificationCard();
    return out;
  };

  /* ---------- tarjeta en el panel del vendedor ---------- */
  async function renderVerificationCard(){
    var panel=$('sellerPanel');if(!panel)return;
    var box=$('pmVerifyCard');
    if(!box){box=document.createElement('section');box.id='pmVerifyCard';box.className='pmVerifyCard';var h=panel.querySelector('h2');if(h)h.insertAdjacentElement('afterend',box);else panel.prepend(box)}
    box.innerHTML='<p class="pmHint">Cargando tu verificación…</p>';
    var v=await getVerification(true);
    if(!v){box.innerHTML='';return}
    var cls=v.status==='approved'?'ok':v.status==='rejected'?'bad':'warn';
    var rx=v.sells_medicines?(v.can_sell_rx?'Puedes publicar productos con receta.':'Los productos con receta se mostrarán cuando Paw Mart apruebe tu verificación.'):'No indicaste venta de medicamentos. Si quieres vender productos con receta, agrega tu autorización sanitaria.';
    box.innerHTML='<div class="pmVerifyTop"><b>Verificación del vendedor</b><span class="pmVBadge '+cls+'">'+esc(v.status_label)+'</span></div>'+
      (v.status==='rejected'&&v.notes?'<p class="pmVNote">Paw Mart te pide corregir: '+esc(v.notes)+'</p>':'')+
      (v.status==='incomplete'?'<p>Completa tus datos y documentos para que Paw Mart pueda verificar tu negocio.</p>':'')+
      '<p class="pmHint">'+esc(rx)+'</p><button type="button" class="navbtn" id="pmVerifyOpen">'+(v.status==='incomplete'?'Completar verificación':'Ver o actualizar verificación')+'</button>';
    $('pmVerifyOpen').addEventListener('click',openVerification);
    refreshRxHint();
  }
  window.pmRenderVerificationCard=renderVerificationCard;

  /* Casilla «requiere receta» del formulario de productos */
  function refreshRxHint(){
    var hint=$('pxRxHint'),box=$('pxRx');if(!hint||!box)return;
    var ok=VER&&VER.can_sell_rx;
    hint.textContent=ok?'El comprador deberá subir la receta y se validará antes del envío.':'Para marcar productos con receta, completa tu verificación con la autorización sanitaria y espera la aprobación de Paw Mart.';
    box.disabled=!ok&&!box.checked;
  }
  window.pmRefreshRxHint=refreshRxHint;
  if(typeof resetSellerProductForm==='function'){var baseReset=resetSellerProductForm;resetSellerProductForm=function(){var o=baseReset.apply(this,arguments);refreshRxHint();return o}}

  /* ---------- formulario de verificación ---------- */
  function modal(){
    var m=$('pmVerify');if(m)return m;
    m=document.createElement('div');m.className='modal';m.id='pmVerify';m.setAttribute('role','dialog');m.setAttribute('aria-modal','true');
    m.innerHTML='<div class="box pmBox"><button class="close" type="button" aria-label="Cerrar">×</button><h2>Verificación del vendedor</h2><div class="pmBody"></div></div>';
    m.querySelector('.close').addEventListener('click',function(){m.classList.remove('show')});
    m.addEventListener('click',function(e){if(e.target===m)m.classList.remove('show')});
    document.body.appendChild(m);return m;
  }
  function fileField(id,label,hint,path){
    return '<label>'+esc(label)+'<input type="file" id="'+id+'" accept="application/pdf,image/jpeg,image/png,image/webp"></label>'+
      '<p class="pmHint">'+esc(hint)+(path?' Ya subiste un archivo: <button type="button" class="pmLink" data-view="'+esc(path)+'">ver archivo</button>. Sube otro solo si quieres reemplazarlo.':'')+'</p>';
  }
  async function openVerification(){
    if(typeof requireBackend==='function'&&!requireBackend())return;
    var m=modal(),body=m.querySelector('.pmBody');
    body.innerHTML='<p class="pmHint">Cargando…</p>';m.classList.add('show');
    var v=await getVerification(true);
    if(!v){body.innerHTML='<p class="pmFieldMsg">No pudimos cargar tu verificación. Recarga la página.</p>';return}
    var emp=v.seller_type!=='persona_natural',rut=fmtRut(v.rut);
    var regions=(v.regions||[]).map(function(r){return '<option'+(r===v.fiscal_region?' selected':'')+'>'+esc(r)+'</option>'}).join('');
    var cls=v.status==='approved'?'ok':v.status==='rejected'?'bad':'warn';
    body.innerHTML=
      '<p><span class="pmVBadge '+cls+'">'+esc(v.status_label)+'</span></p>'+
      (v.status==='rejected'&&v.notes?'<p class="pmVNote">Paw Mart te pide corregir: '+esc(v.notes)+'</p>':'')+
      (v.status==='approved'?'<p class="pmHint">Si cambias algo, tu verificación vuelve a revisión. Mientras tanto, tus productos con receta no se muestran en la tienda.</p>':'')+
      '<form id="pmVerifyForm" novalidate>'+
      '<fieldset class="pmVType"><legend>Vendes como</legend><label><input type="radio" name="vType" value="empresa"'+(emp?' checked':'')+'> Empresa</label><label><input type="radio" name="vType" value="persona_natural"'+(emp?'':' checked')+'> Persona natural</label></fieldset>'+
      '<div class="pmGrid2"><label><span id="vLegalLbl">'+(emp?'Razón social':'Nombre completo')+'</span><input id="vLegal" maxlength="150" value="'+esc(v.legal_name||'')+'"></label>'+
      '<label>RUT<input id="vRut" maxlength="12" placeholder="12.345.678-5" value="'+esc(rut)+'"></label></div>'+
      '<label id="vRepWrap"'+(emp?'':' style="display:none"')+'>Representante legal<input id="vRep" maxlength="120" value="'+esc(v.legal_rep_name||'')+'"></label>'+
      '<label>Giro o actividad comercial<input id="vActivity" maxlength="150" value="'+esc(v.business_activity||'')+'" placeholder="Ej.: venta de productos veterinarios"></label>'+
      '<div class="pmGrid2"><label>Dirección comercial<input id="vAddress" maxlength="200" value="'+esc(v.fiscal_address||'')+'"></label>'+
      '<label>Región<select id="vRegion"><option value="">Elige la región</option>'+regions+'</select></label></div>'+
      fileField('vDoc','Documento del negocio (PDF o foto, hasta 10 MB)','Por ejemplo, el inicio de actividades ante el SII'+(emp?' o la escritura de la empresa':'')+'.',v.business_doc_path)+
      '<label class="pmCheck"><input type="checkbox" id="vMeds"'+(v.sells_medicines?' checked':'')+'> Venderé medicamentos veterinarios, incluidos los que requieren receta</label>'+
      '<div id="vMedsBox"'+(v.sells_medicines?'':' style="display:none"')+'>'+
      '<label>Número de autorización o resolución sanitaria<input id="vAuth" maxlength="80" value="'+esc(v.sanitary_auth_number||'')+'"></label>'+
      fileField('vSani','Autorización sanitaria (PDF o foto, hasta 10 MB)','Documento que autoriza la venta de medicamentos veterinarios.',v.sanitary_doc_path)+
      '<label>Director técnico o médico veterinario responsable (opcional)<input id="vDirector" maxlength="120" value="'+esc(v.technical_director||'')+'"></label></div>'+
      '<p class="pmHint">Tus documentos quedan en un espacio privado. Solo los ve el equipo de Paw Mart.</p>'+
      '<p class="pmFieldMsg" id="vMsg" aria-live="polite"></p>'+
      '<button class="green" type="submit" id="vSubmit">Enviar verificación</button></form>';
    body.querySelectorAll('input[name="vType"]').forEach(function(r){r.addEventListener('change',function(){
      var e=r.value==='empresa'&&r.checked;if(!r.checked)return;
      $('vLegalLbl').textContent=e?'Razón social':'Nombre completo';$('vRepWrap').style.display=e?'':'none'})});
    $('vMeds').addEventListener('change',function(){$('vMedsBox').style.display=this.checked?'':'none'});
    body.querySelectorAll('[data-view]').forEach(function(b){b.addEventListener('click',function(){openPrivateFile(BUCKET,b.getAttribute('data-view'))})});
    $('vRut').addEventListener('blur',function(){var n=window.pmNormalizeRut&&window.pmNormalizeRut(this.value);if(n)this.value=fmtRut(n)});
    $('pmVerifyForm').addEventListener('submit',function(e){e.preventDefault();submitVerification(v)});
  }
  window.openSellerVerification=openVerification;

  function checkFile(f){
    if(!f)return null;
    if(!TYPES[f.type])return 'Sube el documento en PDF, JPG, PNG o WEBP.';
    if(f.size>MAX)return 'Cada documento puede pesar hasta 10 MB.';
    return null;
  }
  async function upload(file,kind){
    var s=getSession(),path=s.id+'/'+kind+'-'+Date.now()+'.'+TYPES[file.type];
    var r=await client().storage.from(BUCKET).upload(path,file,{contentType:file.type,upsert:false});
    if(r.error)throw r.error;return path;
  }
  async function submitVerification(v){
    var msg=$('vMsg'),btn=$('vSubmit');msg.textContent='';
    var type=(document.querySelector('input[name="vType"]:checked')||{}).value;
    var rut=window.pmNormalizeRut?window.pmNormalizeRut($('vRut').value):$('vRut').value;
    var meds=$('vMeds').checked,doc=$('vDoc').files[0],sani=meds?$('vSani').files[0]:null;
    if(!type){msg.textContent='Elige si vendes como empresa o como persona natural.';return}
    if(!$('vLegal').value.trim()){msg.textContent=type==='empresa'?'Escribe la razón social.':'Escribe tu nombre completo.';return}
    if(!rut){msg.textContent='Revisa el RUT: el dígito verificador no coincide.';return}
    if(type==='empresa'&&!$('vRep').value.trim()){msg.textContent='Escribe el nombre del representante legal.';return}
    if(!$('vActivity').value.trim()||!$('vAddress').value.trim()||!$('vRegion').value){msg.textContent='Completa el giro, la dirección y la región.';return}
    if(!doc&&!v.business_doc_path){msg.textContent='Sube el documento del negocio.';return}
    if(meds&&!$('vAuth').value.trim()){msg.textContent='Escribe el número de tu autorización sanitaria.';return}
    if(meds&&!sani&&!v.sanitary_doc_path){msg.textContent='Sube tu autorización sanitaria.';return}
    var bad=checkFile(doc)||checkFile(sani);if(bad){msg.textContent=bad;return}
    btn.disabled=true;var uploaded=[];
    try{
      msg.textContent='Subiendo documentos…';
      var docPath=doc?await upload(doc,'negocio'):v.business_doc_path;if(doc)uploaded.push(docPath);
      var saniPath=meds?(sani?await upload(sani,'sanitaria'):v.sanitary_doc_path):null;if(sani)uploaded.push(saniPath);
      msg.textContent='Enviando…';
      var r=await client().rpc('save_my_seller_verification',{p_data:{seller_type:type,legal_name:$('vLegal').value.trim(),rut:rut,
        legal_rep_name:$('vRep').value.trim(),business_activity:$('vActivity').value.trim(),fiscal_address:$('vAddress').value.trim(),
        fiscal_region:$('vRegion').value,sells_medicines:meds,sanitary_auth_number:$('vAuth').value.trim(),technical_director:$('vDirector').value.trim(),
        business_doc_path_list:[docPath],sanitary_doc_path_list:saniPath?[saniPath]:[]}});
      if(r.error)throw r.error;
      VER=r.data;
      // Los archivos reemplazados ya no se usan: se quitan del espacio privado.
      var old=[v.business_doc_path,v.sanitary_doc_path].filter(function(p){return p&&p!==docPath&&p!==saniPath});
      if(old.length)client().storage.from(BUCKET).remove(old).catch(function(){});
      $('pmVerify').querySelector('.pmBody').innerHTML='<div class="pmDone"><p><b>Verificación enviada.</b></p><p>Paw Mart revisará tus datos y documentos. Verás el resultado en tu panel.</p><button class="green" type="button" id="vDone">Entendido</button></div>';
      $('vDone').addEventListener('click',function(){$('pmVerify').classList.remove('show')});
      if(getSession()&&getSession().role==='seller')renderVerificationCard();
    }catch(err){
      if(uploaded.length)client().storage.from(BUCKET).remove(uploaded).catch(function(){});
      btn.disabled=false;msg.textContent=errMsg(err,'No pudimos enviar tu verificación. Inténtalo nuevamente.');
    }
  }

  var css=document.createElement('style');css.textContent=
    '.pmVerifyCard{border:1px solid #E2E8F0;border-radius:14px;padding:14px 16px;margin:12px 0;background:#fff}.pmVerifyCard p{margin:6px 0}'+
    '.pmVerifyTop{display:flex;justify-content:space-between;gap:8px;align-items:center;flex-wrap:wrap}'+
    '.pmVBadge{display:inline-block;border-radius:999px;padding:3px 10px;font-size:12px;font-weight:700}.pmVBadge.ok{background:#e7f2e9;color:#1d5a3a}.pmVBadge.warn{background:#fff2d8;color:#80551b}.pmVBadge.bad{background:#fde8e8;color:#8a1f1f}'+
    '.pmVNote{background:#fde8e8;color:#8a1f1f;border-radius:8px;padding:8px 10px;font-size:14px}'+
    '.pmVType{border:1px solid #E2E8F0;border-radius:10px;display:flex;gap:16px;padding:8px 12px}.pmVType label,.pmBox .pmCheck{flex-direction:row!important;align-items:center;gap:8px!important;font-weight:500!important}'+
    '.pmBox input[type=radio],.pmBox input[type=checkbox]{min-height:0}.pmBox input[type=file]{min-height:0;padding:8px}';
  document.head.appendChild(css);
})();
