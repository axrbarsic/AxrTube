// Случайная фигура и выступление: перевод SwarmFigure.swift с нравом «Импульса» из SwarmTemper.swift.
export const KIND = { bloom: 0, knot: 1, urchin: 2, mandala: 3, galaxy: 4, helix: 5, crystal: 6, loops: 7, flower: 8, star: 11, comets: 12, tornado: 13,
    rings: 14, tesseract: 15, lattice: 16, gyroid: 17, braid: 18, globe: 19, nebula: 20, mass: 21, sheets: 22, streams: 23, grid: 24, dust: 25, tunnel: 26 };
const K = KIND;
const space = [K.nebula, K.mass, K.sheets, K.streams, K.grid, K.dust, K.tunnel], wide = [K.helix, K.galaxy, K.comets, K.tornado];

// Чем громче звук, тем плотнее и резче формы.
export const tiers = [
    [K.nebula, K.dust, K.streams, K.grid, K.galaxy, K.comets],
    [K.lattice, K.gyroid, K.braid, K.globe, K.loops, K.knot, K.mandala, K.rings, K.sheets, K.flower, K.helix, K.tesseract, K.crystal],
    [K.mass, K.urchin, K.star, K.bloom, K.tunnel, K.tesseract, K.crystal, K.tornado, K.sheets, K.braid, K.lattice],
];
const companions = [[K.dust, K.nebula], [K.nebula, K.streams, K.grid, K.dust, K.sheets], [K.mass, K.streams, K.sheets, K.tunnel, K.nebula]];

export const between = (low, high) => low + Math.random() * (high - low);
export const chance = part => Math.random() < part;
export const pick = list => list[Math.floor(Math.random() * list.length)];
const four = () => [0, 0, 0, 0].map(Math.random);
const whole = (low, high) => Math.floor(between(low, high + 1));

// Высокий голос даёт больше лепестков и витков, низкий меньше.
function folds(pitch) { return Math.max(3, Math.min(9, Math.round(3 + pitch * 7 + between(-1.4, 1.4)))); }

export function figure(kinds, alone, pitch) {
    const kind = pick(kinds), fills = space.includes(kind);
    const copies = alone || fills || wide.includes(kind) ? 1 : pick([1, 1, 1, 2, 3, 3]);
    const size = fills ? between(0.92, 1.12) : { 1: 1, 2: 0.86, 3: 0.74 }[copies] * between(0.88, 1.18);
    return { kind, folds: folds(pitch), copies, turns: whole(2, 7), a: four(), b: four(), c: four(), size, gap: size * between(1.75, 2.1),
        seed: between(0, 100), pace: between(0.5, 1.5) * (chance(0.5) ? 1 : -1) };
}

export function reshape(old, pitch) {
    return { ...old, folds: folds(pitch), turns: whole(2, 7), a: four(), b: four(), c: four() };
}

export function act(tier, recent, pitch) {
    const fresh = tiers[tier].filter(k => !recent.includes(k));
    const main = figure(fresh.length ? fresh : tiers[tier], false, pitch);
    const side = figure(companions[tier].filter(k => k !== main.kind), true, pitch);
    if (!space.includes(main.kind) && !wide.includes(main.kind)) { main.size *= 1.3; main.gap *= 1.3; }
    return { main, side, tier, share: between(0.25, 0.5), spread: between(0, 0.04), order: Math.random(), stiffness: between(42, 70),
        damping: between(0.2, 0.8), swell: between(0.4, 0.8), style: whole(0, 5), length: between(0.24, 0.75) };
}
