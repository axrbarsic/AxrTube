// Выросшее: снежинки, друзы, цветы, медузы, крылатые звери, деревья и то, чему нет имени.
import { add, along } from './kit.js';
import { rock } from './built.js';
const { PI, cos, sin, sqrt } = Math;

export function snow(kit, t) {
    const { b, whole, chance, pick } = t, n = pick([6, 6, 6, 6, 5, 8, 12]), thick = b(0.03, 0.055), angle = PI / 3 * (n === 6 ? 1 : b(0.7, 1.2)), layers = whole(1, 2);
    for (let l = 0; l < layers; l++) {
        const y = l * b(0.12, 0.3), L = l ? b(0.45, 0.75) : 1.1, twigs = whole(3, 6), shape = b(0.5, 2), o = { copies: n, sides: 4, rows: 8, cols: 4 };
        kit.tube([0, y, 0], [L / 2, y, 0], [L, y, 0], thick * 1.2, thick * 0.6, { ...o, flat: 0.9 });
        for (let k = 0; k < twigs; k++) {
            const x = L * (0.22 + 0.7 * (k + b(0.1, 0.9)) / twigs), long = L * b(0.14, 0.42) * (1 - (x / L) ** shape * 0.75), dx = long * cos(angle), dz = long * sin(angle);
            kit.tube([x, y, 0], [x + dx / 2, y, dz / 2], [x + dx, y, dz], thick * 0.8, thick * 0.35, { ...o, mirror: 1, flat: 0.8 });
            if (long > 0.2 && kit.list.length < 50) for (const s of [0.45, 0.75]) kit.tube([x + dx * s, y, dz * s], [x + dx * s + long * 0.15, y, dz * s], [x + dx * s + long * 0.3, y, dz * s], thick * 0.5, thick * 0.2, { ...o, mirror: 1 });
            if (chance(0.3)) kit.lathe([x + dx, y - thick / 2, dz], thick * 1.6, thick * 1.6, thick, { copies: n, mirror: 1, sides: 6, cols: 6, rows: 1 });
        }
        if (chance(0.7)) kit.lathe([L, y - thick, 0], thick * b(1.5, 3), thick * b(0.5, 3), thick * 2, { copies: n, sides: 6, cols: 6, rows: 1 });
        if (chance(0.6)) { const x = L * b(0.3, 0.6); kit.lathe([x, y - thick * 0.4, 0], x * 0.3, x * 0.3, thick * 0.8, { copies: n, sides: 6, cols: 12, rows: 1 }); }
    }
    for (let k = whole(2, 4), r = b(0.2, 0.36); k--; r *= 0.7) for (const s of [1, -1]) kit.lathe([0, 0, 0], r, r * 0.8, thick * (1.2 + (3 - k) * 0.9), { way: [0, s, 0], sides: n, cols: n * 2, rows: 1 });
    if (chance(0.5)) for (const s of [1, -1]) kit.lathe([0, 0, 0], 0.09, 0.003, b(0.3, 0.8), { way: [0, s, 0], sides: n, cols: n, rows: 4 });
}

export function crystal(kit, t) {
    const { b, whole, chance } = t, n = whole(3, 6), tail = b(0, 1);
    const shard = (at, way, r, long, copies) => { const sides = whole(4, 7), o = { way, sides, cols: sides, copies, twist: 0 }; kit.lathe(at, r * b(0.5, 0.9), r, long, { ...o, rows: 1 }); kit.lathe(add(at, along(way), long), r, 0.003, r * b(1.2, 3), { ...o, rows: 1 }); };
    shard([0, 0, 0], [b(-.1, .1), 1, b(-.1, .1)], b(0.14, 0.24), b(0.7, 1.1), 1);
    shard([0, 0, 0], [b(-.1, .1), -1, b(-.1, .1)], b(0.12, 0.22), b(0.2, 0.9) * (0.4 + tail), 1);
    for (let k = whole(8, 14); k--;) { const up = b(-0.9, 1.3), a = b(0, 6.28); shard([0, 0, 0], [cos(a), up, sin(a)], b(0.05, 0.13), b(0.3, 0.8), n); }
    for (let k = whole(4, 9); k--;) { const a = b(0, 6.28), way = along([cos(a), b(-1, 1), sin(a)]); shard(way.map(x => x * 0.15), way, b(0.03, 0.08), b(0.2, 0.7), chance(0.5) ? n : 1); }
    kit.ball([0, 0, 0], 0.26, 0.26, { rough: 0.3, sides: 6, rows: 4, cols: 6 });
    if (chance(0.4)) kit.ring([0, b(-.2, .3), 0], b(0.8, 1), 0.03, { sides: 4, spin: b(-.5, .5), rows: 40, teeth: whole(10, 40) });
}

