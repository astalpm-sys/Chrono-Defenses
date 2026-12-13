/* Paw Mart: fichas de cuidado por especie (contenido fijo, sin base de datos) */
(function(){
  'use strict';
  function $(id){return document.getElementById(id)}
  function esc(v){return String(v==null?'':v).replace(/[&<>"']/g,function(c){return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]})}

  /* Cada ficha: id, especie del catálogo, título, resumen y secciones [título, [puntos]]. */
  var CARE=[
    {id:'perros',species:'Perros',icon:'🐕',title:'Perros',lead:'Lo básico para un perro sano en cada etapa de su vida.',sections:[
      ['Alimentación',['Usa un alimento completo para su etapa: cachorro, adulto o senior.','La porción depende de su peso, edad y actividad. Revisa la tabla del envase y ajusta con tu veterinario.','Evita cambios bruscos de alimento: mezcla el nuevo con el anterior durante unos 7 días.']],
      ['Agua e higiene',['Agua fresca y limpia todo el día.','Cepilla su pelo según el tipo de manto y revisa orejas y uñas cada semana.','La higiene dental (cepillado o productos dentales) ayuda a prevenir enfermedad periodontal.']],
      ['Salud preventiva',['Vacunas y desparasitación interna y externa según el calendario que indique tu veterinario.','Un control veterinario al menos una vez al año, y más seguido en cachorros y perros mayores.','Conversa con tu veterinario sobre la esterilización.']],
      ['No le des',['Chocolate, uvas o pasas, cebolla, ajo ni productos con xilitol (algunos chicles y dulces).','Huesos cocidos, que pueden astillarse.','Medicamentos de personas, como paracetamol o ibuprofeno, salvo que lo indique tu veterinario.']],
      ['Ve al veterinario si',['Vomita o tiene diarrea por más de un día, o hay sangre.','Deja de comer, está decaído o le cuesta respirar.','Tiene el abdomen hinchado y duro, o intenta vomitar sin lograrlo: es una urgencia.']]
    ]},
    {id:'gatos',species:'Gatos',icon:'🐈',title:'Gatos',lead:'Los gatos esconden bien sus molestias: los cambios pequeños importan.',sections:[
      ['Alimentación',['Son carnívoros estrictos: usa alimento formulado para gatos, nunca alimento de perro.','El alimento húmedo ayuda a que tomen más agua.','Evita el sobrepeso: mide las porciones y limita los premios.']],
      ['Agua y arenero',['Agua fresca en varios lugares; muchos gatos prefieren fuentes con agua en movimiento.','Ten un arenero por gato y uno extra, limpio cada día y en un lugar tranquilo.','Un rascador y lugares altos les ayudan a mantenerse activos y sin estrés.']],
      ['Salud preventiva',['Vacunas y desparasitación según el calendario de tu veterinario, aunque no salga de casa.','Control veterinario al menos una vez al año.','Conversa con tu veterinario sobre la esterilización.']],
      ['No le des',['Antiparasitarios hechos para perros: algunos son muy tóxicos para gatos.','Paracetamol u otros medicamentos de personas.','Lirios (la planta y su polen), cebolla, ajo ni chocolate.']],
      ['Ve al veterinario si',['Va muchas veces al arenero y orina poco o nada, sobre todo si es macho: es una urgencia.','Deja de comer por más de un día.','Vomita seguido, respira con la boca abierta o está escondido y decaído.']]
    ]},
    {id:'aves',species:'Aves',icon:'🐦',title:'Aves',lead:'Las aves disimulan cuando están enfermas, así que observa su rutina.',sections:[
      ['Alimentación',['La base de la dieta depende de la especie. Pregunta a tu veterinario cuál le corresponde.','En loros y periquitos, una dieta solo de semillas suele ser incompleta; se complementa con pellets y verduras.','Retira cada día la fruta y verdura fresca que no comió.']],
      ['Ambiente',['Jaula amplia para que pueda abrir las alas, con perchas de distintos grosores.','Luz natural, sin corrientes de aire ni sol directo todo el día.','Limpia bebedero y comedero a diario y la jaula cada semana.']],
      ['Salud preventiva',['Un control con un veterinario que atienda aves al llegar a casa y luego una vez al año.','Pésala si puedes: bajar de peso es una señal temprana de enfermedad.']],
      ['Evita',['Palta, chocolate, cafeína y comida con sal.','Humo de sartenes antiadherentes muy calientes, aerosoles y velas aromáticas cerca de ella.']],
      ['Ve al veterinario si',['Pasa mucho tiempo esponjada y quieta, o duerme más de lo normal.','Mueve la cola al respirar o respira con el pico abierto.','Cambian el color o la consistencia de sus fecas, o deja de comer.']]
    ]},
    {id:'roedores',species:'Roedores',icon:'🐹',title:'Roedores',lead:'Hámsteres, cobayos, ratones, ratas, jerbos y chinchillas tienen necesidades distintas.',sections:[
      ['Alimentación',['Usa alimento formulado para su especie.','Los cobayos necesitan vitamina C todos los días porque no la producen, y heno siempre disponible.','Sus dientes crecen toda la vida: el heno y los objetos para roer ayudan a desgastarlos.']],
      ['Ambiente',['Jaula amplia, con escondite y sustrato sin polvo. Evita el aserrín de pino o cedro.','Los cobayos y las ratas son sociables y viven mejor en pareja o grupo; el hámster sirio vive solo.','Las chinchillas se limpian con baño de arena especial, no con agua, y sufren con el calor.']],
      ['Salud preventiva',['Un control con un veterinario que atienda exóticos al llegar a casa y luego una vez al año.','Revisa sus dientes, uñas y peso con frecuencia.']],
      ['Ve al veterinario si',['Deja de comer o baja de peso.','Babea, tiene los dientes muy largos o le cuesta masticar.','Tiene diarrea, respira con ruido o tiene secreción en ojos o nariz.']]
    ]},
    {id:'conejos',species:'Conejos',icon:'🐇',title:'Conejos',lead:'Un conejo sano come heno casi todo el día.',sections:[
      ['Alimentación',['Heno ilimitado: debe ser la mayor parte de su dieta.','Verduras de hoja cada día, pellets en cantidad limitada y fruta solo como premio ocasional.','Agua fresca siempre disponible.']],
      ['Ambiente',['Necesita espacio para correr y saltar fuera de la jaula todos los días.','Toma al conejo sosteniendo su cuerpo y patas traseras; nunca lo levantes de las orejas.','Protege los cables: le gusta roerlos.']],
      ['Salud preventiva',['Control veterinario al menos una vez al año, con revisión de dientes.','Conversa con tu veterinario sobre la esterilización y las vacunas que corresponden en tu zona.']],
      ['Ve al veterinario si',['No come o no hace cacas por más de 12 horas: es una urgencia.','Tiene la cabeza inclinada, babea o le cuesta masticar.','Está quieto, encorvado y con el abdomen inflamado.']]
    ]},
    {id:'peces',species:'Peces',icon:'🐟',title:'Peces',lead:'En un acuario, cuidar a los peces es cuidar el agua.',sections:[
      ['Antes de traerlos',['Instala y deja funcionar el acuario con filtro antes de agregar peces, para que se forme el ciclo del agua.','Elige el tamaño del acuario según los peces adultos, no según su tamaño al comprarlos.','Averigua si tu especie es de agua fría o tropical, y si necesita calefactor.']],
      ['Agua',['Haz cambios parciales de agua de forma regular, sin cambiar toda el agua de una vez.','Usa acondicionador para quitar el cloro del agua de la llave.','Un kit de análisis te ayuda a vigilar amoníaco, nitritos y pH.']],
      ['Alimentación',['Dales solo lo que comen en pocos minutos, una o dos veces al día.','La comida que sobra ensucia el agua y enferma a los peces.']],
      ['Pide ayuda si',['Boquean en la superficie o se quedan quietos en el fondo.','Aparecen puntos blancos, manchas, aletas pegadas o deshilachadas.','Nadan de forma extraña o se mueren varios en pocos días.']]
    ]}
  ];
  window.pmCare=CARE;

  function addStyles(){
    if($('pmCareCss'))return;
    var st=document.createElement('style');st.id='pmCareCss';
    st.textContent=
      '.pmCareBox{width:min(820px,100%);max-height:calc(100dvh - 32px);overflow-y:auto;position:relative}'+
      '.pmCareBox h2{margin:0 40px 6px 0}'+
      '.pmCareTabs{display:flex;flex-wrap:wrap;gap:6px;margin:12px 0}.pmCareTabs button{background:#eef4ef;color:var(--g,#06452f);border-radius:18px;padding:8px 13px;font-weight:800;font-size:14px}'+
      '.pmCareTabs button.active{background:var(--g,#06452f);color:#fff}'+
      '.pmCareLead{font-size:16px;font-weight:700;color:var(--g,#06452f);margin:4px 0 10px}'+
      '.pmCareGrid{display:grid;grid-template-columns:repeat(auto-fit,minmax(230px,1fr));gap:10px}'+
      '.pmCareCard{border:1px solid var(--line,#e7e9e5);border-radius:14px;padding:12px 14px;background:#fff}'+
      '.pmCareCard h3{margin:0 0 6px;font-size:15px;color:var(--g,#06452f)}.pmCareCard ul{margin:0;padding-left:18px;line-height:1.45}.pmCareCard li{margin:4px 0}'+
      '.pmCareCard.alert{border-color:#f0c8b8;background:#fff7f3}.pmCareCard.alert h3{color:#9a3412}'+
      '.pmCareFoot{display:flex;flex-wrap:wrap;gap:10px;align-items:center;justify-content:space-between;margin-top:14px;padding:12px 14px;border-radius:12px;background:#f6f8f5}'+
      '.pmCareFoot small{color:var(--muted,#66756d);flex:1 1 260px}'+
      '.pmCareLinkRow{margin:10px 0 0;text-align:center}.pmCareLinkRow button{background:none;color:var(--g2,#08734a);font-weight:800;text-decoration:underline;padding:4px}';
    document.head.appendChild(st);
  }

  var current=CARE[0].id;
  function render(){
    var s=CARE.filter(function(c){return c.id===current})[0]||CARE[0];
    [].forEach.call($('pmCareTabs').children,function(b){var on=b.getAttribute('data-id')===s.id;b.classList.toggle('active',on);b.setAttribute('aria-selected',on?'true':'false')});
    $('pmCareBody').innerHTML='<p class="pmCareLead">'+esc(s.icon+' '+s.lead)+'</p><div class="pmCareGrid">'+
      s.sections.map(function(sec){var alert=/^(Ve al veterinario|Pide ayuda)/.test(sec[0]);
        return '<section class="pmCareCard'+(alert?' alert':'')+'"><h3>'+esc(sec[0])+'</h3><ul>'+sec[1].map(function(p){return '<li>'+esc(p)+'</li>'}).join('')+'</ul></section>'}).join('')+'</div>'+
      '<div class="pmCareFoot"><small>Información general preparada por Paw Mart. No reemplaza la consulta con tu médico veterinario. Ante una urgencia, acude a un centro veterinario.</small>'+
      '<button type="button" class="green" id="pmCareShop" data-species="'+esc(s.species)+'">Ver productos para '+esc(s.title.toLowerCase())+'</button></div>';
  }
  function build(){
    if($('pmCare'))return;
    var m=document.createElement('div');m.className='modal';m.id='pmCare';
    m.innerHTML='<div class="box pmCareBox" role="dialog" aria-labelledby="pmCareTitle"><button class="close" type="button" aria-label="Cerrar">×</button>'+
      '<h2 id="pmCareTitle">Fichas de cuidado</h2><p class="aboutLead">Consejos básicos por especie para el día a día de tu mascota.</p>'+
      '<div class="pmCareTabs" id="pmCareTabs" role="tablist">'+CARE.map(function(c){return '<button type="button" role="tab" data-id="'+c.id+'">'+esc(c.icon+' '+c.title)+'</button>'}).join('')+'</div>'+
      '<div id="pmCareBody"></div></div>';
    document.body.appendChild(m);
    m.querySelector('.close').addEventListener('click',function(){closeModal('pmCare')});
    m.addEventListener('click',function(e){if(e.target===m)closeModal('pmCare')});
    $('pmCareTabs').addEventListener('click',function(e){var b=e.target.closest('button[data-id]');if(!b)return;current=b.getAttribute('data-id');render()});
    $('pmCareBody').addEventListener('click',function(e){var b=e.target.closest('#pmCareShop');if(!b)return;closeModal('pmCare');
      var sp=b.getAttribute('data-species');if(typeof choose==='function')choose(sp)});
    render();
  }
  function openCare(id){
    build();
    if(id&&CARE.some(function(c){return c.id===id}))current=id;
    render();$('pmCare').classList.add('show');
  }
  window.openCare=openCare;

  function addLinks(){
    var tiles=$('speciesTiles');
    if(tiles&&!$('pmCareRow')){var r=document.createElement('div');r.id='pmCareRow';r.className='pmCareLinkRow';
      r.innerHTML='<button type="button">¿Cómo cuidar a tu mascota? Mira nuestras fichas de cuidado por especie</button>';
      r.querySelector('button').addEventListener('click',function(){openCare()});tiles.parentNode.insertBefore(r,tiles.nextSibling)}
    var fh=document.querySelector('.pm-footer .footerHelpButton');
    if(fh&&!$('pmCareFoot')){var f=document.createElement('button');f.type='button';f.id='pmCareFoot';f.className='footerHelpButton';f.textContent='Fichas de cuidado';f.addEventListener('click',function(){openCare()});fh.parentNode.insertBefore(f,fh)}
  }
  function fromHash(){
    var m=/^#(?:fichas-de-cuidado|cuidados)(?:-([a-z]+))?$/i.exec(location.hash);
    if(m)openCare(m[1]&&m[1].toLowerCase());
  }
  function init(){addStyles();addLinks();fromHash()}
  if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',init);else init();
})();
