// Two flowing ribbons, sampled along their own paths and lit at the folds.
(() => {
  const canvas = document.querySelector('#lights');
  const ctx = canvas.getContext('2d');
  if (!ctx) return;
  const motion = matchMedia('(prefers-reduced-motion: reduce)');
  let w, h, sky, frame, visible = true, last = 0, mx = 0, my = 0;
  let phase = 0;
  const dark = () => document.documentElement.classList.contains('night');
  function size() {
    w = canvas.clientWidth;
    h = canvas.clientHeight;
    const scale = Math.min(1.6, devicePixelRatio, 2600/w);
    canvas.width = Math.round(w*scale);
    canvas.height = Math.round(h*scale);
    ctx.setTransform(scale,0,0,scale,0,0);
    sky = document.createElement('canvas');
    sky.width = canvas.width;
    sky.height = canvas.height;
    const s = sky.getContext('2d');
    s.scale(scale,scale);
    let seed = 337;
    function random() {
      seed = seed * 16807 % 2147483647;
      return seed / 2147483647;
    }
    for (let i=0; i<w*h/1180; i++) {
      const x = w*random(), y = h*random(), r = random()**4*1.16 + .22;
      s.globalAlpha = .14 + .65*random();
      s.fillStyle = dark() ? '#d3deff' : '#7783dc';
      s.beginPath();
      s.arc(x,y,r,0,Math.PI*2);
      s.fill();
      if (i%57===0) {
        s.fillRect(x-4,y-.4,8,.8);
        s.fillRect(x-.4,y-4,.8,8);
      }
    }
    draw();
  }
  function draw() {
    ctx.clearRect(0,0,w,h);
    ctx.drawImage(sky,0,0,w,h);
    const night = dark();
    ctx.globalCompositeOperation = night ? 'lighter' : 'source-over';
    const mobile = w<=850;
    const wave = (x,k,layer) => {
      const a = 2*Math.PI*x + Math.sin(phase*.5)*.1;
      const offset = Math.sin(a*1.6 + phase + k*1.5)*.018;
      const y = layer ? .85-.29*x + .15*Math.sin(a-.8) + k*.13*Math.cos(a+.5)
        : .77-.22*x + .18*Math.sin(a-1.15) + k*.115*Math.cos(a-1.7);
      return ((mobile ? .41 + .57*y : y) + offset)*h + my*14;
    };
    for(let layer=0;layer<2;layer++) {
      const grad=ctx.createLinearGradient(0,0,w,0);
      const colors = layer ? ['#193be0','#284be9','#368aff','#18badc','#3471ff'] : ['#5744ef','#7b43ff','#b455e9','#5657f9','#7138d3'];
      colors.forEach((c,i)=>grad.addColorStop(i/4,c));
      ctx.strokeStyle=grad;
      ctx.fillStyle=grad;
      for (let row=0;row<51;row++) {
        const k=row/25-1;
        ctx.beginPath();
        for(let i=0;i<=140;i++) ctx.lineTo(w*i/140,wave(i/140,k,layer));
        ctx.lineWidth = row===25 ? 1.8 : .72;
        ctx.globalAlpha = (.045 + .32*(1-Math.abs(k))**3)*(night?1:.65);
        ctx.stroke();
        if (row%2===0) {
          ctx.globalAlpha= .55*(1-Math.abs(k))+.07;
          for(let i=0;i<130;i++) {
            const x=((i+.5*k)/130+phase*.024+1)%1;
            const r=(i%11===0?2.4:1.3);
            ctx.fillRect(x*w,wave(x,k,layer),r,r);
          }
        }
      }
    }
    ctx.globalCompositeOperation='source-over';
    ctx.globalAlpha=1;
  }
  function tick(now) {
    if (now-last>52) {
      phase+=Math.min(100,now-last)*.00055;
      last=now;
      my+=(mx-my)*.13;
      draw();
    }
    frame=requestAnimationFrame(tick);
  }
  function sync() {
    cancelAnimationFrame(frame);
    if(visible&&!document.hidden&&!motion.matches) frame=requestAnimationFrame(tick);
  }
  new ResizeObserver(size).observe(canvas);
  new IntersectionObserver(([entry])=>{visible=entry.isIntersecting;sync();}).observe(canvas);
  canvas.parentElement.addEventListener('pointermove',e=>{mx=e.clientY/h-.5;});
  window.addEventListener('skychange',size);
  document.addEventListener('visibilitychange',sync);
  motion.addEventListener('change',sync);
  size();
})();