export function flower(kit, t) {
    const { b, whole, chance } = t, whorls = whole(3, 7), n = whole(3, 9), cup = b(0.1, 1.2), curl = b(-0.5, 0.7), wide = b(0.7, 1.5);
    for (let k = 0; k < whorls; k++) {
        const s = (k + 1) / whorls, L = 0.25 + 0.85 * s, a = k * 2.39996, up = cup * (1.25 - s), at = (r, y) => [r * cos(a), y, r * sin(a)];
        kit.tube(at(0.04, -0.05 * k), at(L * 0.6, L * up + 0.1), at(L, L * up * 0.8 + curl * s - 0.05 * k), 0.03, 0.015, { copies: n + (chance(0.3) ? 1 : 0), bulge: L * wide / n * 1.6, flat: 0.09, sway: 0.05, rows: 9, cols: 6 });
    }
    kit.ball([0, 0.06, 0], b(0.08, 0.18), b(0.08, 0.25), { rows: 6, cols: 14, shine: 1, rough: 0.1 });
    for (let k = whole(1, 3); k--;) { const r = b(0.12, 0.4), y = b(0.35, 0.8), c = whole(5, 14); kit.tube([0.03, 0, 0], [r * 0.3, y * 0.7, 0], [r, y, 0], 0.012, 0.007, { copies: c, sway: 0.05 }); kit.ball([r, y, 0], 0.03, 0.045, { copies: c, shine: 1 }); }
    const deep = b(0.6, 1.4), dx = b(-.3, .3), dz = b(-.3, .3);
    kit.tube([0, -0.1, 0], [dx, -deep / 2, dz], [0, -deep, 0], 0.05, 0.02, { rows: 12 });
    for (let k = whole(2, 4); k--;) { const y = -deep * b(0.3, 0.8), L = b(0.3, 0.6), a = b(0, 6); kit.tube([0, y, 0], [L * 0.5 * cos(a), y + 0.25, L * 0.5 * sin(a)], [L * cos(a), y + b(-.1, .3), L * sin(a)], 0.01, 0.005, { bulge: 0.12, flat: 0.08, copies: whole(1, 3), sway: 0.06, rows: 8, cols: 2 }); }
    kit.tube([0, -deep, 0], [0.1, -deep - 0.2, 0], [b(0.2, 0.5), -deep - b(0.1, 0.5), 0], 0.02, 0.003, { copies: whole(3, 8), sway: 0.08 });
}

export function medusa(kit, t) {
    const { b, whole, chance } = t, R = b(0.6, 0.85), high = R * b(0.6, 1.3), n = whole(6, 16), lobes = whole(0, 2) * n;
    kit.ball([0, 0, 0], R, high, { from: b(-0.35, 0), lobes, rows: whole(5, 12), cols: n * 2 });
    kit.ball([0, high * 0.05, 0], R * 0.55, high * 0.55, { from: -0.3, rows: 5, cols: n, shine: 1 });
    kit.ring([0, -0.02, 0], R, 0.03, { teeth: n * 2, rows: n * 2 });
    for (const [r, long, c] of [[0.95, b(0.7, 1.6), n], [0.7, b(0.5, 1.2), whole(4, 9)]]) kit.tube([R * r, 0, 0], [R * r * b(0.9, 1.6), -long * 0.4, b(-.3, .3)], [R * r * b(0.3, 1.1), -long, b(-.4, .4)], 0.025, 0.004, { copies: c, sway: 0.2, rows: 14 });
    kit.tube([R * 0.2, 0.05, 0], [R * 0.6, -0.5, 0.1], [R * 0.15, -b(0.8, 1.5), 0], 0.05, 0.01, { bulge: 0.08, flat: 0.25, copies: whole(3, 5), sway: 0.16, rows: 18, cols: 6 });
    if (chance(0.6)) kit.lathe([0, high * 0.9, 0], 0.05, 0.004, b(0.2, 0.5), { copies: 1 });
    if (chance(0.6)) kit.lathe([R * 0.62, high * 0.72, 0], 0.035, 0.004, b(0.1, 0.35), { way: [1, 1.3, 0], copies: n });
}

