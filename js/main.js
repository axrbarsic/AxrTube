import { Renderer } from '../gpu/renderer.js';
import { Director } from './director.js';
import { Rhythm } from './rhythm.js';
import { Pace } from './pace.js';
import { Panel } from './panel.js';

const canvas = document.getElementById('scene');
// ?scene=код держит одну сцену, чтобы её рассмотреть или перенести в приложение.
const rhythm = new Rhythm(), director = new Director(new URLSearchParams(location.search).get('scene'));
const pace = new Pace(Math.min(devicePixelRatio || 1, 3)), panel = new Panel();
let renderer, last = 0, presence = 0;

function fit() {
    const box = canvas.getBoundingClientRect();
    renderer.resize(Math.max(Math.round(box.width * pace.scale), 64), Math.max(Math.round(box.height * pace.scale), 64));
}

function frame(now) {
    requestAnimationFrame(frame);
    const gap = now - last, step = Math.min(Math.max(gap / 1000, 0), 0.05);
    last = now;
    if (gap < 1) return;
    if (pace.count(gap)) fit();
    const { speed, power, grain, light } = panel.values;
    rhythm.advance(step * speed, power);
    director.advance(step, rhythm, speed);
    presence += (1 - presence) * (1 - Math.exp(-step / 0.5));
    renderer.draw({ ...director.state, dt: step, energy: rhythm.energy, flash: rhythm.flash, voice: rhythm.level, bands: rhythm.bands, presence,
        keep: Math.exp(-step / director.trail), grain: 0.0024 * grain * director.grain, light: 1.5 * light * (1 - 0.45 * rhythm.energy) });
    panel.show(pace, canvas, director);
}

// Экран не гаснет, пока открыта страница.
const stayAwake = () => { if (!document.hidden) navigator.wakeLock?.request('screen').catch(() => {}); };

try {
    renderer = await Renderer.create(canvas);
    renderer.device.lost.then(() => location.reload());
    fit();
    addEventListener('resize', fit);
    canvas.addEventListener('pointerdown', () => { director.strike(); stayAwake(); });
    document.addEventListener('visibilitychange', stayAwake);
    stayAwake();
    requestAnimationFrame(now => { last = now; requestAnimationFrame(frame); });
    window.pulse = { pace, rhythm, director };
} catch (error) {
    document.getElementById('error').textContent = error.message === 'no-webgpu'
        ? 'Этот браузер не умеет WebGPU. Нужен iPhone с iOS 26 или новее; на компьютере подойдёт свежий Chrome или Safari.' : `Не получилось: ${error.message}`;
}
