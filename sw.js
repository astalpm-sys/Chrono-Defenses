const CACHE_NAME = 'defensas-pwa-v11';
const APP_FILES = ['./','./index.html','./manifest.webmanifest','./icon.svg'];
const PDFJS_FILES = [
 'https://cdn.jsdelivr.net/npm/pdfjs-dist@4.10.38/build/pdf.mjs',
 'https://cdn.jsdelivr.net/npm/pdfjs-dist@4.10.38/build/pdf.worker.mjs'
];
self.addEventListener('install', event => {
 event.waitUntil((async()=>{
  const cache=await caches.open(CACHE_NAME);
  await cache.addAll(APP_FILES);
  for(const url of PDFJS_FILES){try{await cache.add(url)}catch(e){}}
  self.skipWaiting();
 })());
});
self.addEventListener('activate',event=>{
 event.waitUntil((async()=>{
  const keys=await caches.keys();
  await Promise.all(keys.filter(k=>k!==CACHE_NAME).map(k=>caches.delete(k)));
  await self.clients.claim();
 })());
});
self.addEventListener('fetch',event=>{
 const url=new URL(event.request.url);
 if(event.request.method!=='GET')return;
 if(url.origin===self.location.origin||url.hostname==='cdn.jsdelivr.net'){
  event.respondWith((async()=>{
   const cache=await caches.open(CACHE_NAME);
   const isPawMart=url.pathname.includes('/paw-mart/');
   if(isPawMart){
    try{
     const response=await fetch(event.request,{cache:'no-store'});
     if(response&&(response.ok||response.type==='opaque'))cache.put(event.request,response.clone()).catch(()=>{});
     return response;
    }catch(err){return await cache.match(event.request)||Response.error()}
   }
   const isPage=event.request.mode==='navigate'||/\/(index\.html)?$/.test(url.pathname);
   if(isPage&&url.origin===self.location.origin){
    try{
     const response=await fetch(event.request,{cache:'no-store'});
     if(response&&response.ok)cache.put(event.request,response.clone()).catch(()=>{});
     return response;
    }catch(err){return await cache.match(event.request)||await cache.match('./index.html')||Response.error()}
   }
   const cached=await cache.match(event.request);
   if(cached)return cached;
   try{
    const response=await fetch(event.request);
    if(response&&(response.ok||response.type==='opaque'))cache.put(event.request,response.clone()).catch(()=>{});
    return response;
   }catch(err){return cached||Response.error()}
  })());
 }
});