// Крылатый зверь: хребет, крылья на костях, шея, рога, хвост и гребень.
export function beast(kit, t) {
    const { b, whole, chance } = t, fat = b(0.13, 0.24), up = b(0.1, 0.6), neck = [b(0.75, 1), up, 0], tail = [-b(1, 1.5), b(-0.4, 0.5), b(-.3, .3)], wing = b(0.9, 1.4), lift = b(0.1, 0.7), fingers = whole(3, 6);
    kit.tube([0.45, 0.06, 0], [0, -0.06, 0], [-0.5, 0, 0], fat * 0.6, fat * 0.45, { bulge: fat * 0.6, rows: 14, cols: 10 });
    kit.tube([0.42, 0.06, 0], [0.75, -0.02, 0], neck, fat * 0.6, fat * 0.35, { rows: 12, cols: 8 });
    kit.tube([-0.45, 0, 0], [-0.85, -0.15, b(-.4, .4)], tail, fat * 0.5, 0.008, { sway: 0.015, rows: 20, cols: 8 });
    const nose = add(neck, [b(0.25, 0.42), b(-.12, .02), 0]);
    kit.tube(add(neck, [-0.05, 0, 0]), add(neck, [0.12, 0.07, 0]), nose, fat * 0.42, fat * 0.14, { flat: 0.8, rows: 5, cols: 8 }); kit.ball(add(neck, [0.1, 0.05, fat * 0.33]), 0.022, 0.022, { mirror: 1, shine: 1, rows: 1, cols: 1 });
    for (let k = whole(1, 3); k--;) kit.tube(add(neck, [0, 0.05, 0.05]), add(neck, [-0.12, 0.2, 0.08 + k * 0.06]), add(neck, [-b(0.2, 0.45), b(0.1, 0.35), 0.1 + k * 0.1]), 0.028, 0.003, { mirror: 1 });
    const elbow = [0.35, lift, wing * 0.45], root = [0.28, 0.08, fat * 0.7];
    kit.tube(root, [0.35, lift * 0.8, wing * 0.2], elbow, 0.045, 0.03, { mirror: 1, sway: 0.1 });
    for (let k = 0; k < fingers; k++) {
        const s = k / (fingers - 1), tip = [0.35 - s * 1.05, lift * (0.9 - s * 0.6) - 0.1, wing * (1.05 - s * 0.55)], bend = [(elbow[0] + tip[0]) / 2 + 0.1, lift * 1.15, (elbow[2] + tip[2]) / 2];
        kit.tube(elbow, bend, tip, 0.02, 0.005, { mirror: 1, sway: 0.16 });
        kit.tube(elbow, add(bend, [-0.08, -0.01, -0.03]), add(tip, [-0.06, 0, -0.05]), 0.02, 0.04, { mirror: 1, flat: 0.05, bulge: wing * 0.62 / fingers, sway: 0.16, rows: 10, cols: 2 });
    }
    for (let k = 0, n = whole(4, 9); k < n; k++) { const x = 0.45 - k / n; kit.lathe([x, fat * 0.75, 0], 0.035, 0.002, b(0.1, 0.22), { way: [-0.5, 1, 0], flat: 0.3 }); }
    for (const x of [0.25, -0.35]) { kit.tube([x, -fat * 0.4, fat * 0.6], [x - 0.12, -0.25, fat * 1.4], [x + 0.05, -0.42, fat * 1.2], 0.05, 0.02, { mirror: 1 }); kit.tube([x + 0.05, -0.42, fat * 1.2], [x + 0.12, -0.44, fat * 1.4], [x + 0.18, -0.5, fat * 1.5], 0.02, 0.003, { mirror: 1 }); }
    if (chance(0.6)) kit.tube(tail, add(tail, [-0.12, 0.05, 0]), add(tail, [-0.3, 0.05, 0]), 0.01, 0.004, { bulge: 0.1, flat: 0.1, rows: 4, cols: 2 });
}

