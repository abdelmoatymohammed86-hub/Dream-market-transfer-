const C='dreams-v8',F=["./", "./index.html", "./config.js", "./manifest.webmanifest", "./apple-touch-icon.png", "./dreams-market-icon.webp", "./favicon-32.png", "./icon-192.png", "./icon-512.png", "./icon-maskable-512.png", "./splash-desktop.webp", "./splash-mobile.webp", "./splash-tablet.webp"];
self.addEventListener('install',e=>{e.waitUntil(caches.open(C).then(c=>c.addAll(F)));self.skipWaiting()});
self.addEventListener('activate',e=>{e.waitUntil(caches.keys().then(k=>Promise.all(k.filter(x=>x!==C).map(x=>caches.delete(x)))));self.clients.claim()});
self.addEventListener('fetch',e=>{const r=e.request,u=new URL(r.url);if(r.method!=='GET'||u.origin!==location.origin)return;
const net=r.mode==='navigate'||/\.(html|js|webmanifest)$/.test(u.pathname)||u.pathname.endsWith('/');
if(net){e.respondWith(fetch(r).then(x=>{const c=x.clone();caches.open(C).then(h=>h.put(r,c));return x}).catch(()=>caches.match(r).then(m=>m||caches.match('./index.html'))))}
else e.respondWith(caches.match(r).then(m=>m||fetch(r)))});
