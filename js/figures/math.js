// Породы из чистой математики: суперформула, торические узлы, каркасы, спиральные раковины и рост по золотому углу.
import { add, along } from './kit.js';
const { PI, cos, sin, sqrt, exp, abs } = Math;
const polar = (r, a, y = 0) => [r * cos(a), y, r * sin(a)];
const formula = ({ b, whole, chance }) => ({ m: whole(1, 12), m2: whole(0, 9), n1: exp(b(-1, 1.9)) * (chance(0.15) ? -1 : 1), n2: exp(b(-0.9, 2)), n3: exp(b(-0.9, 2)) });

// Суперформула Гилиса: одно уравнение от звезды до раковины и кристалла.
export function supershape(kit, t) {
    const { b, whole, chance } = t, count = whole(1, 3);
    for (let k = 0; k < count; k++) kit.form([0, 0, 0], 1 - k * b(0.2, 0.35), b(0.4, 1.3), { ...formula(t), rows: whole(4, 16), cols: whole(4, 24), way: k ? [b(-1, 1), 1, b(-1, 1)] : [0, 1, 0], flat: b(0.6, 1), spin: k ? b(-0.5, 0.5) : 0 });
    if (chance(0.6)) kit.form([b(0.8, 1.2), b(-0.6, 0.6), 0], b(0.12, 0.35), b(0.12, 0.4), { ...formula(t), copies: whole(2, 9), rows: 5, cols: 8, way: [b(-1, 1), 1, 0], spin: chance(0.4) ? b(-0.4, 0.4) : 0 });
    if (chance(0.5)) kit.knot([0, 0, 0], b(0.9, 1.2), b(0.05, 0.3), 0.025, { p: whole(1, 3), q: whole(2, 9), way: [b(-1, 1), 1, b(-1, 1)], rows: 40 });
}

export function knot(kit, t) {
    const { b, whole, chance } = t, count = whole(1, 3), way = () => chance(0.5) ? [0, 1, 0] : [b(-1, 1), b(0.2, 1), b(-1, 1)];
    for (let k = 0; k < count; k++) kit.knot([0, 0, 0], b(0.45, 0.8), b(0.15, 0.55), b(0.035, 0.15) / (1 + k * 0.6), { p: whole(1, 5), q: whole(1, 9), wave: chance(0.4) ? whole(1, 7) : 0, beads: chance(0.4) ? whole(8, 60) : 0, flat: b(0.25, 1.2), way: k ? way() : [0, 1, 0], rows: whole(20, 90), cols: whole(3, 8), shine: chance(0.3) ? 1 : 0, spin: k ? b(-0.5, 0.5) : 0 });
    if (chance(0.6)) kit.form([0, 0, 0], b(0.15, 0.4), b(0.15, 0.5), { ...formula(t), rows: 6, cols: 8 });
    if (chance(0.5)) { const y = b(0.4, 0.9); for (const s of [1, -1]) kit.lathe([0, 0, 0], b(0.03, 0.12), 0.004, y, { way: [0, s, 0], sides: whole(0, 6), rows: 6 }); }
}

// Каркас: случайные узлы, размноженные поворотом, и балки между соседями; часть проёмов затянута плёнкой.
export function cage(kit, t) {
    const { b, whole, chance } = t, n = whole(3, 8), mirror = chance(0.5) ? 1 : 0, count = whole(3, 6), thin = b(0.012, 0.04), o = { copies: n, mirror, sides: 0 }, step = 2 * PI / n;
    const nodes = Array.from({ length: count }, (_, k) => polar(b(0.15, 1), b(0, step / (mirror ? 2 : 1)), 1.1 - 2.2 * (k + b(0, 1)) / count));
    const next = ([x, y, z]) => mirror ? [x, y, -z] : [x * cos(step) - z * sin(step), y, x * sin(step) + z * cos(step)], bow = b(-0.4, 0.4), size = b(1.4, 4);
    const beam = (p, q, r = thin) => kit.tube(p, add(p, add(q, p, -1), 0.5).map((x, i) => i === 1 ? x : x * (1 + bow)), q, r, r, { ...o, rows: 4 });
    nodes.forEach((p, k) => {
        kit.form(p, thin * size, thin * size, { ...formula(t), ...o, rows: 2, cols: 4 });
        beam(p, next(p));
        if (k) beam(nodes[k - 1], p);
        if (k > 1 && chance(0.6)) beam(nodes[k - 2], p, thin * 0.6);
        if (k && chance(0.5)) beam(next(nodes[k - 1]), p, thin * 0.7);
        if (k && chance(0.45)) kit.tube(nodes[k - 1], add(nodes[k - 1], add(p, nodes[k - 1], -1), 0.5), p, 0.02, 0.02, { ...o, bulge: b(0.1, 0.3), flat: 0.05, rows: 8, cols: 2 });
    });
    if (chance(0.7)) beam([0, 1.2, 0], nodes[0]); if (chance(0.7)) beam([0, -1.2, 0], nodes.at(-1));
    if (chance(0.6)) kit.form([0, b(-.3, .3), 0], b(0.15, 0.4), b(0.15, 0.5), { ...formula(t), rows: 6, cols: 9, shine: 1 });
}

