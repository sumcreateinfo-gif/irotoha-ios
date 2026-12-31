const log=[], nap=(ms)=>new Promise((r)=>setTimeout(r,ms)), vis=(e)=>e&&e.getClientRects().length>0;
window.__ev=[]; const T0=Date.now(), ev=(x)=>window.__ev.push(Math.round(Date.now()/1000)+' '+x);
const np=window.Capacitor.nativePromise.bind(window.Capacitor); window.Capacitor.nativePromise=(p,m,a)=>{ const r=np(p,m,a); if(m==='listen') r.then((v)=>ev('LISTEN '+JSON.stringify(a)+' -> '+JSON.stringify(v)),(e)=>ev('LISTEN_ERR '+JSON.stringify(a)+' '+(e&&e.message||e))); return r; };
document.addEventListener('visibilitychange',()=>ev('HIDDEN '+document.hidden));
setInterval(()=>{ const L=window.irotohaSound.listen; ev('TICK '+L.now()+' '+L.time().t.toFixed(1)+' '+L.paused()); },10000);
window.__au=[]; const O=window.Audio; window.Audio=function(s){ const a=s===undefined?new O():new O(s); window.__au.push(a); for(const k of ['play','playing','pause','ended','waiting','stalled','error','loadedmetadata']) a.addEventListener(k,()=>ev(k+' '+(a.src||'-').split('/').pop().split('?')[0]+' '+a.currentTime.toFixed(1))); return a; }; window.Audio.prototype=O.prototype;
const pops=()=>{ for(const b of document.querySelectorAll('button')) if(/^(とじる|閉じる|実を受けとる|はじめる|つづける|ひらく)$/.test((b.textContent||'').trim())&&vis(b)) b.click(); };
const nav=(v)=>{ const h=history.state||{}, st={irotoha:v,i:(Number(h.i)||0)+1,tab:h.tab}; history.pushState(st,''); dispatchEvent(new PopStateEvent('popstate',{state:st})); };
try {
  for(let i=0;i<8&&document.body.getAttribute('data-view')!=='zukan';i++){ pops(); await nap(500); nav('zukan'); await nap(1500); }
  log.push('view='+document.body.getAttribute('data-view')); pops(); await nap(500);
  const bk=[...document.querySelectorAll('.v1129-zk-book')].find((b)=>/BGM/.test(b.textContent)); log.push('book='+!!bk); bk.click(); await nap(2500);
  const rows=[...document.querySelectorAll('.v1204-bgm-row')].filter(vis); log.push('rows='+rows.length); const r=rows[0]; (r.matches('button')?r:r.querySelector('button')||r).click(); await nap(4000);
  const L=window.irotohaSound.listen; log.push('now='+L.now()+' paused='+L.paused());
  let tm=[...document.querySelectorAll('.bm-timer')].find(vis);
  if(!tm){ const m=document.querySelector('.v1207-mini-open'); if(m) m.click(); await nap(2000); tm=[...document.querySelectorAll('.bm-timer')].find(vis); }
  const au=()=>window.__au.map((a)=>(a.src||'').split('/').slice(-2).join('/').split('?')[0]+':'+(a.paused?'pause':a.currentTime.toFixed(1))).join(',');
  log.push('au1='+au());
  log.push('timer='+!!tm); if(tm){ tm.click(); await nap(1200); const c=[...document.querySelectorAll('button')].filter(vis).find((b)=>/^30分/.test((b.textContent||'').trim())); log.push('30='+!!c); if(c) c.click(); await nap(800); log.push('left='+(document.querySelector('.bm-tm-left')||{}).textContent); }
  await nap(1500); log.push('au2='+au());
  log.push('native='+!!L.native()+' t='+JSON.stringify(L.time())+' vol='+L.vol());
  log.push('shell='+typeof window.irotohaAudioListen); try{ const q=navigator.audioSession; log.push('type='+(q?Object.getOwnPropertyDescriptor(Object.getPrototypeOf(q),'type').get.call(q):'none')); }catch(e){ log.push('type? '+e); }
} catch(e){ log.push('x '+e); }
return log.join(' / ');
