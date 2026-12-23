// Muted Matrix Rain on Canvas 2D. One requestAnimationFrame loop, paused when
// the app is hidden or the effect is off. The canvas never receives input.
const MatrixRain = (() => {
  const GLYPHS = 'ｱｲｳｴｵｶｷｸｹｺｻｼｽｾｿﾀﾁﾂﾃﾄﾅﾆﾇﾈﾉﾊﾋﾌﾍﾎﾏﾐﾑﾒﾓﾔﾕﾖﾗﾘﾙﾚﾛﾜﾝ0123456789ABCDEFGHJKLMNPRSTUVXYZ日月火水木金土';
  const STREAMS = 80;
  let canvas, ctx, width = 0, height = 0, dpr = 1, streams = [], raf = 0, last = 0, enabled = false;
  const pick = () => GLYPHS[(Math.random() * GLYPHS.length) | 0];
  function makeStream(initial) {
    const size = 11 + Math.random() * 9;
    const length = 8 + ((Math.random() * 18) | 0);
    return {
      x: Math.random() * width,
      y: initial ? Math.random() * (height + length * size) - length * size : -Math.random() * height * 0.5,
      size, length,
      speed: 26 + Math.random() * 70, // CSS px per second
      dim: 0.45 + Math.random() * 0.55,
      chars: Array.from({ length }, pick)
    };
  }
  function resize() {
    dpr = Math.min(window.devicePixelRatio || 1, 2);
    width = canvas.clientWidth || window.innerWidth; height = canvas.clientHeight || window.innerHeight;
    canvas.width = Math.round(width * dpr); canvas.height = Math.round(height * dpr);
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    streams = Array.from({ length: STREAMS }, () => makeStream(true));
    if (!enabled) paintStatic();
  }
  function paintStatic() { ctx.fillStyle = '#040805'; ctx.fillRect(0, 0, width, height); }
  function frame(now) {
    raf = requestAnimationFrame(frame);
    const dt = Math.min(0.05, (now - (last || now)) / 1000); last = now;
    if (dt === 0) return;
    paintStatic();
    ctx.textAlign = 'center'; ctx.textBaseline = 'top';
    for (const s of streams) {
      s.y += s.speed * dt;
      if (Math.random() < 0.04) s.chars[(Math.random() * s.length) | 0] = pick();
      ctx.font = s.size.toFixed(1) + 'px ui-monospace, Menlo, monospace';
      for (let i = 0; i < s.length; i++) {
        const y = s.y - i * s.size;
        if (y < -s.size || y > height) continue;
        const fade = 1 - i / s.length;
        if (i === 0) ctx.fillStyle = 'rgba(205,255,215,' + (0.82 * s.dim).toFixed(3) + ')';
        else ctx.fillStyle = 'rgba(40,215,100,' + (0.42 * fade * fade * s.dim).toFixed(3) + ')';
        ctx.fillText(s.chars[i], s.x, y);
      }
      if (s.y - s.length * s.size > height) Object.assign(s, makeStream(false));
    }
  }
  function start() { if (!raf && enabled && !document.hidden) { last = 0; raf = requestAnimationFrame(frame); } }
  function stop() { if (raf) cancelAnimationFrame(raf); raf = 0; }
  const reduced = window.matchMedia ? window.matchMedia('(prefers-reduced-motion: reduce)') : { matches: false, addEventListener() {} };
  function apply(wanted) {
    enabled = !!wanted && !reduced.matches;
    if (enabled) start(); else { stop(); paintStatic(); }
  }
  function init(el, wanted) {
    canvas = el; ctx = canvas.getContext('2d', { alpha: false });
    resize();
    window.addEventListener('resize', resize);
    document.addEventListener('visibilitychange', () => { if (document.hidden) stop(); else start(); });
    reduced.addEventListener?.('change', () => apply(wanted));
    apply(wanted);
    return { set(value) { wanted = value; apply(value); } };
  }
  return { init };
})();
