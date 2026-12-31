(function(){ try {
  localStorage.setItem('irotoha.aidev.v1','1'); localStorage.setItem('irotoha.welcome.seen','1');
  var d=new Date(), t=d.getFullYear()+'-'+String(d.getMonth()+1).padStart(2,'0')+'-'+String(d.getDate()).padStart(2,'0');
  localStorage.setItem('irotoha.single.v1', JSON.stringify({ card:{birth:'1994-07-20',no:11,at:'2026-10-01',picked:'2026-10-01'}, answers:{}, soundAsked:1, seLv:2, bgmLv:3,
    tour:{today:1,kyou:1,uranau:1,iro:1,zukan:1,niwa:1,fruit:1}, push:{on:false}, openDays:5, bgmListen:{rep:'all',ks:{rain:3}},
    fruit:{inv:{green:3},seen:{green:'old'},keep:{},shard:{},log:[],day:{},logins:3,lastLogin:t,bonus:{}} }));
  location.href='https://irotoha.com/?source=ios&aidev=1'; return 'ok'; } catch(e) { return 'x '+e; } })()
