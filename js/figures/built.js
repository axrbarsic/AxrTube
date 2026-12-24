// Рукотворное: замки, пагоды, корабли, механизмы. Каждый чертёж — правила, а не готовая модель: числа, ярусы и детали решает случай.
import { add } from './kit.js';
const { floor, PI, cos, sin, sqrt } = Math;
const polar = (r, a, y = 0) => [r * cos(a), y, r * sin(a)];

export function rock(kit, { b, whole }, r, y, deep) {
    kit.lathe([0, y - deep, 0], r * b(0.02, 0.2), r, deep, { bulge: r * b(-0.05, 0.3), rough: b(0.14, 0.3), rows: whole(3, 7), cols: whole(9, 20), sides: 0 });
    kit.lathe([0, y - 0.02, 0], r * 1.01, r * 0.96, 0.06, { rough: 0.06, rows: 1 });
    for (let n = whole(1, 5); n--;) { const a = b(0, 6.28), q = r * b(0.2, 0.75), at = polar(q, a, y - deep * b(0.3, 0.8)); kit.tube(at, add(at, [b(-.1, .1), -deep * 0.3, b(-.1, .1)]), add(at, [b(-.2, .2), -deep * b(0.4, 0.8), b(-.2, .2)]), r * b(0.04, 0.14), 0.005, {}); }
}

// Башня: ствол, иногда второй ярус, венец с зубцами и крыша.
function tower(kit, t, at, r, high, o) {
    const { b, chance, pick, whole } = t, { sides, roof, copies = 1 } = o, base = { copies, sides, cols: sides || whole(6, 10) };
    kit.lathe(at, r * b(1, 1.25), r * o.slim, high, { ...base, rows: whole(3, 8), shine: 1, twist: o.twist });
    const top = add(at, [0, high, 0]), crown = r * o.slim * o.flare;
    kit.lathe(top, r * o.slim, crown, r * 0.5, { ...base, rows: 1 });
    kit.lathe(add(top, [0, r * 0.5, 0]), crown, crown, r * 0.35, { ...base, rows: 1, merlons: whole(5, 10) });
    if (roof === 'spire') kit.lathe(add(top, [0, r * 0.55, 0]), crown * 0.92, 0.004, r * o.point, { ...base, bulge: -r * o.hollow, rows: 5 });
    if (roof === 'dome') { kit.ball(add(top, [0, r * 0.9, 0]), crown * 0.95, crown * o.point * 0.45, { copies, from: -0.4, rows: 5, cols: whole(8, 14), lobes: whole(0, 2) * 8 }); kit.lathe(add(top, [0, r * 0.9 + crown * o.point * 0.44, 0]), r * 0.1, 0.003, r * 1.2, { copies }); }
}

export function castle(kit, t) {
    const { b, whole, pick, chance } = t, R = 1, count = whole(3, 8), sides = pick([0, 0, 4, 6, 8]), style = () => ({ sides, roof: pick(['spire', 'spire', 'dome', 'flat']), slim: b(0.72, 1), flare: b(1.15, 1.6), point: b(2, 5.5), hollow: b(0, 0.35), twist: chance(0.2) ? b(-1.5, 1.5) : 0 });
    rock(kit, t, R * 1.12, 0, b(0.6, 1.5));
    const outer = R * b(0.72, 0.92), wall = b(0.18, 0.4), r = b(0.09, 0.15), span = 2 * outer * sin(PI / count), look = style();
    tower(kit, t, [outer, 0, 0], r, wall * b(1.2, 2), { ...look, copies: count });
    const half = PI / count, mid = outer * cos(half);
    kit.lathe(polar(mid, half), span * 0.7071, span * 0.7071, wall, { copies: count, sides: 4, flat: 0.07 / span, turn: [0, sin((PI / 2 - half) / 2), 0, cos((PI / 2 - half) / 2)], rows: 3, cols: 4, merlons: whole(8, 20) });
    let y = 0, wide = outer * b(0.4, 0.62);
    for (let n = whole(2, 4), k = 0; k < n; k++) {
        const high = b(0.25, 0.7) * (1 - k * 0.12), s = pick([0, 4, 6, 8, count]);
        kit.lathe([0, y, 0], wide, wide * b(0.82, 1), high, { sides: s, rows: whole(3, 7), cols: s || whole(8, 16), shine: 1, merlons: whole(8, 24) });
        if (chance(0.7)) tower(kit, t, [wide * 0.95, y + high * b(0, 0.5), 0], wide * b(0.13, 0.24), high * b(0.7, 1.4), { ...style(), copies: whole(3, 7) });
        y += high; wide *= b(0.5, 0.74);
    }
    tower(kit, t, [0, y, 0], wide, b(0.3, 0.9), { ...style(), roof: pick(['spire', 'dome']) });
    if (chance(0.5)) for (let k = whole(1, 3); k--;) { const at = polar(b(1.25, 1.5), b(0, 6), b(-0.4, 0.6)); kit.ball(at, b(0.05, 0.13), b(0.05, 0.13), { rough: 0.25, copies: whole(1, 3), spin: b(0.1, 0.4) }); }
}

