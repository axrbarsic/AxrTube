import { luck, newCode } from './random.js';
import { raw, fitted } from './genome.js';

const ROOTS = 9, CHANGES = 15, SAMPLES = 260, WIDE = 6, TALL = 13;
// Одни и те же пробные точки для всех сцен: иначе сравнивались бы случайности.
const probe = luck('pulse'), PROBES = Array.from({ length: SAMPLES }, () => ({ u: probe.four(), h: probe.four() }));

function step(dice, avoid) {
    let kind;
    do kind = Math.floor(dice.next() * CHANGES); while (kind === avoid);
    return { head: [kind, Math.floor(dice.next() * 3), dice.between(0.1, 1.8) * (dice.chance(0.5) ? 1 : -1), dice.next()], a: dice.four(), b: dice.four() };
}

function gene(dice) {
    // Ступени превращают объём в пласты, пласты в нити, нити в точки. Насколько часто, тоже решает случай.
    const often = dice.between(0.25, 0.95), stairs = () => dice.chance(often) ? Math.floor(2 + 30 * dice.next() ** 1.6) : 0;
    const count = Math.floor(dice.between(2, 7)), steps = [];
    while (steps.length < count) steps.push(step(dice, steps.at(-1)?.head[0]));
    return { base: [Math.floor(dice.next() * ROOTS), dice.chance(0.3) ? stairs() : 0, stairs(), stairs()], a: dice.four(), b: dice.four(), c: dice.four(),
        steps, fit: [0, 0, 0, 1], axis: 0, stretch: 1, birth: 0 };
}

const part = (sorted, at) => sorted[Math.floor(at * (sorted.length - 1))];

// Ставит фигуру в середину, длинной стороной вдоль экрана, и подгоняет размер.
function fit(g, fill) {
    const seen = PROBES.map(({ u, h }, n) => raw(g, u, h, (n % 3) * 0.8, 0.5));
    if (seen.some(p => !p.every(Number.isFinite))) return false;
    const sides = [0, 1, 2].map(n => { const line = seen.map(p => p[n]).sort((x, y) => x - y); return [part(line, 0.04), part(line, 0.96)]; });
    const reach = sides.map(([low, high]) => (high - low) / 2);
    g.axis = reach.indexOf(Math.max(...reach));
    const long = reach[g.axis], wide = Math.max(reach[(g.axis + 1) % 3], reach[(g.axis + 2) % 3] * 0.8);
    if (long < 0.05 || wide < 0.02) return false;
    const size = Math.min(1.12 * fill / wide, 3.2 * fill / long);
    g.fit = [...sides.map(([low, high]) => (low + high) / 2), size];
    g.stretch = Math.min(Math.max(2.5 * fill / (long * size), 1), 1.7);
    return size < 12;
}

// Как сцена выглядит: где на экране густо, где пусто, насколько она глубока.
function look(g) {
    const cells = new Float32Array(WIDE * TALL), fine = new Set();
    let depth = 0;
    for (const { u, h } of PROBES) {
        const [x, y, z] = fitted(g, raw(g, u, h, 0.4, 0.5)), away = 4.2 - z;
        if (away < 0.4) continue;
        const across = y * 3.15 / away / 2 + 0.5, along = x * 3.15 / away / 4.34 + 0.5;
        depth += Math.abs(z);
        if (across < 0 || across >= 1 || along < 0 || along >= 1) continue;
        cells[Math.floor(along * TALL) * WIDE + Math.floor(across * WIDE)] += 1 / SAMPLES;
        fine.add(Math.floor(along * 44) * 20 + Math.floor(across * 20));
    }
    return { cells, depth: depth / SAMPLES, fine: fine.size, filled: cells.filter(c => c > 0.002).length / cells.length, seen: cells.reduce((a, b) => a + b, 0) };
}