// Раковина: камеры растут по логарифмической спирали.
export function spiral(kit, t) {
    const { b, whole, chance, pick } = t, turns = b(1.2, 4), growth = b(0.12, 0.42), rise = chance(0.5) ? b(0.3, 1.6) : 0, count = whole(22, 38), kind = pick(['tube', 'ball', 'form', 'ring']), spikes = chance(0.55), f = formula(t), long = b(0.2, 1), fat = b(0.5, 1.2);
    const at = k => { const a = turns * 2 * PI * k / count, r = exp(growth * (a - turns * 2 * PI)); return [...polar(r, a, -rise * r), r]; };
    for (let k = 0; k < count; k++) {
        const [x, y, z, r] = at(k), p = [x, y, z], q = at(k + 1).slice(0, 3), way = along(add(q, p, -1)), size = r * fat * 0.42;
        if (kind === 'tube') kit.tube(p, add(p, add(q, p, -1), 0.5), add(q, add(q, p, -1), 0.25), size, size * 1.12, { rows: 2, cols: 7 });
        if (kind === 'ball') kit.ball(p, size, size, { rows: 3, cols: 6, rough: 0.05 });
        if (kind === 'form') kit.form(p, size, size, { ...f, way, rows: 3, cols: 6 });
        if (kind === 'ring') kit.ring(p, size, size * 0.18, { way, rows: 8, cols: 3 });
        if (spikes && k % 2 && kit.list.length < 58) kit.lathe(add(p, [0, size * 0.7, 0]), size * 0.22, 0.003, size * long * 2.4, { way: [x / r * 0.6, 1, z / r * 0.6] });
    }
}

// Рост по золотому углу, как у подсолнуха и шишки: закон размера, наклона и сама чешуя каждый раз другие.
export function golden(kit, t) {
    const { b, whole, chance, pick } = t, count = whole(26, 56), body = pick(['dome', 'ball', 'cone', 'disc', 'vase']), kind = pick(['spike', 'petal', 'bead', 'form', 'box']), angle = chance(0.7) ? 2.39996 : b(0.6, 3), lean = b(-0.6, 1.4), size = b(0.12, 0.3), swell = b(-1, 1), f = formula(t);
    for (let k = 0; k < count; k++) {
        const s = (k + 0.5) / count, a = k * angle, [r, y] = { dome: [sqrt(s), 0.8 * sqrt(1 - s)], ball: [sqrt(1 - (2 * s - 1) ** 2) * 0.75, 0.9 - 1.8 * s], cone: [s * 0.7, 1.2 - 2 * s], disc: [sqrt(s), 0.1 * cos(s * 9)], vase: [0.35 + 0.3 * sin(s * 6), 1.1 - 2.2 * s] }[body];
        const p = polar(r, a, y), way = along([cos(a), lean, sin(a)]), L = size * exp(swell * (s - 0.5) * 1.6);
        if (kind === 'spike') kit.lathe(p, L * 0.3, 0.003, L * 2.2, { way, rows: 2 });
        if (kind === 'petal') kit.tube(p, add(p, way, L), add(add(p, way, L * 1.7), [0, L * swell, 0]), 0.01, 0.005, { bulge: L * 0.5, flat: 0.1, rows: 4, cols: 2, sway: 0.02 });
        if (kind === 'bead') kit.ball(p, L * 0.55, L * 0.55, { rows: 3, cols: 6, shine: k % 5 ? 0 : 1 });
        if (kind === 'form') kit.form(p, L * 0.7, L * 0.7, { ...f, way, rows: 3, cols: 6 });
        if (kind === 'box') kit.box(p, L * 0.8, L * 1.6, L * 0.8, { way, rows: 3, shine: k % 3 ? 0 : 1 });
    }
    if (body !== 'disc') kit.ball([0, 0, 0], body === 'vase' ? 0.3 : 0.5, 0.75, { rows: 8, cols: 12 }); else kit.lathe([0, -0.9, 0], 0.03, 0.06, 0.95, { rows: 8 });
    if (chance(0.4)) kit.tube([0, -0.6, 0], [0.2, -0.9, 0], [b(0.3, 0.8), -b(1, 1.5), 0], 0.05, 0.005, { copies: whole(3, 8), sway: 0.08 });
}