export function pagoda(kit, t) {
    const { b, whole, pick, chance } = t, sides = pick([4, 4, 6, 8, 0]), count = whole(4, 9), shrink = b(0.76, 0.92), eave = b(1.25, 1.75), curl = b(0.05, 0.3), posts = sides || 10;
    let r = 0.62, y = 0.12;
    if (chance(0.6)) rock(kit, t, 1.1, 0, b(0.4, 1.1)); else kit.lathe([0, -0.25, 0], 0.6, 1, 0.25, { sides, rows: 3, cols: posts });
    for (let k = 0; k < 3; k++) kit.lathe([0, k * 0.045, 0], r * (1.6 - k * 0.15), r * (1.6 - k * 0.15), 0.045, { sides, rows: 1, cols: posts });
    for (let k = 0; k < count; k++) {
        const high = r * b(0.42, 0.62), turn = sides === 4 ? PI / 4 : 0;
        kit.lathe([0, y, 0], r * 0.8, r * 0.78, high, { sides, rows: 3, cols: posts * 2, shine: 1 });
        kit.lathe(polar(r * 0.98, turn, y), r * 0.045, r * 0.045, high, { copies: posts * (chance(0.5) ? 2 : 1) });
        kit.lathe([0, y + high, 0], r * eave, r * 0.72, r * 0.36, { sides, bulge: -r * curl, rows: 4, cols: posts * 3 });
        y += high + r * 0.3; r *= shrink;
    }
    kit.lathe([0, y, 0], r * 0.5, 0.004, r * b(2, 4), { rows: 6 });
    for (let k = whole(2, 5); k--;) kit.ring([0, y + r * (0.4 + k * 0.3), 0], r * (0.5 - k * 0.07), r * 0.05);
}

