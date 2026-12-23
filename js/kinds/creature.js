import { body } from './bodies.js';
import { edges, place, look } from './fit.js';
const { floor, exp, log } = Math;

// Чем выращено тело. Смысл чисел — в gpu/kinds/bodies.js; разброс нарочно широкий, чтобы соседи не были роднёй.
const GROW = [
    ({ b, log_, sign, chance }, p) => p.splice(0, 24, floor(log_(5400, 22000)), b(24, 60), b(1.5, 6), b(0.5, 4), b(0.2, 2.6), b(0.6, 3) * sign(), b(0.025, 0.13), b(2, 7),
        b(0, 1.4), b(0.05, 0.5), b(0.5, 3), b(0, 4), b(0.03, 0.5), b(2, 10), b(1, 7), b(0.5, 9), b(0.5, 4), b(0.6, 3) * sign(),
        chance(0.5) ? b(0.3, 1.4) : b(0, 0.2), b(0, 0.04), b(0.4, 1.8) * sign(), b(10, 80), chance(0.6) ? 1 : 0, b(0, 8)),
    ({ b, log_, sign, chance }, p) => {
        const isCoiled = chance(0.35), isCrowned = chance(0.4), isAround = chance(0.5), start = isCrowned ? b(0, 1) : b(0, 0.35);
        p.splice(0, 24, floor(log_(12, 160)), floor(log_(6, 70)), b(0.25, 0.8), floor(b(1, 9)), chance(0.6) ? b(0.1, 0.7) : 0, b(0.15, 1.1), b(0.05, 1.6), b(0.05, 1.6),
            floor(b(1, 16)), chance(0.6) ? b(0.1, 0.8) : 0, b(0.8, 4) * sign(), log_(0.05, 0.6), isCoiled ? b(3, 16) * sign() : b(-2.4, 2.4), isCoiled ? b(0.6, 2.6) : b(-0.8, 0.8), b(0, 0.22), b(3, 16),
            floor(log_(3, 60)), start, isCrowned ? start + b(0, 0.08) : b(0.6, 1), log_(0.15, 1.6), b(0.2, 5) * sign(), b(0, 0.35), b(1, 6) * sign(), b(-1.5, 1.5));
        p.splice(32, 4, b(0, 1.6), isAround || isCrowned ? 1 : 0, chance(0.4) ? b(0.2, 1.4) : 0, floor(b(1, 7)));
    },
    ({ b, log_, sign, chance }, p) => p.splice(0, 12, floor(log_(5, 50)), floor(log_(5, 70)), floor(b(1, 14)), floor(b(1, 9)), log_(0.2, 3.2), log_(0.4, 9), floor(b(1, 4.5)), log_(0.4, 2.6),
        b(0.2, 2) * sign(), chance(0.5) ? b(-3, 3) : 0, b(0.1, 0.9), b(0, 0.25)),
    ({ b, log_, sign, chance }, p) => p.splice(0, 9, floor(b(2, 5)), floor(b(4, 8)), log_(0.2, 1.6), b(0.55, 0.92), b(0.12, 0.5), b(1, 3.5) * sign(), chance(0.7) ? b(0.2, 1.1) : 0, b(-0.9, 0.9),
        chance(0.45) ? 1 : floor(b(2, 10))),
    ({ b, log_, sign, chance }, p) => p.splice(0, 18, floor(b(1, 5)), floor(b(1, 5)), floor(b(1, 6)), b(0, 6.28), b(0, 6.28), b(0, 6.28), floor(b(1, 8)), floor(b(1, 8)), floor(b(1, 8)), chance(0.6) ? b(0.1, 0.8) : 0,
        log_(0.15, 1.3), b(0, 1.2), b(0.2, 0.9) * sign(), floor(log_(30, 500)), b(0.1, 0.9), floor(log_(2, 30)), floor(b(2, 30)), floor(b(1, 7))),
];

export const creature = {
    name: 'Существа', look,
    grow(dice) {
        const { between: b, chance, next } = dice, tools = { b, chance, log_: (low, high) => exp(b(log(low), log(high))), sign: () => chance(0.5) ? 1 : -1 }, p = new Array(64).fill(0);
        p[28] = floor(next() * GROW.length);
        GROW[p[28]](tools, p);
        // Строение: одиночка, звезда из 3–9 тел с общей серединой или стая из 2–7.
        const plan = next(), alone = plan < 0.55, star = plan < 0.75;
        p.splice(24, 4, alone ? 0 : star ? 1 : 2, alone ? 1 : star ? floor(b(3, 10)) : floor(b(2, 8)), chance(0.4) ? b(-3.14, 3.14) : b(-0.5, 0.5), next());
        p.splice(29, 3, chance(0.35) ? b(-2.5, 2.5) : 0, chance(0.35) ? b(-1, 1) : 0, chance(0.25) ? b(0.01, 0.07) : 0);
        const all = [0, 1.7, 4.1].map(t => edges((u, v) => body(p, u, v, t)));
        if (!all.every(e => e.slice(0, 2).every(s => Number.isFinite(s.high - s.low) && s.high - s.low > 0.04 && s.inner > (s.high - s.low) * 0.08))) return null;
        const whole = [0, 1, 2].map(n => ({ low: Math.min(...all.map(e => e[n].low)), high: Math.max(...all.map(e => e[n].high)) }));
        place(whole, b(0.95, 1.4), 0.04).forEach((x, n) => { p[n < 3 ? 56 + n : 57 + n] = x; });
        return p;
    },
    // Живое сидит в кадре ровнее и движется мягче.
    tone: it => ({ grain: it.grain * 0.62, roll: it.roll * 0.6, rush: it.rush * 0.8, trail: it.trail * 0.5, contrast: it.contrast * 0.6 }),
};
