/* Paw Mart · Rediseño A: ajustes de comportamiento ligados al nuevo diseño. */
(function(){
  'use strict';
  function $(id){return document.getElementById(id)}
  // Las tarjetas de especie de la portada filtran por especie (no por la categoría antigua).
  window.choose=function(species){
    var a=$('animalType'),legacy=$('category');
    if(legacy)legacy.value='';
    if(a){
      if(!Array.prototype.some.call(a.options,function(o){return o.value===species})){var o=document.createElement('option');o.value=o.textContent=species;a.appendChild(o)}
      a.value=species;
    }
    if(typeof render==='function')render();
    var shop=$('shop');if(shop)shop.scrollIntoView({behavior:'smooth'});
  };
  // «Ordenar por» se muestra junto al conteo de resultados.
  function moveSort(){
    var sort=$('sortBy'),head=document.querySelector('.pmResultsHead');
    if(!sort||!head)return false;
    var label=sort.closest('label');if(label&&label.parentNode!==head)head.appendChild(label);
    return true;
  }
  if(!moveSort())document.addEventListener('DOMContentLoaded',moveSort);
})();
