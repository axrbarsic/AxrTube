// Отпечаток фигуры и расстояние между отпечатками: насколько две фигуры различаются на глаз, а не по числам.
import { luck } from '../random.js';

const dice = luck('mark'), PAIRS = Array.from({ length: 500 }, () => [dice.next(), dice.next()]);
const ROWS = 12, RINGS = 5, SPANS = 14, SECTORS = 8;

// points: место и доля поверхности. Четыре взгляда: силуэт (высота и удаление от оси), расстояния между парами точек, вид сверху по кругу и состав деталей.
export function mark(points, parts) {
    const body = new Array(ROWS * RINGS).fill(0), spans = new Array(SPANS).fill(0), top = new Array(SECTORS).fill(0), kinds = new Array(6).fill(0);
    const cap = (x, n) => Math.min(Math.max(Math.floor(x * n), 0), n - 1);
    for (const [x, y, z, share] of points) {
        const r = Math.hypot(x, z), row = (y / 2.6 + 0.5) * ROWS - 0.5, low = Math.floor(row), ring = cap(r / 1.13, RINGS);
        // Доля делится между соседними рядами, чтобы малый сдвиг не казался другой фигурой.
        for (const [at, part] of [[low, low + 1 - row], [low + 1, row - low]]) body[Math.min(Math.max(at, 0), ROWS - 1) * RINGS + ring] += share * part;
        top[cap(Math.atan2(z, x) / 6.2832 + 0.5, SECTORS)] += share * r;
    }
    for (const [a, b] of PAIRS) { const p = points[Math.floor(a * points.length)], q = points[Math.floor(b * points.length)]; spans[cap(Math.hypot(p[0] - q[0], p[1] - q[1], p[2] - q[2]) / 2.8, SPANS)] += 1 / PAIRS.length; }
    for (const { share, words } of parts) kinds[words[3]] += share;
    // Фигура вращается, поэтому вид сверху важен без направления: остаётся только неравномерность.
    top.sort((a, b) => b - a);
    return { all: [...body, ...spans, ...top, ...kinds].map(x => Math.round(x * 1000) / 1000), kind: 0 };
}

const ENDS = [[0, ROWS * RINGS, 0.5], [ROWS * RINGS, ROWS * RINGS + SPANS, 0.6], [ROWS * RINGS + SPANS, ROWS * RINGS + SPANS + SECTORS, 0.5], [ROWS * RINGS + SPANS + SECTORS, ROWS * RINGS + SPANS + SECTORS + 6, 0.35]];
export const gap = (a, b) => ENDS.reduce((sum, [from, to, weight]) => { let part = 0; for (let n = from; n < to; n++) part += Math.abs(a.all[n] - b.all[n]); return sum + part * weight; }, 0);