export function ship(kit, t) {
    const { b, whole, chance, pick } = t, L = 1.2, wide = b(0.2, 0.34), hung = chance(0.55), y = hung ? -0.55 : 0, rise = b(0.1, 0.4);
    kit.tube([-L, y + rise * 0.6, 0], [0, y - rise * 0.7, 0], [L, y + rise, 0], wide * 0.55, 0.02, { bulge: wide * 0.6, flat: b(0.7, 1.1), rows: whole(9, 20), cols: whole(8, 14), shine: 1 });
    kit.tube([-L * 0.95, y + wide * 0.65, 0], [0, y + wide * 0.35, 0], [L * 0.9, y + wide * 0.8, 0], wide * 0.5, 0.02, { bulge: wide * 0.62, flat: 0.08, rows: 24, cols: 2 });
    kit.tube([L * 0.8, y + rise * 0.8, 0], [L * 1.1, y + rise, 0], [L * 1.45, y + rise * 1.8, 0], 0.03, 0.005);
    for (let k = 0, n = whole(1, 3); k < n; k++) kit.box([-L * (0.85 - k * 0.12), y + wide * (0.7 + k * 0.45), 0], 0.42 - k * 0.1, wide * 0.5, wide * (1.5 - k * 0.3), { rows: 2, cols: 12, shine: 1 });
    if (hung) {
        const r = b(0.32, 0.5), top = y + wide + r * b(1.25, 1.6), n = whole(1, 2);
        for (let k = 0; k < n; k++) kit.ball([0, top, n > 1 ? r * 0.75 : 0], r * (n > 1 ? 0.72 : 1), L * b(1, 1.25), { way: [1, 0, 0], mirror: n > 1 ? 1 : 0, rows: whole(8, 16), cols: whole(8, 18), lobes: chance(0.5) ? whole(6, 12) : 0 });
        for (let k = 0; k < 5; k++) { const x = L * (k / 2 - 1) * 0.7; kit.tube([x, y + wide * 0.6, wide * 0.8], [x, y + wide * 1.5, wide * 1.4], [x * 1.05, top - r * 0.5, r * 0.75], 0.009, 0.009, { mirror: 1 }); }
        kit.tube([-L * 0.75, top, 0], [-L * 1.1, top + r, 0], [-L * 1.35, top + r * 1.5, 0], 0.2, 0.1, { flat: 0.08, roll: PI / 2, rows: 6 });
        kit.tube([-L * 0.75, top, r * 0.4], [-L * 1.1, top, r], [-L * 1.35, top - 0.05, r * 1.6], 0.2, 0.1, { flat: 0.08, mirror: 1, rows: 6 });
    } else for (let k = 0, n = whole(2, 4); k < n; k++) {
        const x = L * (0.62 - k * 1.25 / (n - 0.4)), high = b(0.95, 1.4), sails = whole(2, 4);
        kit.lathe([x, y + 0.1, 0], 0.03, 0.01, high);
        for (let s = 0; s < sails; s++) {
            const at = y + 0.42 + s * high * 0.8 / sails, w = b(0.5, 0.62) * (1 - s * 0.18), belly = b(0.12, 0.28);
            kit.tube([x, at + 0.12, -w], [x + belly * 2, at + 0.12, 0], [x, at + 0.12, w], high * 0.31 / sails, high * 0.31 / sails, { bulge: 0.02, flat: 0.06, roll: PI / 2, rows: 8, cols: 2, sway: 0.03 });
            kit.tube([x, at + 0.12 + high * 0.33 / sails, -w], [x, at + 0.12 + high * 0.33 / sails, 0], [x, at + 0.12 + high * 0.33 / sails, w], 0.012, 0.012);
        }
    }
    if (chance(0.7)) for (let k = whole(1, 3); k--;) { const x = b(-0.7, 0.4), z = wide * b(1.5, 2.6); kit.lathe([x, y + 0.05, z], 0.07, 0.05, 0.32, { way: [1, 0, 0], mirror: 1, rows: 4, cols: 8, shine: 1 }); kit.tube([x + 0.1, y, 0], [x + 0.1, y - 0.05, z / 2], [x + 0.1, y + 0.05, z], 0.03, 0.02, { mirror: 1, flat: 0.4 }); }
    if (chance(0.5)) kit.tube([-0.2, y, wide * 0.6], [-0.2, y + 0.15, 0.7], [-0.7, y + b(-0.1, 0.6), 1.15], 0.25, 0.03, { flat: 0.06, mirror: 1, rows: 7, cols: 2, sway: 0.08 });
}

// Небесный механизм: кольца в кольцах, шестерни, спицы и спутники.
export function engine(kit, t) {
    const { b, whole, chance, pick } = t, tilt = () => [b(-1, 1), b(0.2, 1), b(-1, 1)];
    const r = b(0.18, 0.36);
    kit.ball([0, 0, 0], r, r * b(0.8, 1.2), { rows: whole(4, 12), cols: whole(6, 20), sides: pick([0, 0, 4, 6]), shine: 1, spin: b(0.2, 0.7) });
    for (let k = 0, n = whole(3, 6); k < n; k++) { const R = r + (1.1 - r) * (k + 1) / n; kit.ring([0, 0, 0], R, b(0.02, 0.06), { way: chance(0.3) ? [0, 1, 0] : tilt(), flat: b(0.6, 3), sides: pick([0, 4, 4]), twist: pick([0, 0, 1, 2]), teeth: chance(0.45) ? whole(16, 60) : 0, rows: whole(12, 60), cols: 4, spin: b(-0.8, 0.8) }); }
    for (let k = whole(1, 3); k--;) { const R = b(0.4, 1), y = b(-0.7, 0.7); kit.ring([0, y, 0], R, 0.05, { flat: 1.4, sides: 4, teeth: whole(14, 40), spin: b(-0.6, 0.6), rows: 30, cols: 4 }); kit.tube([0, y, 0], [R / 2, y, 0], [R, y, 0], 0.035, 0.02, { copies: whole(3, 8), spin: 0 }); }
    kit.lathe([0, -1.1, 0], 0.02, 0.02, 2.2); kit.lathe([0, 1.0, 0], 0.09, 0.004, 0.35, { sides: 6, rows: 3 }); kit.lathe([0, -1.0, 0], 0.09, 0.004, 0.35, { way: [0, -1, 0], sides: 6, rows: 3 });
    for (let k = whole(2, 5); k--;) { const s = b(0.05, 0.13); kit.ball([b(0.5, 1.05), b(-0.6, 0.6), 0], s, s, { copies: whole(1, 4), spin: b(-0.7, 0.7), rows: 5, cols: 8, shine: chance(0.5) ? 1 : 0 }); }
}
