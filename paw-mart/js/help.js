/* Paw Mart · Preguntas frecuentes y asistente automático de ayuda.
   El asistente NO usa inteligencia artificial: busca la pregunta frecuente
   que más se parece a lo que escribe la persona y, si no encuentra una,
   ofrece el formulario del Centro de ayuda. Todo ocurre en el navegador;
   lo que se escribe en el asistente no se guarda ni se envía.
   Se carga al final, después de los demás scripts de la tienda. */
(function(){
  'use strict';
  function $(id){return document.getElementById(id)}
  function esc(v){return String(v==null?'':v).replace(/[&<>"']/g,function(c){return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]})}

  var CATS=[
    ['compras','Compras'],['pagos','Pagos y boletas'],['despacho','Despacho'],
    ['recetas','Medicamentos con receta'],['devoluciones','Cambios y devoluciones'],
    ['cuenta','Mi cuenta'],['vendedores','Vendedores']
  ];

  /* act: track = seguir pedido · case = seguir consulta · account = crear cuenta
     points = condiciones Paw Points · help:<asunto> = formulario con ese asunto */
  var FAQ=[
    {id:'c1',cat:'compras',q:'¿Necesito una cuenta para comprar?',
     a:'No. Puedes comprar como invitado. En ambos casos te pedimos tu RUT. Los medicamentos con receta sí requieren una cuenta, porque la receta queda guardada de forma privada a tu nombre.',
     k:'cuenta registrar registro registrarme invitado crear necesito obligatorio'},
    {id:'c2',cat:'compras',q:'¿Por qué me piden el RUT?',
     a:'Lo usamos para identificar tu compra, para que el vendedor emita tu boleta o factura y para evitar cuentas duplicadas: cada RUT puede tener una sola cuenta.',
     k:'rut identificacion documento duplicada piden'},
    {id:'c3',cat:'compras',q:'¿Los productos están vencidos?',
     a:'No. Paw Mart es un outlet: muchos productos tienen vencimiento cercano y por eso cuestan menos. La fecha de vencimiento y el lote aparecen en cada producto antes de comprar. Los productos vencidos se ocultan solos y no se pueden comprar.',
     k:'vencido vencidos vencimiento vence fecha caduca caducado expira lote outlet barato baratos descuento oferta'},
    {id:'c4',cat:'compras',q:'¿Quién vende los productos?',
     a:'Vendedores aprobados por Paw Mart, como clínicas, farmacias veterinarias, tiendas y distribuidores. Revisamos a cada vendedor y cada producto antes de publicarlo. No necesitas contactar al vendedor: toda la atención pasa por Paw Mart.',
     k:'quien vende venden confiable seguro contacto contactar original'},
    {id:'c5',cat:'compras',q:'¿Puedo comprar a varios vendedores en un mismo pedido?',
     a:'Sí. Paw Mart retira los productos en cada tienda y te los entrega juntos en tu dirección, con un solo cobro de despacho que ves antes de confirmar.',
     k:'varios vendedores mismo pedido separado paquetes distintos juntos'},
    {id:'p1',cat:'pagos',q:'¿Cómo pago mi pedido?',
     a:'Por transferencia. Al registrar el pedido te mostramos los datos para transferir, y también los ves después en «Mis pedidos» o en «Seguir mi pedido». Escribe el código del pedido en el comentario de la transferencia. Si quieres, sube el comprobante (es opcional). Cuando confirmamos la transferencia, el pedido pasa a «Pagado» y te dejamos un mensaje en el pedido con el horario de entrega.',
     k:'pago pagar pague cobro cobran tarjeta transferencia webpay mercadopago debito credito efectivo medio qr comprobante confirmar aprobado'},
    {id:'p2',cat:'pagos',q:'¿Recibo boleta o factura?',
     a:'Sí. Cada vendedor emite la boleta o factura de los productos que vende. Si necesitas factura en vez de boleta, escríbenos con tu código de pedido.',
     act:'help:Pedido o compra',k:'boleta factura documento tributario iva comprobante'},
    {id:'p3',cat:'pagos',q:'¿Qué son los Paw Points?',
     a:'Son el programa de puntos de Paw Mart. Sus condiciones ya están publicadas, pero acumular y canjear puntos todavía no está habilitado en la tienda.',
     act:'points',k:'puntos paw points club canjear acumular premio beneficio'},
    {id:'d1',cat:'despacho',q:'¿Cuánto cuesta el despacho y cuánto demora?',
     a:'Por ahora despachamos solo en Talca, con un costo fijo por pedido que ves antes de confirmar. Entregamos durante el día, entre 12 y 20 h: al comprar eliges el horario que te acomoda o uno por acordar. Si necesitas otro horario, escríbenos en el mismo pedido.',
     k:'despacho envio envios costo cuesta valor demora plazo dias llega llegar entrega gratis horario hora tarde mañana rango acordar'},
    {id:'d2',cat:'despacho',q:'¿Cómo sigo mi pedido?',
     a:'Si tienes cuenta, entra a «Mi cuenta» y luego a «Mis pedidos». Si compraste como invitado, usa «Seguir mi pedido» con tu código y el correo de la compra. Ahí ves el estado (Pendiente de pago, Pagado, Retirando tus productos, En reparto o Entregado) y los mensajes de Paw Mart, y puedes responder en el mismo pedido.',
     act:'track',k:'seguir seguimiento pedido estado donde esta va tracking codigo courier transporte llego mensaje mensajes reparto retirado responder'},
    {id:'d3',cat:'despacho',q:'¿Despachan a mi región?',
     a:'Por ahora despachamos solo en Talca, región del Maule. Paw Mart retira los productos en cada tienda y te los lleva a tu dirección.',
     k:'region regiones comuna ciudad despachan llegan santiago talca sur norte zona'},
    {id:'d4',cat:'despacho',q:'¿Qué es el código de entrega?',
     a:'Cuando confirmamos tu pago, en tu pedido aparece un código de entrega de 6 números. Dáselo al repartidor de Paw Mart solo cuando recibas tus productos: con él se cierra la entrega. Las tiendas también le dan un código al repartidor cuando retira, y así ves en tu pedido cuándo ya fue retirado y está en reparto.',
     act:'track',k:'codigo clave numero entrega entregar repartidor recibir confirmar retiro retirado'},
    {id:'r1',cat:'recetas',q:'¿Cómo compro un medicamento que necesita receta?',
     a:'Inicia sesión, agrega el producto y, al completar tus datos, sube la receta del médico veterinario: de 1 a 3 archivos en PDF o foto (JPG, PNG o WebP). El producto no se envía hasta que la receta se aprueba.',
     k:'receta recetas medicamento medicamentos remedio antibiotico subir veterinario prescripcion'},
    {id:'r2',cat:'recetas',q:'¿Quién revisa mi receta y quién puede verla?',
     a:'La revisa un médico veterinario del equipo de Paw Mart o el vendedor del producto. Se guarda en un espacio privado: solo la ven tú, Paw Mart y ese vendedor.',
     k:'receta revisa valida aprueba privada privacidad quien ve'},
    {id:'r3',cat:'recetas',q:'¿Qué pasa si rechazan mi receta?',
     a:'Ese producto no se envía. Verás el resultado en «Mis pedidos» y te contactaremos para coordinar la devolución de lo que hayas pagado por él.',
     k:'receta rechazada rechazan rechazo invalida vencida'},
    {id:'v1',cat:'devoluciones',q:'Mi producto llegó dañado, equivocado o incompleto. ¿Qué hago?',
     a:'Escríbenos con el asunto «Devolución o cambio», tu código de pedido y una descripción del problema. Puedes elegir el cambio o la devolución del dinero, y no pagas el envío de vuelta. Tienes 6 meses desde que lo recibiste; en productos perecibles, el plazo es la fecha impresa en el envase.',
     act:'help:Devolución o cambio',k:'dañado danado roto malo equivocado incorrecto incompleto falta faltante defectuoso abierto reclamo garantia cambio cambiar'},
    {id:'v2',cat:'devoluciones',q:'¿Puedo devolver un producto si me arrepiento?',
     a:'Sí, dentro de 10 días desde que lo recibes, si está sin usar: es el derecho a retracto de las compras por internet. No aplica a productos que vencen antes de 10 días, que requieren refrigeración, de higiene con el sello abierto o hechos a tu medida.',
     act:'help:Devolución o cambio',k:'devolver devolucion arrepiento arrepenti retracto anular cancelar no quiero'},
    {id:'v3',cat:'devoluciones',q:'¿Cómo me devuelven el dinero?',
     a:'Por el mismo medio que usaste para pagar, en cuanto se confirme la devolución o la anulación del producto.',
     k:'reembolso devuelven dinero plata reintegro devolucion pago'},
    {id:'a1',cat:'cuenta',q:'¿Cómo cambio mis datos?',
     a:'Entra a «Mi cuenta», abre «Mis datos» y edita tu información.',
     k:'cambiar datos editar modificar telefono direccion nombre perfil actualizar'},
    {id:'a2',cat:'cuenta',q:'Olvidé mi contraseña. ¿Cómo entro?',
     a:'Escríbenos con el asunto «Problema con mi cuenta» desde el correo de tu cuenta y te ayudamos a recuperar el acceso.',
     act:'help:Problema con mi cuenta',k:'contraseña contrasena clave olvide olvido recuperar acceso entrar ingresar login sesion'},
    {id:'a3',cat:'cuenta',q:'¿Cómo elimino mi cuenta?',
     a:'Escríbenos con el asunto «Problema con mi cuenta». Tus pedidos anteriores se conservan sin tus datos personales, porque los vendedores los necesitan para sus obligaciones tributarias.',
     act:'help:Problema con mi cuenta',k:'eliminar elimino borrar borro cerrar cierro cuenta baja darme'},
    {id:'a4',cat:'cuenta',q:'¿Cómo sigo una consulta que ya envié?',
     a:'Usa «Seguimiento de caso» con el código que recibiste al enviar la consulta y el correo que usaste.',
     act:'case',k:'consulta caso solicitud respuesta ayuda codigo seguimiento respondieron'},
    {id:'s1',cat:'vendedores',q:'¿Cómo puedo vender en Paw Mart?',
     a:'Crea una cuenta y elige «Vendedor». Indica si eres empresa o persona natural y completa tus datos, RUT y documento del negocio. Si vendes medicamentos, sube también tu autorización sanitaria. Paw Mart revisa tu solicitud y te avisa cuando puedas publicar.',
     act:'account',k:'vender vendo vendedor vendedora publicar tienda clinica farmacia negocio empresa unirme registrarme'},
    {id:'s2',cat:'vendedores',q:'¿Por qué mi producto no aparece en la tienda?',
     a:'Cada producto queda pendiente de revisión hasta que Paw Mart lo aprueba. Tampoco se muestran los productos vencidos, los que requieren receta si tu verificación no está aprobada, ni los de tiendas sin plan cuando Paw Mart exige plan para vender. Revisa el estado en «Mis productos».',
     k:'producto aparece publicado pendiente revision aprobado rechazado no sale'},
    {id:'s3',cat:'vendedores',q:'¿Puedo comprar a otros vendedores con mi cuenta de vendedor?',
     a:'Sí. Tu cuenta tiene canasta para comprar a otros vendedores. Lo único que no puedes comprar son tus propios productos.',
     k:'vendedor comprar canasta otros mismo propios'},
    {id:'s4',cat:'vendedores',q:'¿Cómo destaco un producto?',
     a:'Desde tu panel, en «Promocionar un producto en Paw Mart», eliges un producto aprobado y cuántos días quieres destacarlo. Verás el total según la tarifa diaria de Paw Mart. El producto aparece primero en el banner y en la tienda desde que Paw Mart confirma tu pago. El código del cobro y cómo pagar están en «Mi plan».',
     k:'destacar destacado banner patrocinado publicidad visibilidad promocionar tarifa'},
    {id:'s5',cat:'vendedores',q:'¿Cuánto cobra Paw Mart a los vendedores?',
     a:'Paw Mart cobra una comisión por cada venta pagada, calculada sobre el valor de tus productos sin el despacho, y ofrece un plan mensual y uno anual. Los montos vigentes, tus cobros y cómo pagarlos están en «Mi plan», dentro de tu panel.',
     k:'comision cobro plan mensual anual suscripcion precio tarifa pagar vendedor cuanto'},
    {id:'s6',cat:'vendedores',q:'¿Cómo funciona el retiro en mi tienda?',
     a:'Cuando el comprador paga, Paw Mart pasa a retirar los productos a tu tienda y te paga ahí el precio de venta menos la comisión. En «Mis ventas» ves el monto y un código de retiro de 6 números: dáselo al repartidor de Paw Mart cuando retire, para que el retiro quede confirmado.',
     k:'retiro retirar retiran codigo repartidor pagan pago tienda vendedor monto recibo comision'}
  ];
  window.pmFaq=FAQ;

  /* ---------- búsqueda simple por palabras ---------- */
  var STOP={};('a al algo algun alguna como con cual cuales cuando de del el ella en es esa ese eso este esto hay la las le les lo los me mi mis muy no o para pero por porque que se si sin sobre su sus te tengo tiene tu tus un una uno y ya yo hola buenas buenos dias tardes noches gracias favor puedo quiero necesito saber ayuda').split(' ').forEach(function(w){STOP[w]=1});
  function norm(s){return String(s||'').toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g,'').replace(/ñ/g,'n').replace(/[^a-z0-9]+/g,' ').trim()}
  function stem(w){if(w.length>5&&/es$/.test(w))return w.slice(0,-2);if(w.length>4&&/s$/.test(w))return w.slice(0,-1);return w}
  function tokens(s){return norm(s).split(' ').filter(function(w){return w&&!STOP[w]&&w.length>1}).map(stem)}
  FAQ.forEach(function(f){f._k=tokens(f.k);f._q=tokens(f.q+' '+f.a)});
  function near(t,list){for(var i=0;i<list.length;i++){var w=list[i];if(w===t)return 2;if(t.length>=4&&w.length>=4&&(w.indexOf(t)===0||t.indexOf(w)===0))return 1}return 0}
  function search(text){
    var q=tokens(text);if(!q.length)return [];
    return FAQ.map(function(f){var s=0;q.forEach(function(t){var k=near(t,f._k);s+=k===2?4:k===1?2:(near(t,f._q)?1:0)});return {f:f,s:s}})
      .filter(function(r){return r.s>=3}).sort(function(a,b){return b.s-a.s}).map(function(r){return r.f});
  }
  window.pmFaqSearch=function(t){return search(t).map(function(f){return f.id})};

  /* ---------- acciones ---------- */
  function openHelpWith(subject){
    if(typeof closeModal==='function'&&$('pmFaq'))closeModal('pmFaq');
    if(typeof openHelp==='function')openHelp();
    var sel=$('helpSubject');if(sel&&subject){sel.value=subject}
  }
  function runAct(act){
    if(!act)return;
    if(act.indexOf('help:')===0)return openHelpWith(act.slice(5));
    if($('pmFaq')&&typeof closeModal==='function')closeModal('pmFaq');
    if(act==='track'){var b=$('pmTrackTop')||$('pmTrackFoot');if(b)b.click();return}
    if(act==='case'&&typeof openCaseTracking==='function')return openCaseTracking();
    if(act==='account'&&typeof openAccount==='function')return openAccount();
    if(act==='points'&&typeof openPawPointsDetails==='function')return openPawPointsDetails();
  }
  var ACT_LABEL={track:'Seguir mi pedido',case:'Seguimiento de caso',account:'Crear cuenta',points:'Ver condiciones'};
  function actLabel(act){return act.indexOf('help:')===0?'Escribir al equipo':ACT_LABEL[act]||''}
  function actButton(f){return f.act?'<button type="button" class="pmHelpAct" data-act="'+esc(f.act)+'">'+esc(actLabel(f.act))+'</button>':''}

  /* ---------- estilos ---------- */
  function addStyles(){
    if($('pmHelpCss'))return;
    var st=document.createElement('style');st.id='pmHelpCss';
    st.textContent=
      '.pmFaqBox{width:min(760px,100%);max-height:calc(100dvh - 32px);overflow-y:auto;position:relative}'+
      '.pmFaqBox h2{margin:0 40px 6px 0}.pmFaqSearch{width:100%;box-sizing:border-box;padding:12px;border:1px solid #d8dfd9;border-radius:10px;margin:10px 0;font:inherit}'+
      '.pmFaqCats{display:flex;flex-wrap:wrap;gap:6px;margin:0 0 12px}.pmFaqCats button{background:#eef4ef;color:var(--g,#06452f);border-radius:18px;padding:7px 12px;font-weight:700;font-size:13px}'+
      '.pmFaqCats button.active{background:var(--g,#06452f);color:#fff}'+
      '.pmFaqGroup h3{color:var(--g,#06452f);margin:16px 0 6px;font-size:16px}'+
      '.pmFaqItem{border:1px solid var(--line,#e7e9e5);border-radius:12px;margin:6px 0;background:#fff}'+
      '.pmFaqItem summary{cursor:pointer;padding:12px 14px;font-weight:700;list-style-position:inside}'+
      '.pmFaqItem p{margin:0;padding:0 14px 12px;line-height:1.5}.pmFaqItem .pmHelpAct{margin:0 14px 12px}'+
      '.pmHelpAct{background:#fff;border:1px solid var(--g2,#08734a);color:var(--g2,#08734a);border-radius:10px;padding:8px 12px;font-weight:800;font-size:13px}'+
      '.pmFaqEmpty{color:var(--muted,#66756d);padding:10px 0}.pmFaqMore{margin-top:18px;padding:14px;border-radius:12px;background:#f6f8f5}'+
      '.pmFaqLink{background:none;color:var(--g2,#08734a);font-weight:800;padding:0;text-decoration:underline}'+
      '#pmAskBtn{position:fixed;left:20px;bottom:20px;z-index:12;background:var(--g,#06452f);color:#fff;border-radius:30px;padding:13px 18px;font-weight:900;box-shadow:0 5px 18px #0003}'+
      '#pmAssist{position:fixed;left:20px;bottom:80px;z-index:25;width:min(370px,calc(100vw - 40px));max-height:min(560px,calc(100dvh - 110px));display:none;flex-direction:column;background:#fff;border-radius:18px;box-shadow:0 12px 40px #0004;overflow:hidden}'+
      '#pmAssist.show{display:flex}.pmAsHead{background:var(--g,#06452f);color:#fff;padding:12px 14px;display:flex;justify-content:space-between;align-items:center}'+
      '.pmAsHead b{display:block}.pmAsHead small{opacity:.85}.pmAsHead button{background:none;color:#fff;font-size:24px;line-height:1}'+
      '.pmAsLog{flex:1;overflow-y:auto;padding:12px;background:#f6f8f5}.pmMsg{margin:6px 0;max-width:90%;padding:10px 12px;border-radius:14px;line-height:1.45;font-size:14px}'+
      '.pmMsg.bot{background:#fff;border:1px solid var(--line,#e7e9e5)}.pmMsg.me{background:var(--g2,#08734a);color:#fff;margin-left:auto}'+
      '.pmMsg b{display:block;margin-bottom:4px}.pmMsg .pmHelpAct{margin-top:8px}.pmChips{display:flex;flex-wrap:wrap;gap:6px;margin:6px 0}'+
      '.pmChips button{background:#fff;border:1px solid #cfe2d8;color:var(--g,#06452f);border-radius:16px;padding:6px 10px;font-size:13px;font-weight:700;text-align:left}'+
      '.pmAsForm{display:flex;gap:6px;padding:10px;border-top:1px solid var(--line,#e7e9e5)}.pmAsForm input{flex:1;min-width:0;padding:10px;border:1px solid #d8dfd9;border-radius:10px;font:inherit}'+
      '.pmAsForm button{background:var(--g2,#08734a);color:#fff;border-radius:10px;padding:10px 14px;font-weight:800}'+
      '.pmHelpFaqNote{background:#f1f6f0;border:1px solid #dbe8dc;border-radius:12px;padding:12px;margin:6px 0 12px}'+
      '@media(max-width:480px){#pmAskBtn{left:12px;bottom:12px;padding:11px 14px}#pmAssist{left:8px;right:8px;width:auto;bottom:70px}}';
    document.head.appendChild(st);
  }

  /* ---------- página de preguntas frecuentes ---------- */
  var currentCat='';
  function renderFaq(){
    var list=$('pmFaqList');if(!list)return;
    var text=$('pmFaqSearch').value.trim(),items;
    if(text){items=search(text);if(!items.length){var n=norm(text);items=FAQ.filter(function(f){return norm(f.q+' '+f.a).indexOf(n)>=0})}}
    else items=FAQ.filter(function(f){return !currentCat||f.cat===currentCat});
    if(!items.length){list.innerHTML='<p class="pmFaqEmpty">No encontramos una respuesta para «'+esc(text)+'». Escríbenos y te respondemos.</p>';return}
    var html='';
    CATS.forEach(function(c){
      var group=items.filter(function(f){return f.cat===c[0]});if(!group.length)return;
      html+='<div class="pmFaqGroup"><h3>'+esc(c[1])+'</h3>'+group.map(function(f){
        return '<details class="pmFaqItem" id="faq-'+f.id+'"'+(text&&group.length<=3?' open':'')+'><summary>'+esc(f.q)+'</summary><p>'+esc(f.a)+'</p>'+actButton(f)+'</details>'}).join('')+'</div>';
    });
    list.innerHTML=html;
  }
  function buildFaq(){
    if($('pmFaq'))return;
    var m=document.createElement('div');m.className='modal';m.id='pmFaq';
    m.innerHTML='<div class="box pmFaqBox" role="dialog" aria-labelledby="pmFaqTitle"><button class="close" type="button" aria-label="Cerrar">×</button>'+
      '<h2 id="pmFaqTitle">Preguntas frecuentes</h2><p class="aboutLead">Respuestas rápidas sobre compras, despacho, recetas y devoluciones.</p>'+
      '<input id="pmFaqSearch" class="pmFaqSearch" type="search" placeholder="Busca tu duda, por ejemplo: despacho a regiones" aria-label="Buscar en preguntas frecuentes">'+
      '<div class="pmFaqCats" id="pmFaqCats"><button type="button" class="active" data-cat="">Todas</button>'+CATS.map(function(c){return '<button type="button" data-cat="'+c[0]+'">'+esc(c[1])+'</button>'}).join('')+'</div>'+
      '<div id="pmFaqList"></div>'+
      '<div class="pmFaqMore"><b>¿No encontraste tu respuesta?</b><p style="margin:6px 0 10px">Nuestro equipo de médicos veterinarios y atención te responde por el Centro de ayuda.</p><button type="button" class="green" id="pmFaqWrite">Escribir al equipo</button></div></div>';
    document.body.appendChild(m);
    m.querySelector('.close').addEventListener('click',function(){closeModal('pmFaq')});
    m.addEventListener('click',function(e){if(e.target===m)closeModal('pmFaq')});
    $('pmFaqSearch').addEventListener('input',renderFaq);
    $('pmFaqCats').addEventListener('click',function(e){var b=e.target.closest('button[data-cat]');if(!b)return;currentCat=b.getAttribute('data-cat');[].forEach.call(this.children,function(x){x.classList.toggle('active',x===b)});$('pmFaqSearch').value='';renderFaq()});
    $('pmFaqList').addEventListener('click',function(e){var b=e.target.closest('.pmHelpAct');if(b)runAct(b.getAttribute('data-act'))});
    $('pmFaqWrite').addEventListener('click',function(){openHelpWith('')});
    renderFaq();
  }
  function openFaq(id){
    buildFaq();$('pmFaq').classList.add('show');
    if(id){currentCat='';$('pmFaqSearch').value='';renderFaq();var d=$('faq-'+id);if(d){d.open=true;d.scrollIntoView({block:'center'})}}
    else $('pmFaqSearch').focus();
  }
  window.openFaq=openFaq;

  /* ---------- asistente automático (sin IA) ---------- */
  var POPULAR=['d2','d1','p1','v1','r1','s1'];
  function byId(id){for(var i=0;i<FAQ.length;i++)if(FAQ[i].id===id)return FAQ[i]}
  function say(html,who){var log=$('pmAsLog'),d=document.createElement('div');d.className='pmMsg '+(who||'bot');d.innerHTML=html;log.appendChild(d);log.scrollTop=log.scrollHeight;return d}
  function chips(ids,lead){return (lead?'<div>'+esc(lead)+'</div>':'')+'<div class="pmChips">'+ids.map(function(id){var f=byId(id);return f?'<button type="button" data-faq="'+f.id+'">'+esc(f.q)+'</button>':''}).join('')+'</div>'}
  function answer(f,others){
    say('<b>'+esc(f.q)+'</b>'+esc(f.a)+'<div>'+actButton(f)+'</div>'+
      (others&&others.length?chips(others,'También te puede servir:'):'')+
      '<div class="pmChips"><button type="button" data-write="1">Hablar con el equipo</button></div>');
  }
  function ask(text){
    text=String(text||'').trim();if(!text)return;
    say(esc(text),'me');
    var found=search(text);
    if(found.length)answer(found[0],found.slice(1,3).map(function(f){return f.id}));
    else say('No encontré una respuesta para eso entre nuestras preguntas frecuentes. Puedes escribirle a nuestro equipo y te responderá por correo.<div class="pmChips"><button type="button" data-write="1">Escribir al equipo</button><button type="button" data-faqpage="1">Ver todas las preguntas</button></div>');
  }
  function buildAssistant(){
    if($('pmAssist'))return;
    var btn=document.createElement('button');btn.type='button';btn.id='pmAskBtn';btn.textContent='🐾 ¿Dudas?';btn.setAttribute('aria-controls','pmAssist');
    var p=document.createElement('section');p.id='pmAssist';p.setAttribute('aria-label','Asistente de ayuda');
    p.innerHTML='<div class="pmAsHead"><div><b>Asistente de Paw Mart</b><small>Respuestas automáticas</small></div><button type="button" aria-label="Cerrar asistente">×</button></div>'+
      '<div class="pmAsLog" id="pmAsLog" aria-live="polite"></div>'+
      '<form class="pmAsForm" id="pmAsForm"><input id="pmAsInput" maxlength="200" autocomplete="off" placeholder="Escribe tu pregunta" aria-label="Tu pregunta"><button type="submit">Enviar</button></form>';
    document.body.appendChild(btn);document.body.appendChild(p);
    function toggle(open){p.classList.toggle('show',open);if(open){if(!$('pmAsLog').children.length){say('Hola. Soy el asistente automático de Paw Mart: busco tu respuesta en nuestras preguntas frecuentes. No soy una persona; si lo necesitas, te dejo escribirle a nuestro equipo.'+chips(POPULAR,'Lo más consultado:'))}$('pmAsInput').focus()}}
    btn.addEventListener('click',function(){toggle(!p.classList.contains('show'))});
    p.querySelector('.pmAsHead button').addEventListener('click',function(){toggle(false)});
    $('pmAsForm').addEventListener('submit',function(e){e.preventDefault();var i=$('pmAsInput');ask(i.value);i.value=''});
    $('pmAsLog').addEventListener('click',function(e){
      var b=e.target.closest('button');if(!b)return;
      if(b.hasAttribute('data-faq')){var f=byId(b.getAttribute('data-faq'));if(f){say(esc(f.q),'me');answer(f)}return}
      if(b.hasAttribute('data-write')){toggle(false);openHelpWith('');return}
      if(b.hasAttribute('data-faqpage')){toggle(false);openFaq();return}
      if(b.classList.contains('pmHelpAct')){toggle(false);runAct(b.getAttribute('data-act'))}
    });
    document.addEventListener('keydown',function(e){if(e.key==='Escape'&&p.classList.contains('show')&&!document.querySelector('.modal.show'))toggle(false)});
    window.pmOpenAssistant=function(){toggle(true)};
  }

  /* ---------- enlaces en la tienda ---------- */
  function addLinks(){
    var help=document.querySelector('.top .helpLink:not(.pmTrackLink)');
    if(help&&!$('pmFaqTop')){var b=document.createElement('button');b.type='button';b.id='pmFaqTop';b.className='helpLink';b.textContent='Preguntas frecuentes';b.addEventListener('click',function(){openFaq()});help.parentNode.insertBefore(b,help)}
    var fh=document.querySelector('.pm-footer .footerHelpButton');
    if(fh&&!$('pmFaqFoot')){var f=document.createElement('button');f.type='button';f.id='pmFaqFoot';f.className='footerHelpButton';f.textContent='Preguntas frecuentes';f.addEventListener('click',function(){openFaq()});fh.parentNode.insertBefore(f,fh)}
    var form=$('helpForm');
    if(form&&!$('pmHelpFaqNote')){var n=document.createElement('div');n.id='pmHelpFaqNote';n.className='pmHelpFaqNote';n.innerHTML='Antes de escribirnos, revisa si tu duda está en las <button type="button" class="pmFaqLink">preguntas frecuentes</button>.';n.querySelector('button').addEventListener('click',function(){closeModal('helpModal');openFaq()});form.parentNode.insertBefore(n,form)}
  }

  function init(){
    addStyles();buildAssistant();addLinks();
    if(/^#(preguntas-frecuentes|faq)$/i.test(location.hash))openFaq();
  }
  if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',init);else init();
})();
