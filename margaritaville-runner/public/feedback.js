// Tactile and audio feedback for every action.
// Android: navigator.vibrate patterns. iOS 18+: toggling a hidden native switch
// control produces a system haptic tick (Safari has no vibrate API).
// Sounds are synthesized with Web Audio, no files. Failures never block an action.
const Feedback = (() => {
  const settings = { sound: true, haptics: true };
  const canVibrate = typeof navigator.vibrate === 'function';
  const isIOS = /iP(hone|ad|od)/.test(navigator.userAgent) || /iP(hone|ad|od)/.test(navigator.platform || '') || (/Mac/.test(navigator.userAgent) && navigator.maxTouchPoints > 1);

  // ---------- Haptics ----------
  const PATTERNS = {
    tick: [8], touch: [10], press: [14], action: [26], open: [18], close: [10],
    select: [12], deselect: [8], lift: [22], step: [9], drop: [34], cancel: [10, 30, 10],
    done: [22, 50, 34], undo: [16, 40, 16], confirm: [20, 40, 30], warning: [40, 60, 40], celebrate: [24, 50, 24, 50, 80]
  };
  // iOS only gives the switch haptic during user activation (finger lift, tap,
  // key press). Events that fire mid-hold, from a timer, are queued and played
  // on the next finger lift. Cosmetic ticks that cannot play now are dropped.
  const QUEUEABLE = new Set(['action', 'done', 'undo', 'drop', 'confirm', 'warning', 'celebrate', 'open', 'cancel']);
  let pending = 0;
  function iosTap() {
    try {
      const label = document.createElement('label');
      label.className = 'haptic-proxy'; label.setAttribute('aria-hidden', 'true');
      const input = document.createElement('input');
      input.type = 'checkbox'; input.setAttribute('switch', ''); input.tabIndex = -1;
      label.append(input); document.body.append(label);
      label.click();
      setTimeout(() => label.remove(), 400);
    } catch {}
  }
  const activationNow = () => navigator.userActivation ? navigator.userActivation.isActive : true;
  function iosPlay(taps) {
    iosTap();
    for (let i = 1; i < taps; i++) setTimeout(() => { if (activationNow()) iosTap(); }, i * 90);
  }
  function flush() {
    if (!pending) return;
    const taps = Math.min(pending, 3); pending = 0;
    iosPlay(taps);
  }
  if (isIOS && !canVibrate) {
    for (const type of ['pointerup', 'touchend', 'click', 'keydown']) window.addEventListener(type, flush, { capture: true, passive: true });
  }
  let insideActivation = false;
  function haptic(kind) {
    if (!settings.haptics) return;
    const pattern = PATTERNS[kind] || PATTERNS.touch;
    if (canVibrate) { try { navigator.vibrate(pattern); } catch {} return; }
    if (!isIOS) return;
    const taps = Math.ceil(pattern.length / 2);
    if (insideActivation || (navigator.userActivation && navigator.userActivation.isActive)) iosPlay(taps);
    else if (QUEUEABLE.has(kind)) pending = Math.max(pending, taps);
  }
  // Direct test from a tap handler, used by the settings button.
  function test() { insideActivation = true; try { iosTap(); setTimeout(() => iosTap(), 120); if (canVibrate) navigator.vibrate([30, 80, 30]); } finally { insideActivation = false; } }

  // ---------- Sound ----------
  let ctx = null, master = null, noiseBuffer = null;
  function unlock() {
    if (!settings.sound) return;
    try {
      if (!ctx) {
        const AC = window.AudioContext || window.webkitAudioContext;
        if (!AC) return;
        ctx = new AC();
        const comp = ctx.createDynamicsCompressor();
        comp.threshold.value = -12; comp.knee.value = 8; comp.ratio.value = 5; comp.attack.value = 0.002; comp.release.value = 0.12;
        master = ctx.createGain(); master.gain.value = 1.0;
        master.connect(comp); comp.connect(ctx.destination);
        noiseBuffer = ctx.createBuffer(1, ctx.sampleRate * 0.5, ctx.sampleRate);
        const data = noiseBuffer.getChannelData(0);
        for (let i = 0; i < data.length; i++) data[i] = Math.random() * 2 - 1;
        // iOS unlock: play a silent buffer inside the user gesture.
        const silent = ctx.createBufferSource(); silent.buffer = ctx.createBuffer(1, 1, 22050); silent.connect(ctx.destination); silent.start(0);
      }
      if (ctx.state === 'suspended') ctx.resume().catch(() => {});
    } catch { ctx = null; }
  }
  function tone(freq, at, dur, { type = 'sine', gain = 0.5, slide, attack = 0.004 } = {}) {
    const t = ctx.currentTime + at, osc = ctx.createOscillator(), g = ctx.createGain();
    osc.type = type; osc.frequency.setValueAtTime(freq, t);
    if (slide) osc.frequency.exponentialRampToValueAtTime(slide, t + dur);
    g.gain.setValueAtTime(0.0001, t); g.gain.exponentialRampToValueAtTime(gain, t + attack); g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
    osc.connect(g); g.connect(master); osc.start(t); osc.stop(t + dur + 0.02);
  }
  function noise(at, dur, { gain = 0.3, from = 800, to = 2400, q = 1.2, type = 'bandpass' } = {}) {
    const t = ctx.currentTime + at, src = ctx.createBufferSource(), f = ctx.createBiquadFilter(), g = ctx.createGain();
    src.buffer = noiseBuffer; f.type = type; f.Q.value = q;
    f.frequency.setValueAtTime(from, t); f.frequency.exponentialRampToValueAtTime(to, t + dur);
    g.gain.setValueAtTime(0.0001, t); g.gain.exponentialRampToValueAtTime(gain, t + 0.01); g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
    src.connect(f); f.connect(g); g.connect(master); src.start(t); src.stop(t + dur + 0.02);
  }
  const SOUNDS = {
    touch: () => tone(1500, 0, 0.035, { type: 'triangle', gain: 0.22 }),
    press: () => { tone(420, 0, 0.06, { type: 'triangle', gain: 0.35, slide: 620 }); },
    action: () => { tone(260, 0, 0.11, { type: 'sine', gain: 0.85, slide: 980 }); tone(1960, 0.03, 0.06, { type: 'square', gain: 0.1 }); },
    open: () => { noise(0, 0.2, { gain: 0.45, from: 500, to: 3200 }); tone(392, 0, 0.18, { type: 'sine', gain: 0.4, slide: 784 }); },
    close: () => { noise(0, 0.16, { gain: 0.35, from: 2800, to: 500 }); tone(660, 0, 0.12, { type: 'sine', gain: 0.3, slide: 330 }); },
    select: () => { tone(1046.5, 0, 0.07, { type: 'square', gain: 0.2 }); tone(1568, 0.035, 0.09, { type: 'sine', gain: 0.35 }); },
    deselect: () => tone(784, 0, 0.08, { type: 'square', gain: 0.16, slide: 523 }),
    lift: () => { tone(196, 0, 0.14, { type: 'sine', gain: 0.7, slide: 523 }); noise(0, 0.12, { gain: 0.25, from: 400, to: 2000 }); },
    step: () => tone(1760, 0, 0.03, { type: 'square', gain: 0.18 }),
    drop: () => { tone(160, 0, 0.18, { type: 'sine', gain: 0.95, slide: 70 }); noise(0, 0.09, { gain: 0.45, from: 900, to: 200, type: 'lowpass', q: 0.7 }); tone(1318, 0.04, 0.08, { type: 'triangle', gain: 0.2 }); },
    cancel: () => { tone(330, 0, 0.09, { type: 'triangle', gain: 0.35, slide: 220 }); },
    done: () => { tone(880, 0, 0.13, { type: 'triangle', gain: 0.75 }); tone(1318.5, 0.075, 0.26, { type: 'triangle', gain: 0.7 }); tone(2637, 0.075, 0.2, { type: 'sine', gain: 0.18 }); noise(0.07, 0.14, { gain: 0.12, from: 4000, to: 8000 }); },
    undo: () => { tone(740, 0, 0.11, { type: 'triangle', gain: 0.65 }); tone(494, 0.07, 0.2, { type: 'triangle', gain: 0.6 }); },
    confirm: () => { [523.3, 659.3, 784, 1046.5].forEach((f, i) => tone(f, i * 0.06, 0.2, { type: 'triangle', gain: 0.55 })); },
    warning: () => { tone(220, 0, 0.12, { type: 'square', gain: 0.35 }); tone(196, 0.14, 0.16, { type: 'square', gain: 0.35 }); },
    celebrate: () => {
      [523.3, 659.3, 784, 1046.5, 1318.5].forEach((f, i) => tone(f, i * 0.07, 0.24, { type: 'triangle', gain: 0.6 }));
      [2093, 2637, 3136].forEach((f, i) => tone(f, 0.38 + i * 0.05, 0.3, { type: 'sine', gain: 0.18 }));
      noise(0.36, 0.4, { gain: 0.15, from: 5000, to: 10000 });
    }
  };
  function play(kind) {
    if (!settings.sound || !ctx || !SOUNDS[kind]) return;
    try { if (ctx.state === 'suspended') ctx.resume().catch(() => {}); SOUNDS[kind](); } catch {}
  }
  return {
    unlock,
    fire(kind, { sound = true, haptics = true } = {}) { if (haptics) haptic(kind); if (sound) play(kind); },
    configure(next) { Object.assign(settings, next); if (settings.sound) unlock(); },
    test,
    get iosHaptics() { return isIOS && !canVibrate; }
  };
})();
