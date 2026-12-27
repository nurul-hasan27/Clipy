const HANG = { from: [1112, 612], turn: [[0, 18], [0.2, 58], [0.36, 98], [0.6, 142], [0.8, 118], [1, 86]], n: 16, amp: 34, speed: 2.3 };
const TAILS = {
  sleep: HANG, drowsy: HANG, loaf: { ...HANG, amp: 38, speed: 2.1 },
  wash: { ...HANG, from: [1020, 634], turn: [[0, 14], [0.2, 48], [0.4, 92], [0.6, 128], [0.8, 112], [1, 84]] },
  play: { from: [1030, 660], turn: [[0, 8], [0.2, -30], [0.42, -82], [0.68, -96], [1, -52]], n: 17, amp: 30, speed: 3.6 },
  stretch: { from: [1128, 392], turn: [[0, -58], [0.3, -74], [0.6, -98], [1, -140]], n: 14, amp: 26, speed: 2.6 }
};
const soft = (x) => x * x * (3 - 2 * x), hump = (t, every, wide) => { const u = (t % every) / wide; return u < 1 ? Math.pow(Math.sin(u * Math.PI), 2) : 0; };
function tailPath(k, t) {
  const c = TAILS[k], N = c.n, seg = 25, pts = [c.from], swell = 0.88 + 0.12 * Math.sin(t * 0.61);
  for (let i = 1; i <= N; i++) {
    const s = i / N; let j = 0; while (j < c.turn.length - 2 && s > c.turn[j + 1][0]) j++;
    const a = c.turn[j], b = c.turn[j + 1], base = a[1] + (b[1] - a[1]) * soft((s - a[0]) / (b[0] - a[0]));
    const g = (base + (3 + c.amp * Math.pow(s, 1.25)) * swell * Math.sin(t * c.speed - s * 1.7)) * Math.PI / 180, p = pts[i - 1];
    pts.push([p[0] + seg * Math.cos(g), p[1] + seg * Math.sin(g)]);
  }
  let d = `M${pts[0][0]} ${pts[0][1]}`;
  for (let i = 0; i < N; i++) {
    const a = pts[Math.max(0, i - 1)], b = pts[i], e = pts[i + 1], f = pts[Math.min(N, i + 2)];
    d += ` C${(b[0] + (e[0] - a[0]) / 6).toFixed(1)} ${(b[1] + (e[1] - a[1]) / 6).toFixed(1)} ${(e[0] - (f[0] - b[0]) / 6).toFixed(1)} ${(e[1] - (f[1] - b[1]) / 6).toFixed(1)} ${e[0].toFixed(1)} ${e[1].toFixed(1)}`;
  }
  return d;
}
function poseCat(svg, k, t) {
  const S = Math.sin, set = (n, f) => svg.querySelectorAll(`[data-n="${n}"]`).forEach((e, i) => { const v = f(e, i); if (v !== undefined) e.setAttribute('transform', v); });
  const F = (v, n = 2) => v.toFixed(n), breath = S(t * 1.5), after = S(t * 1.5 - 0.55), d = tailPath(k, t);
  svg.querySelectorAll('[data-n="tail"]').forEach((e) => e.setAttribute('d', d));
  const grow = (x, sx, sy) => `translate(${x} 732) scale(${F(1 + sx, 4)} ${F(1 + sy, 4)}) translate(${-x} -732)`;
  let head = [0, -8 * after, -0.9 * after], body = grow(950, 0.010 * breath, 0.042 * breath);
  if (k === 'loaf') { head = [3 * S(t * 0.7), -7 * after, 2.2 * S(t * 0.7)]; set('lid', (e) => `translate(0 ${e.dataset.y}) scale(1 ${F(0.82 + 0.20 * S(t * 0.9), 3)}) translate(0 ${-e.dataset.y})`); }
  if (k === 'drowsy') {
    const n = 0.5 + 0.5 * S(t * 1.05 + 0.55 * S(t * 1.05)); head = [-6 * (1 - n), -52 * n + 2, -1 + 4.5 * n];
    set('lid', (e) => `translate(0 ${e.dataset.y}) scale(1 ${F(0.14 + 0.52 * n, 3)}) translate(0 ${-e.dataset.y})`);
    const y = 0.30 + 0.70 * soft(0.5 + 0.5 * S(t * 0.7 - 0.8)); set('yawn', () => `translate(671 598) scale(${F(0.62 + 0.38 * y, 3)} ${F(y, 3)}) translate(-671 -598)`);
  }
  if (k === 'play') {
    head = [5 * S(t * 1.8), -6 * after, 4.5 * S(t * 1.8 - 0.4)]; body = grow(890, 0.008 * breath, 0.018 * breath);
    set('wave', () => `rotate(${F(-10 + (6 + 2 * S(t * 0.8)) * S(t * 5.2))} 756 486)`);
    const b = 1 - 0.94 * hump(t + 1, 3.9, 0.30); set('blink', (e) => `translate(0 ${e.dataset.y}) scale(1 ${F(b, 3)}) translate(0 ${-e.dataset.y})`);
  }
  if (k === 'wash') {
    const w = S(t * 3.4), l = S(t * 3.4 - 1.1); head = [3 * l, 7 * l, 2.6 * l - 1]; body = grow(890, 0.008 * breath, 0.018 * breath);
    set('wash', () => `translate(${F(4 * w)} ${F(-13 * w)}) rotate(${F(3 * w)} 760 500)`); set('tongue', () => `translate(674 606) scale(1 ${F(0.80 + 0.28 * l, 3)}) translate(-674 -606)`);
  }
  if (k === 'stretch') {
    const s = S(t * 1.35), a = S(t * 1.35 - 0.6); head = [-10 * a, 9 * a, -3.4 * a]; body = `translate(1150 732) skewX(${F(1.6 * s, 3)}) scale(${F(1 + 0.012 * s, 4)} ${F(1 + 0.045 * s, 4)}) translate(-1150 -732)`;
    set('near', () => `translate(${F(-13 * s)} 0)`); set('far', () => `translate(${F(-13 * S(t * 1.35 - 0.35))} 0)`);
    set('yawn', () => `translate(671 596) scale(${F(0.94 + 0.08 * a, 3)} ${F(0.86 + 0.20 * a, 3)}) translate(-671 -596)`);
  }
  set('body', () => body); set('chest', () => grow(700, 0.004 * breath, 0.02 * breath));
  set('head', () => `translate(${F(head[0])} ${F(head[1])}) rotate(${F(head[2], 3)} 690 640)`);
  set('rays', () => `rotate(${F(t * 9 % 360)}) scale(${F(1 + 0.05 * S(t * 2), 3)})`);
  set('float', (e) => `translate(${e.dataset.x} ${F(+e.dataset.y + 7 * S(t * 0.9))}) rotate(${F(3 * S(t * 0.6))})`);
  set('star', (e, i) => { const q = 0.5 + 0.5 * S(t * (1.7 + 0.35 * i) + i * 2.1); e.setAttribute('opacity', F(0.35 + 0.65 * q, 3)); return `scale(${F(0.68 + 0.36 * q, 3)}) rotate(${F(10 * S(t * 0.8 + i))})`; });
  // each z rises, sways and fades on the same loop, evenly spaced
  set('z', (e, i) => {
    const n = +e.dataset.of, u = (t / 5.4 + i / n + 0.12) % 1, x = 338 - 96 * u + 24 * S(u * 6.6 + 0.6), y = 440 - 400 * u, z = 0.45 + 0.80 * S(u * Math.PI / 2);
    e.setAttribute('opacity', F(Math.min(1, u / 0.18) * Math.min(1, (1 - u) / 0.38), 3));
    return `translate(${F(x, 1)} ${F(y, 1)}) rotate(${F(-6 + 10 * S(u * 6.6 + 1.8), 1)}) scale(${F(z, 3)})`;
  });
}

