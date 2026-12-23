import { Renderer, COUNT } from '../gpu/renderer.js';
import { Director } from './director.js';
import { Ear, Microphone, Robot } from './ear.js';
import { Pace } from './pace.js';
import { Panel } from './panel.js';

const $ = id => document.getElementById(id), canvas = $('scene');
const isDemo = new URLSearchParams(location.search).has('demo');
const REASONS = {
    NotAllowedError: 'Микрофон не разрешён. Нажми значок слева в адресной строке, открой настройки сайта и разреши микрофон, затем попробуй снова.',
    NotFoundError: 'Микрофон не найден.',
    NotReadableError: 'Микрофон занят другой программой. Закрой её и попробуй снова.',
    'no-webgpu': 'Этот браузер не умеет WebGPU. Нужен iPhone с iOS 26 или новее; на компьютере подойдёт свежий Chrome или Safari.',
};
const say = error => { $('error').textContent = REASONS[error.message] ?? REASONS[error.name] ?? `Не получилось: ${error.message}`; };

const ear = new Ear(), director = new Director(), sound = isDemo ? new Robot() : new Microphone();
const pace = new Pace(Math.min(devicePixelRatio || 1, 3)), panel = new Panel();
let renderer, last = 0, presence = 0, isListening = false;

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
    const { speed, sensitivity, grain, light } = panel.values;
    ear.advance(step, isListening ? sound.listen() : null, sensitivity);
    director.advance(step, ear, speed);
    presence += (1 - presence) * (1 - Math.exp(-step / 0.5));
    renderer.draw({ ...director.state, dt: step, energy: ear.energy, flash: ear.flash, voice: ear.level, bands: ear.bands, presence,
        keep: Math.exp(-step / 0.03), grain: 0.0024 * grain, light: 1.5 * light * (1 - 0.45 * ear.energy) });
    panel.show(pace, ear.level, canvas);
}

async function start() {
    $('error').textContent = '';
    try {
        await sound.open();
        isListening = true;
        document.body.classList.add('live');
        navigator.wakeLock?.request('screen').catch(() => {});
    } catch (error) { say(error); }
}

document.addEventListener('visibilitychange', () => {
    if (document.hidden || !isListening) return;
    sound.wake().catch(() => { isListening = false; document.body.classList.remove('live'); });
    navigator.wakeLock?.request('screen').catch(() => {});
});
$('start').addEventListener('click', start);
canvas.addEventListener('pointerdown', () => { if (isListening) director.strike(ear.pitch); });
addEventListener('resize', () => renderer && fit());

try {
    renderer = await Renderer.create(canvas);
    renderer.device.lost.then(() => location.reload());
    fit();
    if (isDemo) start();
    requestAnimationFrame(now => { last = now; requestAnimationFrame(frame); });
    window.pulse = { pace, ear, director, count: COUNT };
} catch (error) { say(error); $('start').disabled = true; }
