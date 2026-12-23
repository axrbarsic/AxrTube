import { fitted } from './fit.js';
const { sin, cos, floor, hypot } = Math;

// Двойник aim() из gpu/kinds/creature.js: числа обязаны совпадать.
function aim(p, u, v, t) {
    const i = floor(u[0] * p[0]), y = i / p[0] * p[1], k = (p[2] + p[3] * sin(y * p[4] - t * p[5])) * cos(i * p[6]);
    const far = y / 8 - p[7], r = hypot(k, far) + p[8] * sin(y * p[9] + t * p[10]);
    const q = p[11] * sin(k * 2) + sin(y * p[12]) * k * (p[13] + p[14] * sin(far * p[15] - r * p[16] + t * p[17]));
    const turn = r * p[18] + r * r * p[19] - t * p[20], side = v[1] < 0.5 ? 1 : -1;
    return [q * sin(turn) + r * 39, (q + p[21] * cos(turn)) * (p[22] > 0.5 ? side : 1), q * cos(turn) * 0.6 + p[23] * k * sin(far + t)];
}

export const creature = {
    name: 'Существа', pace: 1.8,
    grow(dice) {
        const { between: b, chance } = dice, p = new Array(64).fill(0), sign = () => chance(0.5) ? 1 : -1;
        p.splice(0, 24, floor(Math.exp(b(8.6, 10))), b(24, 60), b(1.5, 6), b(0.5, 4), b(0.2, 2.6), b(0.6, 3) * sign(), b(0.025, 0.13), b(2, 7),
            b(0, 1.4), b(0.05, 0.5), b(0.5, 3), b(0, 4), b(0.03, 0.5), b(2, 10), b(1, 7), b(0.5, 9), b(0.5, 4), b(0.6, 3) * sign(),
            chance(0.5) ? b(0.3, 1.4) : b(0, 0.2), b(0, 0.04), b(0.4, 1.8) * sign(), b(10, 80), chance(0.6) ? 1 : 0, b(0, 8));
        return fitted(p, aim, b(1, 1.4)) ? p : null;
    },
    // Живое сидит в кадре ровнее и движется мягче.
    tone: it => ({ grain: it.grain * 0.62, roll: it.roll * 0.4, rush: it.rush * 0.45, trail: it.trail * 0.5, spread: it.spread * 0.4, stiffness: it.stiffness * 0.6 + 14, contrast: it.contrast * 0.6 }),
};
