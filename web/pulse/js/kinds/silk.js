import { fitted } from './fit.js';
const { sin, cos, floor } = Math;

// Двойник aim() из gpu/kinds/silk.js.
function aim(p, u, v, t) {
    const drift = [0, 1, 2].map(n => p[20 + n] * sin(t * p[24 + n] + p[28 + n])), a = [0, 1, 2].map(n => p[n] + drift[n]), b = [0, 1, 2].map(n => p[4 + n] - drift[(n + 2) % 3]);
    let q = [u[0], p[17] > 0.5 ? floor(u[1] * p[17]) / p[17] : u[1], p[18] > 0.5 ? floor(u[2] * p[18]) / p[18] : u[2]].map(x => (x * 2 - 1) * p[19]);
    for (let k = 0; k < p[16]; k++) q = [0, 1, 2].map(n => sin(a[n] * q[(n + 1) % 3] + p[12 + n] + t * p[32 + n]) + p[8 + n] * cos(b[n] * q[n]));
    return q;
}

export const silk = {
    name: 'Шёлк', pace: 1.7,
    grow(dice) {
        const { between: b, chance } = dice, p = new Array(64).fill(0), sign = () => chance(0.5) ? 1 : -1;
        for (let n = 0; n < 3; n++) {
            [p[n], p[4 + n], p[8 + n]] = [b(0.9, 2.4) * sign(), b(0.7, 2.3) * sign(), b(0.2, 1.3) * sign()];
            [p[12 + n], p[20 + n], p[24 + n], p[28 + n], p[32 + n]] = [b(0, 6.28), b(0.02, 0.22), b(0.2, 1.1), b(0, 6.28), chance(0.4) ? b(-0.25, 0.25) : 0];
        }
        p.splice(16, 4, floor(b(3, 7)), floor(b(12, 90)), floor(Math.exp(b(0.7, 3.2))), b(0.5, 1.7));
        return fitted(p, aim, b(1, 1.35)) ? p : null;
    },
    tone: it => ({ grain: it.grain * 0.6, rush: it.rush * 0.5, trail: it.trail * 0.6, spread: it.spread * 0.4, stiffness: it.stiffness * 0.6 + 12 }),
};