function startClipy(root) {
  const mac = root.querySelector('.cs-mac'), word = root.querySelector('.cs-word'), said = root.querySelector('[data-said]'), cats = [...root.querySelectorAll('[data-cat]')], seen = new Set();
  const calm = matchMedia('(prefers-reduced-motion: reduce)'); let raf = 0, timer = 0;
  const flip = () => { const on = mac.dataset.on !== 'yes'; mac.dataset.on = on ? 'yes' : 'no'; mac.setAttribute('aria-pressed', on); };
  const copy = () => { const done = (t) => { said.textContent = t; word.dataset.said = 'yes'; clearTimeout(timer); timer = setTimeout(() => { word.dataset.said = 'no'; said.textContent = 'Click to copy'; }, 1800); };
    Promise.resolve().then(() => navigator.clipboard.writeText('Clipy')).then(() => done('Copied. Now press \u2318V'), () => done('Could not copy here')); };
  // every cat on screen moves on one clock; the ones scrolled away rest
  const frame = (now) => { seen.forEach((c) => poseCat(c, c.dataset.cat, now / 1000)); raf = seen.size ? requestAnimationFrame(frame) : 0; };
  const eye = new IntersectionObserver((list) => { list.forEach((e) => (e.isIntersecting ? seen.add(e.target) : seen.delete(e.target))); if (!raf && seen.size && !calm.matches) raf = requestAnimationFrame(frame); });
  cats.forEach((c) => { poseCat(c, c.dataset.cat, 1.2); eye.observe(c); }); mac.addEventListener('click', flip); word.addEventListener('click', copy);
  return () => { cancelAnimationFrame(raf); clearTimeout(timer); eye.disconnect(); mac.removeEventListener('click', flip); word.removeEventListener('click', copy); };
}

startClipy(document.querySelector('.cs'));
