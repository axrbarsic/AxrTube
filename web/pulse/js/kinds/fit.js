import { luck } from '../random.js';

// Одни и те же пробные частицы: примерка не должна зависеть от удачи.
const dice = luck('fit'), PROBES = Array.from({ length: 160 }, () => [dice.four(), dice.four()]);
const TALL = 1.35, WIDE = 0.62;

// Края фигуры по каждой оси без редких выбросов.
export function edges(aim) {
    const all = PROBES.map(([u, v]) => aim(u, v));
    return [0, 1, 2].map(n => {
        const line = Float64Array.from(all, q => q[n]).sort(), at = part => line[Math.floor(part * (line.length - 1))];
        return { low: at(0.04), high: at(0.96), inner: at(0.75) - at(0.25) };
    });
}

// Размер по трём осям и середина для вертикального экрана. Пропорции гнутся не больше чем вдвое, иначе живое станет плоским.
// least: меньше этого фигуру не растягивает, иначе сжавшаяся улетела бы с экрана.
export function place(sides, fill, least) {
    const [x, y, z] = sides.map(e => Math.max(e.high - e.low, least) / 2);
    const long = TALL * fill / x, across = Math.min(Math.max(WIDE * fill / y, long / 2), long * 2);
    return [long, across, Math.min(0.6 / z, Math.max(long, across)), ...sides.map(e => (e.low + e.high) / 2)];
}

// Годится ли фигура: не выродилась ли она в точку или черту в трёх мигах.
export function isWhole(p, { aim, turns, least }) {
    return [0, 1.7, 4.1].every(t => {
        const then = p.map((x, n) => turns.includes(n) ? x * t : x);
        return edges((u, v) => aim(then, u, v, p)).slice(0, 2).every(e => Number.isFinite(e.high - e.low) && e.inner > (e.high - e.low) * 0.06 && e.high - e.low > least);
    });
}