// Нрав сцены: сколько живёт, как собирается, движется, светится и насколько она непредсказуема.
export function temper({ between, next, chance }) {
    return { length: Math.exp(between(Math.log(0.3), Math.log(2.6))), restless: between(0.2, 2.4), share: between(0.12, 0.55), spread: 0.5 * next() ** 3, order: next(),
        stiffness: Math.exp(between(Math.log(16), Math.log(90))), damping: between(0, 1.3), swell: between(0.1, 1), style: Math.floor(between(0, 1000)),
        folds: Math.floor(between(1, 14)), distance: between(3, 5.4), sway: between(0.1, 1.3) * (chance(0.5) ? 1 : -1), roll: chance(0.25) ? between(-1.6, 1.6) : between(-0.4, 0.4),
        rush: Math.exp(between(-1.2, 0.9)), grain: Math.exp(between(-0.45, 0.6)), trail: between(0.008, 0.055), hue: between(-1, 1), contrast: between(0.15, 0.85) };
}

// Код вида «сцена.мутация.мутация» выращивает то же самое, что было на экране.
export function build(code) {
    const [seed, ...changes] = code.split('.'), dice = luck(seed);
    const main = gene(dice), side = gene(dice);
    if (!fit(main, dice.between(0.8, 1.35)) || !fit(side, dice.between(1.1, 1.8))) return null;
    const scene = { code: seed, main, side, ...temper(dice), look: look(main) };
    return changes.reduce((now, change) => now && mutate(now, change), scene);
}

// Внезапная мутация: одно звено заменяется, добавляется или выпадает.
export function mutate(old, change) {
    const dice = luck(change), main = structuredClone(old.main), at = Math.floor(dice.next() * main.steps.length), way = dice.next();
    if (way < 0.25 && main.steps.length < 6) main.steps.splice(at, 0, step(dice));
    else if (way < 0.4 && main.steps.length > 1) main.steps.splice(at, 1);
    else if (way < 0.55) main.base[0] = Math.floor(dice.next() * ROOTS);
    else main.steps[at] = step(dice);
    if (!fit(main, dice.between(0.8, 1.35))) return null;
    const { length, ...fresh } = temper(dice);
    return { ...old, ...fresh, code: `${old.code}.${change}`, main, look: look(main) };
}

// Чем одна сцена непохожа на другую: рисунком на экране, глубиной и самим строением.
function gap(a, b) {
    const drawn = a.look.cells.reduce((sum, c, n) => sum + Math.abs(c - b.look.cells[n]), 0) / 2, built = new Set(b.main.steps.map(s => s.head[0]));
    const fresh = a.main.steps.filter(s => !built.has(s.head[0])).length / a.main.steps.length;
    return drawn + 0.35 * fresh + 0.3 * (a.main.base[0] !== b.main.base[0]) + 0.3 * Math.min(Math.abs(a.look.depth - b.look.depth), 1)
        + 0.3 * Math.min(Math.abs(a.look.fine - b.look.fine) / 120, 1);
}

const TRIES = 8, MEMORY = 80;

// Готовит сцены заранее, по одной пробе за кадр, и отдаёт самую непохожую на восемьдесят последних.
export class Scenes {
    count = 0;
    past = [];
    best = null;
    score = -1;
    tries = 0;

    build = build;

    prepare() {
        if (this.tries >= TRIES) return;
        const scene = build(newCode());
        if (!scene || scene.look.fine < 45 || scene.look.filled < 0.3 || scene.look.seen < 0.6) return;
        this.tries++;
        // Важнее всего самая похожая из прежних. Ровная россыпь без рисунка уступает сценам со строением.
        const score = Math.min(3, ...this.past.map(old => gap(scene, old))) - 1.5 * Math.max(scene.look.fine / SAMPLES - 0.72, 0);
        if (score > this.score) [this.best, this.score] = [scene, score];
    }

    take() {
        while (!this.best) this.prepare();
        const scene = this.best;
        [this.best, this.score, this.tries] = [null, -1, 0];
        return this.remember(scene);
    }

    mutate(old) {
        const scene = mutate(old, newCode());
        return scene && scene.look.fine >= 45 && scene.look.seen >= 0.5 ? this.remember(scene) : null;
    }

    remember(scene) {
        this.past = [...this.past, scene].slice(-MEMORY);
        this.count++;
        return scene;
    }
}