export function tree(kit, t) {
    const { b, whole, chance } = t, forks = whole(2, 3), copies = whole(2, 4), spread = b(0.4, 0.9), leaf = chance(0.7);
    rock(kit, t, b(0.5, 0.8), 0, b(0.4, 0.9));
    kit.tube([0, 0, 0], [b(-.15, .15), 0.3, b(-.15, .15)], [0, 0.6, 0], 0.13, 0.08, { rows: 8, cols: 9 });
    kit.tube([0.05, 0.12, 0], [0.25, 0.1, 0.05], [b(0.35, 0.5), -0.1, 0.1], 0.05, 0.008, { copies: whole(4, 7) });
    const grow = (at, way, long, r, depth) => {
        const end = add(at, way, long), bend = add(add(at, way, long / 2), [b(-.1, .1), -0.06, b(-.1, .1)]);
        kit.tube(at, bend, end, r, r * 0.55, { copies, rows: 4, cols: 6 });
        if (!depth) { const s = b(0.13, 0.24); if (leaf) kit.ball(end, s, s * b(0.5, 0.9), { copies, rough: 0.3, rows: 5, cols: 8 }); else kit.ball(end, s * 0.4, s * 0.5, { copies, shine: 1, rows: 3, cols: 5 }); return; }
        for (let k = 0; k < forks; k++) grow(end, along(add(way, [b(-1, 1) * spread, b(-0.1, 0.7), b(-1, 1) * spread])), long * b(0.6, 0.85), r * 0.55, depth - 1);
    };
    grow([0, 0.55, 0], along([spread, b(0.5, 1), b(-.3, .3)]), b(0.35, 0.5), 0.075, 2);
    if (leaf) kit.ball([0, b(1.1, 1.4), 0], 0.32, 0.26, { rough: 0.3, rows: 6, cols: 10 });
}

// Без имени: деталь выпускает из себя детали поменьше, и так несколько раз.
export function wild(kit, t) {
    const { b, whole, pick, chance } = t, rules = Array.from({ length: 3 }, () => ({ kind: pick(['lathe', 'lathe', 'ball', 'ring', 'tube', 'tube']), sides: pick([0, 0, 3, 4, 5, 6]), copies: whole(3, 9), up: b(-0.9, 1), size: b(0.4, 0.75), twist: chance(0.4) ? b(-3, 3) : 0, thin: b(0.12, 0.4), kids: whole(1, 3), flat: chance(0.3) ? 0.12 : b(0.5, 1), rows: whole(3, 12) }));
    const sprout = (at, way, size, depth, copies) => {
        const { kind, sides, twist, thin, flat, rows, kids } = rules[depth % 3], r = size * thin, o = { copies, sides, twist, rows, cols: sides || 10, shine: depth === 0 ? 1 : 0 }, end = add(at, way, size);
        if (kind === 'lathe') kit.lathe(at, r, r * b(0.1, 0.9), size, { ...o, way, bulge: r * b(-0.4, 0.9), flat });
        if (kind === 'ball') kit.ball(add(at, way, size / 2), size * 0.4, size * 0.5, { ...o, way, lobes: whole(0, 1) * whole(3, 12) });
        if (kind === 'ring') kit.ring(add(at, way, size / 2), size * 0.5, r * 0.35, { ...o, way, rows: 24, teeth: chance(0.4) ? whole(8, 30) : 0 });
        if (kind === 'tube') kit.tube(at, add(add(at, way, size * 0.5), [0, b(-.4, .4) * size, b(-.3, .3) * size]), end, r * 0.4, r * 0.1, { ...o, bulge: r * 0.6, flat, sway: 0.05 });
        if (depth > 2) return;
        const next = rules[(depth + 1) % 3];
        for (let k = 0; k < kids; k++) {
            const s = b(0.35, 1), from = add(at, way, size * s), a = depth ? b(0, 6.28) : 0;
            sprout(from, along(depth ? add(way, [cos(a) * 0.9, next.up * 0.7, sin(a) * 0.9]) : [1, next.up, 0]), size * next.size, depth + 1, depth ? copies : next.copies);
        }
    };
    sprout([0, 0, 0], [0, 1, 0], 0.8, 0, 1);
    if (chance(0.7)) { rules.reverse(); sprout([0, 0, 0], [0, -1, 0], b(0.4, 0.8), 0, 1); }
}
