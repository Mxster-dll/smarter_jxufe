// The shore is the common baseline for the library, trees, bridge and reflection.
(() => {
  const canvas = document.querySelector('#lake');
  const ctx = canvas.getContext('2d');
  if (!ctx) return;
  const library = new Image();
  library.src = 'library.png';
  let frame;
  function repaint() {
    cancelAnimationFrame(frame);
    frame = requestAnimationFrame(paint);
  }
  library.onload = repaint;
  new ResizeObserver(repaint).observe(canvas);
  window.addEventListener('skychange', repaint);

  function paint() {
    const w = canvas.clientWidth, h = canvas.clientHeight;
    if (!w || !h) return;
    const dpr = Math.min(2, window.devicePixelRatio || 1, 3200 / w);
    const night = document.documentElement.classList.contains('night');
    const mobile = w <= 800;
    const shore = Math.floor(h * (mobile ? .813 : .783));
    const depth = h - shore;
    const width = mobile ? Math.min(w * .77, h * .45) : Math.min(w * .426, h * .773, 740);
    const height = width * .723;
    const cx = mobile ? w / 2 : w / 2 + Math.min(w * .216, 324);
    const u = Math.min(h / 760, w / 950);
    canvas.width = Math.round(w * dpr);
    canvas.height = Math.round(h * dpr);
    ctx.scale(dpr, dpr);
    let seed = 2616;
    const rand = () => (seed = seed * 16807 % 2147483647) / 2147483647;
    const color = (day, dark) => night ? dark : day;
    function gradient(y, end, stops) {
      const g = ctx.createLinearGradient(0, y, 0, end);
      stops.forEach(([offset, fill]) => g.addColorStop(offset, fill));
      return g;
    }
    function box(x, y, a, b, fill) {
      ctx.fillStyle = fill;
      ctx.fillRect(x, y, a, b);
    }
    function oval(x, y, a, b, fill) {
      ctx.fillStyle = fill;
      ctx.beginPath();
      ctx.ellipse(x, y, a, b, 0, 0, Math.PI * 2);
      ctx.fill();
    }
    function glow(x, y, radius, fill) {
      const g = ctx.createRadialGradient(x, y, 0, x, y, radius);
      g.addColorStop(0, fill);
      g.addColorStop(1, fill.slice(0, 7) + '00');
      box(x - radius, y - radius, radius * 2, radius * 2, g);
    }
    box(0, 0, w, h, gradient(0, shore, night
      ? [[0, '#0b2046'], [.64, '#244c83'], [1, '#819bca']]
      : [[0, '#98d6ff'], [.62, '#d6f1ff'], [1, '#fffce9']]));
    glow(w * .18, h * .32, w * .68, color('#ffffffb3', '#0b204694'));
    const sunX = cx + width * .28, sunY = shore - height * .86;
    glow(sunX, sunY, width * .55, color('#fffadbde', '#90c6ff6b'));
    if (night) {
      for (let i = 0; i < 145; i++) {
        const r = rand() * 1.2;
        oval(rand() * w, rand() * shore * .84, r, r, '#fff9');
      }
      oval(sunX, sunY, width * .046, width * .046, '#fff9e0');
      glow(sunX, sunY, width * .14, '#fff8c852');
    }
    function cloud(x, y, size, alpha) {
      ctx.save();
      ctx.translate(x, y);
      ctx.scale(size, size);
      ctx.globalAlpha = alpha * (night ? .18 : 1);
      const fill = gradient(-80, 8, [[0, '#fff'], [.6, '#ffffffcc'], [1, '#ffffff00']]);
      ctx.beginPath();
      ctx.moveTo(-235, 0);
      ctx.bezierCurveTo(-210, -7, -185, -4, -159, -13);
      ctx.bezierCurveTo(-123, -30, -111, -24, -98, -23);
      ctx.bezierCurveTo(-85, -42, -67, -42, -56, -39);
      ctx.bezierCurveTo(-40, -95, 32, -98, 53, -41);
      ctx.bezierCurveTo(80, -54, 105, -41, 118, -24);
      ctx.bezierCurveTo(160, -27, 159, -7, 234, -3);
      ctx.lineTo(246, 8);
      ctx.lineTo(-235, 8);
      ctx.fillStyle = fill;
      ctx.fill();
      ctx.restore();
    }
    cloud(w * .02, h * .28, u * .94, .64);
    cloud(w * .56, h * .36, u * .78, .62);
    cloud(w * .98, h * .43, u * 1.57, .92);
    cloud(w * .86, h * .49, u * .91, .68);
    cloud(w * .34, shore - 64 * u, u * 1.19, .65);
    cloud(w * .09, shore - 48 * u, u * 1.26, .9);

    // Distant hills fade towards the water.
    for (let layer = 0; layer < 3; layer++) {
      ctx.beginPath();
      ctx.moveTo(0, shore);
      for (let x = 0; x <= w + 4; x += 4) {
        const p = x / w;
        const distance = 72 - 16 * layer + 15 * Math.sin(17 * p + layer * 4)
          + 6 * Math.sin(40 * p - layer * 3) + 2 * Math.sin(112 * p) + rand() * 2;
        ctx.lineTo(x, shore - u * distance);
      }
      ctx.lineTo(w, shore);
      ctx.fillStyle = color(['#bfdfe9','#9ccedc','#78b8cf'][layer], ['#5675a1','#425f8c','#294877'][layer]);
      ctx.fill();
    }

    // Clusters of trees use the same seed across both colour schemes.
    function grove(start, end, size, y, close) {
      const palette = night ? ['#173459','#122e52','#11294a','#25446b']
        : close ? ['#206d75','#408a80','#639e79','#95b974'] : ['#469899','#6bb4a4','#8ec2a1','#b0cf94'];
      for (let x = start; x < end; x += Math.max(2, size * (.08 + rand() * .16))) {
        const scale = size * (.36 + .63 * rand());
        const a = scale * (.12 + rand() * .37);
        const b = scale * .53;
        const tone = Math.floor(rand() * 3);
        oval(x, y - b, a, b, palette[tone]);
        for (let i = 0; i < 20; i++) {
          const t = rand() * 6.28, r = a * (.16 + rand() * .22);
          oval(x + Math.sin(t) * a * .78, y - b + Math.cos(t) * b * .83,
            r, r, palette[tone + (Math.cos(t) < -.45 && rand() > .33 ? 1 : 0)]);
        }
      }
    }
    grove(0, w, 46 * u, shore + 3, false);
    const bridge = mobile ? .2 * w : .41 * w;
    const deck = shore - 20 * u;
    box(0, deck, bridge, 6 * u, color('#efebd8','#7992ab'));
    box(0, deck - 8 * u, bridge, 2 * u, color('#fffdf3','#9eb1c8'));
    for (let i = 0; i < bridge; i += 13 * u) {
      box(i, deck - 9 * u, 2 * u, 10 * u, color('#fffef3','#9eb1c8'));
      if (night) box(i, deck - 9 * u, 2 * u, 2 * u, '#fff3ae');
    }
    for (let i = 0; i < bridge; i += 88 * u) {
      ctx.fillStyle = color('#d6d6c4','#5f7994');
      ctx.beginPath();
      ctx.moveTo(i, deck + 5 * u);
      ctx.lineTo(i, shore);
      ctx.bezierCurveTo(i + 10*u, deck + 5*u, i + 78*u, deck + 5*u, i + 88*u, shore);
      ctx.lineTo(i + 88*u, deck + 5*u);
      ctx.fill();
    }
    const left = cx - width * .5, top = shore - height;
    grove(left - width * .43, left + width * 1.4, width * .132, shore + 2, false);
    if (library.naturalWidth) {
      ctx.save();
      ctx.filter = night ? 'brightness(0.61) sepia(0.24) hue-rotate(170deg)' : 'brightness(1.05) saturate(1.14)';
      ctx.drawImage(library, left, top, width, height);
      ctx.restore();
      if (night) {
        for (const [x, y, nx, ny, dx, dy, a, b] of [
          [.395,.226,10,7,.0224,.0444,.015,.026],
          [.077,.727,9,1,.0362,0,.023,.123],
          [.622,.727,9,1,.0362,0,.023,.123],
          [.444,.733,4,1,.032,0,.024,.1]
        ]) {
          for (let i = 0; i < nx; i++) for (let j = 0; j < ny; j++) {
            if (Math.cos(23 * i + 5 * j * j) < .35) continue;
            const px = left + (x + dx * i) * width, py = top + (y + dy * j) * height;
            box(px, py, width * a, height * b, '#ffde99');
            glow(px + width*a/2, py + height*b/2, width*a*2.7, '#ffd2726b');
          }
        }
      }
    }
    grove(-20, w * .072, 73 * u, shore + 5, true);
    grove(left - width * .36, left + width * .047, width * .125, shore + 6, true);
    grove(left + width * .96, w + 15, width * .16, shore + 5, true);
    box(0, shore - 4, w, 5, color('#638990','#273c61'));
    box(left + width * .39, shore - 4, width * .22, 5, color('#f7e7d2','#adabaf'));

    // Reflect narrow strips of the rendered bank with increasing displacement.
    const source = document.createElement('canvas');
    source.width = canvas.width;
    source.height = Math.ceil(shore * dpr);
    source.getContext('2d').drawImage(canvas, 0, 0);
    box(0, shore, w, depth, gradient(shore, h, [[0, color('#90dcfa','#355987')],[1, color('#2e8cca','#0d2044')]]));
    for (let y = 0; y < depth; y += 1) {
      const t = y / depth;
      const amp = (1 + t * 11) * u;
      const offset = (Math.sin(y * .58) + rand() * 2 - 1) * amp;
      const sy = Math.max(0, shore - 2 - y * .93 + (rand() - .5) * amp);
      ctx.globalAlpha = .67 - .42 * t;
      ctx.drawImage(source, 0, sy * dpr, source.width, 2 * dpr, offset, shore + y, w, 1.4);
    }
    ctx.globalAlpha = 1;
    for (let i = 0; i < w * depth / 68; i++) {
      const t = rand(), x = rand() * w;
      const bright = rand() < .46;
      ctx.globalAlpha = rand() * .36;
      oval(x, shore + t * depth, (1 + rand() * 23) * (t + .24), .25 + rand() * .78,
        bright ? '#ffffff' : color('#0674ad','#142d51'));
    }
    ctx.globalAlpha = 1;
    for (let i = 0; i < 140; i++) {
      const t = rand(), x = sunX + (rand() + rand() - 1) * width * (.16 + t * .38);
      oval(x, shore + depth * t, rand() * 6 + .5, rand() + .3, color('#fffef4aa','#ffeda686'));
    }

    // Swifts above the library.
    for (const [x, y, s, angle] of [[-.43,.12,1,-.28],[-.34,.04,.65,.16],[-.51,.02,.56,-.11],[.43,.32,.5,.18]]) {
      ctx.save();
      ctx.translate(cx + x * width, top + y * height);
      ctx.rotate(angle);
      ctx.scale(u * s, u * s);
      ctx.beginPath();
      ctx.moveTo(-18,-6);
      ctx.quadraticCurveTo(-5,-6,0,1);
      ctx.quadraticCurveTo(6,-6,18,-5);
      ctx.quadraticCurveTo(6,-3,0,6);
      ctx.quadraticCurveTo(-7,-3,-18,-6);
      ctx.fillStyle = color('#31587c','#c3d6e8');
      ctx.fill();
      ctx.restore();
    }
  }
})();
