import { luck } from '../random.js';

// Одни и те же пробные частицы: примерка не должна зависеть от удачи.
const dice = luck('fit'), PROBES = Array.from({ length: 240 }, () => [dice.four(), dice.four()]);
const TALL = 1.35, WIDE = 0.62;

// Примеряет фигуру к вертикальному экрану в трёх мигах; пишет размер в числа 56…58 и центр в 60…62. false: фигура выродилась.
export function fitted(p, aim, fill) {
    const all = [0, 1.7, 4.1].flatMap(t => PROBES.map(([u, v]) => aim(p, u, v, t)));
    if (!all.every(q => q.every(Number.isFinite))) return false;
    const edges = [0, 1, 2].map(n => {
        const line = all.map(q => q[n]).sort((a, b) => a - b), at = part => line[Math.floor(part * (line.length - 1))];
        return { low: at(0.04), high: at(0.96), inner: at(0.75) - at(0.25) };
    });
    const [x, y, z] = edges.map(e => Math.max(e.high - e.low, 1e-4) / 2);
    if (edges[0].inner < x * 0.12 || edges[1].inner < y * 0.12) return false;
    // Пропорции гнутся не больше чем вдвое, иначе живое станет плоским.
    const along = TALL * fill / x, across = Math.min(Math.max(WIDE * fill / y, along / 2), along * 2), deep = Math.min(0.6 / z, Math.max(along, across));
    [along, across, deep].forEach((s, n) => { p[56 + n] = s; p[60 + n] = (edges[n].low + edges[n].high) / 2; });
    return true;
}
