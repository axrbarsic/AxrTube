import { isWhole } from './fit.js';
const { sin, cos, floor } = Math;

// Двойник aim() из gpu/kinds/silk.js.
function aim(p, u, v, body) {
    const drift = [0, 1, 2].map(n => p[20 + n] * sin(p[24 + n] + p[28 + n])), a = [0, 1, 2].map(n => p[n] + drift[n]), b = [0, 1, 2].map(n => p[4 + n] - drift[(n + 2) % 3]);
    let q = [u[0], (floor(u[1] * body[17]) + 0.5) / body[17], (floor(u[2] * body[18]) + 0.5) / body[18]].map(x => (x * 2 - 1) * p[19]);
    // Последний проход бывает неполным: число сминаний тоже меняется плавно.
    for (let k = 0; k < p[16]; k++) {
        const part = Math.min(p[16] - k, 1);
        q = [0, 1, 2].map(n => q[n] + (sin(a[n] * q[(n + 1) % 3] + p[12 + n] + p[32 + n]) + p[8 + n] * cos(b[n] * q[n]) - q[n]) * part);
    }
    return q;
}
const live = { aim, least: 0.9, turns: [24, 25, 26, 32, 33, 34] };

export const silk = {
    name: 'Шёлк', live, pace: 1.3,
    grow(dice) {
        // Знаки одинаковы: на пути от минуса к плюсу преобразование обнулилось бы и сжало фигуру в точку. Разнообразие дают сдвиги.
        const { between: b, chance } = dice, p = new Array(64).fill(0);
        for (let n = 0; n < 3; n++) {
            [p[n], p[4 + n], p[8 + n]] = [b(1.2, 2.5), b(0.8, 2.3), b(0.3, 1.3)];
            [p[12 + n], p[20 + n], p[24 + n], p[28 + n], p[32 + n]] = [b(0, 6.28), b(0.02, 0.22), b(0.2, 1.1), b(0, 6.28), chance(0.4) ? b(-0.25, 0.25) : 0];
        }
        p.splice(16, 4, b(3, 6), floor(b(12, 90)), floor(Math.exp(b(0.7, 3.2))), b(0.5, 1.7));
        p[48] = b(1, 1.3);
        return isWhole(p, live) ? p : null;
    },
    tone: it => ({ grain: it.grain * 0.6, rush: it.rush * 0.8, trail: it.trail * 0.6 }),
};
