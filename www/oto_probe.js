(function(){
  if (window.top !== window) return;
  var t0 = Date.now(), L = window.__oto = [], put = function(x){ L.push((Date.now()/1000).toFixed(3) + ' ' + x); };
  var O = window.AudioContext; if (O) { window.AudioContext = class extends O { constructor(...a){ super(...a); window.__ctx = this; put('NEWCTX'); } }; }
  ['blur','focus','pagehide'].forEach(function(k){ window.addEventListener(k, function(e){ if (e.target === window) put('WIN ' + k); }); });
  document.addEventListener('visibilitychange', function(){ put('HIDDEN ' + document.hidden); });
  var was = '';
  setInterval(function(){ var c = window.__ctx, g = c && c.__m ? c.__m.gain.value.toFixed(3) : '-', s = (c ? c.state : '-') + ' g=' + g + ' focus=' + document.hasFocus(); if (s !== was) { was = s; put(s); } }, 15);
})();
