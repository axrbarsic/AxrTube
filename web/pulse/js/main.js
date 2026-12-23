import { openStage } from '../gpu/stage.js';
import { MODES } from './modes.js';
import { Director } from './director.js';
import { Rhythm } from './rhythm.js';
import { Pace } from './pace.js';
import { Panel } from './panel.js';
import { swipes } from './swipes.js';

const canvas = document.getElementById('scene'), query = new URLSearchParams(location.search);
// ?scene=эффект:код держит одну сцену. Коды без эффекта — из первой версии, это «Импульс».
const [heldKey, heldCode] = query.has('scene') ? (query.get('scene').includes(':') ? query.get('scene').split(':') : ['pulse', query.get('scene')]) : [];
const rhythm = new Rhythm(), pace = new Pace(Math.min(devicePixelRatio || 1, 3)), panel = new Panel(MODES, step => go(at + step));
const stages = new Map();
let shared, mode, director, stage, at = 0, last = 0, presence = 0, wish = 0, even = 0;

function fit() {
    const box = canvas.getBoundingClientRect();
    stage?.resize(Math.max(Math.round(box.width * pace.scale), 64), Math.max(Math.round(box.height * pace.scale), 64));
}

// Листает эффекты по кругу. Каждый готовится один раз, при первом показе.
async function go(where) {
    const mine = ++wish, next = (where + MODES.length) % MODES.length, chosen = MODES[next];
    at = next;
    panel.name(chosen, next);
    if (!stages.has(chosen.key)) stages.set(chosen.key, chosen.open(shared));
    const ready = await stages.get(chosen.key);
    if (mine !== wish || ready === stage) return;
    stage?.rest();
    [stage, mode, presence] = [ready, chosen, 0];
    stage.isNew = true;
    director = new (chosen.Lead ?? Director)(chosen.scenes(), heldKey === chosen.key ? heldCode : null);
    fit();
    Object.assign(window.pulse, { director, mode: chosen.key });
    try { localStorage.setItem('pulse.mode', chosen.key); } catch { /* частный режим */ }
}

function frame(now) {
    requestAnimationFrame(frame);
    const gap = now - last;
    last = now;
    if (gap < 1 || !stage) return;
    // Отметки времени у браузера дрожат, движение от этого дрожать не должно.
    const raw = Math.min(gap / 1000, 0.05), step = even = Math.abs(raw - even) > even * 0.6 ? raw : even + (raw - even) * 0.08;
    if (pace.count(gap)) fit();
    const { speed, power, grain, light } = panel.values;
    rhythm.advance(step * speed, power);
    director.advance(step, rhythm, speed);
    presence += (1 - presence) * (1 - Math.exp(-step / 0.5));
    // speed: доля шага в 1/120 секунды, чтобы сеть и жизнь шли одинаково при любой частоте.
    stage.draw({ ...director.state, dt: step, speed: Math.min(step * 120 * speed, 2.5), energy: rhythm.energy, flash: rhythm.flash, voice: rhythm.level, bands: rhythm.bands, presence,
        keep: Math.exp(-step / director.soft.trail.value), grain: 0.0024 * grain * director.soft.grain.value, light: 1.5 * light * (1 - 0.35 * rhythm.energy) });
    panel.show(pace, canvas, director, mode);
}

// Экран не гаснет, пока открыта страница.
const stayAwake = () => { if (!document.hidden) navigator.wakeLock?.request('screen').catch(() => {}); };

try {
    shared = await openStage(canvas);
    shared.device.lost.then(() => location.reload());
    window.pulse = { pace, rhythm, go };
    let saved = heldKey ?? query.get('mode');
    try { saved ??= localStorage.getItem('pulse.mode'); } catch { /* частный режим */ }
    await go(Math.max(MODES.findIndex(m => m.key === saved), 0));
    addEventListener('resize', fit);
    swipes(canvas, { tap: () => { director.strike(); stayAwake(); }, turn: step => go(at + step) });
    addEventListener('keydown', event => { if (event.key === 'ArrowRight') go(at + 1); if (event.key === 'ArrowLeft') go(at - 1); });
    document.addEventListener('visibilitychange', stayAwake);
    stayAwake();
    requestAnimationFrame(now => { last = now; requestAnimationFrame(frame); });
} catch (error) {
    document.getElementById('error').textContent = error.message === 'no-webgpu'
        ? 'Этот браузер не умеет WebGPU. Нужен iPhone с iOS 26 или новее; на компьютере подойдёт свежий Chrome или Safari.' : `Не получилось: ${error.message}`;
}
