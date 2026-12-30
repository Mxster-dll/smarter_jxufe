(() => {
  const root = document.querySelector('#preview');
  const frame = root.querySelector('iframe');
  const panel = root.querySelector('.loading');
  const shot=panel.querySelector('img');
  const needsApp=root.querySelectorAll('.paint button,#shade,#reset');
  for(const control of needsApp) control.disabled=true;
  frame.tabIndex=-1;
  const retry = panel.querySelector('button');
  const note = root.querySelector('.feedback');
  const modes = [...root.querySelectorAll('[data-scene]')];
  const colors = [...root.querySelectorAll('[data-accent]')];
  const zoom = document.getElementById('zoom');
  const shade = document.getElementById('shade');
  let current = modes[0], accent = colors[0], dark = false, ready = false, timer;
  const send = action => {
    if (ready) frame.contentWindow.postMessage({demo:'sjxufe',action},location.origin);
  };
  function select(list, chosen) {
    for(const option of list) option.setAttribute('aria-pressed',String(option===chosen));
  }
  function change(btn, message) {
    if(!ready && current!==btn){
      shot.src=btn.dataset.scene+'.webp';
      shot.alt=btn.querySelector('b').textContent+'界面截图';
      if(!matchMedia('(prefers-reduced-motion: reduce)').matches)
        shot.animate([{opacity:.6,transform:'translateX(8px)'},{opacity:1,transform:'none'}],{duration:220});
    }
    current = btn;
    select(modes,btn);
    note.textContent = message || btn.querySelector('small').textContent;
    if (!matchMedia('(prefers-reduced-motion: reduce)').matches)
      note.animate([{opacity:0,transform:'translateY(5px)'},{opacity:1,transform:'none'}],{duration:260});
  }
  function load(force = false) {
    if(frame.hasAttribute('src') && !force) return;
    ready=false;
    retry.hidden=true;
    panel.hidden=false;
    panel.querySelector('span').textContent='界面预览 · 正在加载交互';
    frame.src='play/index.html';
    clearTimeout(timer);
    timer=setTimeout(()=>{
      panel.querySelector('span').textContent='界面预览 · 交互仍在加载';
      retry.hidden=false;
    },25000);
  }
  retry.onclick=()=>load(true);
  window.addEventListener('message',e=>{
    if(e.source!==frame.contentWindow || e.origin!==location.origin || e.data?.demo!=='sjxufe') return;
    const {scene,text}=e.data;
    if(text==='ready'){
      ready=true;
      clearTimeout(timer);
      frame.tabIndex=0;
      for(const control of needsApp) control.disabled=false;
      panel.hidden=true;
      send(current.dataset.scene);
      send(accent.dataset.accent);
      send(dark?'dark':'light');
      return;
    }
    const button=modes.find(b=>b.dataset.scene===scene);
    if(button) change(button,text);
  });
  for(const btn of modes) btn.onclick=()=>{
    change(btn);
    load();
    send(btn.dataset.scene);
  };
  for(const btn of colors) btn.onclick=()=>{
    accent=btn;
    select(colors,btn);
    send(btn.dataset.accent);
  };
  shade.onclick=()=>{
    dark=!dark;
    shade.textContent=dark?'浅色':'深色';
    send(dark?'dark':'light');
  };
  document.getElementById('reset').onclick=()=>send('reset');
  function expand(on){
    root.classList.toggle('zoom',on);
    zoom.textContent=on?'收起 ↙':'放大 ↗';
    zoom.setAttribute('aria-expanded',String(on));
    for(const el of document.querySelectorAll('body > :not(main),main > :not(#preview)')) {
      if(el.matches('nav,section,header,footer,a,button,div')) el.inert=on;
    }
  }
  zoom.onclick=()=>expand(!root.classList.contains('zoom'));
  document.addEventListener('keydown',e=>{
    if(e.key==='Escape' && root.classList.contains('zoom')) expand(false);
  });
  for(const link of root.querySelectorAll('a')) link.addEventListener('click',()=>expand(false));
  for(const link of document.querySelectorAll('a[href="#preview"]')) link.addEventListener('click',()=>load());
  const observer=new IntersectionObserver(entries=>{
    if(entries.some(e=>e.isIntersecting)){
      load();
      observer.disconnect();
    }
  },{rootMargin:'0px'});
  observer.observe(root);
})();
