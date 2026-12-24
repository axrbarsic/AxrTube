// Конструктор: из каких деталей собирают фигуру. Ось Y смотрит вверх, X вперёд. Смысл чисел — в gpu/kinds/figure.js.
import { warp } from './warp.js';
import { mark } from './mark.js';

export const PARTS = 64, WORDS = 24;
const { PI, cos, sin, hypot, sqrt, abs, max, min } = Math;
export const add = (a, b, k = 1) => a.map((x, n) => x + b[n] * k);
export const along = v => { const n = hypot(...v) || 1; return v.map(x => x / n); };
// Поворот, который направит ось Y вдоль way.
export const toward = way => {
    const [x, y, z] = along(way);
    return y < -0.9999 ? [1, 0, 0, 0] : along([z, 0, -x, 1 + y]);
};
const rotate = ([x, y, z, w], v) => {
    const t = [2 * (y * v[2] - z * v[1]), 2 * (z * v[0] - x * v[2]), 2 * (x * v[1] - y * v[0])];
    return [v[0] + w * t[0] + y * t[2] - z * t[1], v[1] + w * t[1] + z * t[0] - x * t[2], v[2] + w * t[2] + x * t[1] - y * t[0]];
};

const shape = (a, m, n1, n2, n3) => min((abs(cos(m * a / 4)) ** n2 + abs(sin(m * a / 4)) ** n3 + 1e-6) ** (-1 / n1), 6);
// Меняет размеры детали; места переставляет тот, кто зовёт. Какие числа — размеры, зависит от вида детали.
const SIZES = [[8, 9, 10, 13], [8, 10], [8, 9], [7, 11, 13, 14], [8, 9], [8, 9, 10]];
const measure = (w, k) => { for (const i of SIZES[w[3]]) w[i] *= k; };

export class Kit {
    list = [];

    push(area, probes, words, { copies = 1, mirror = 0, spin = 0, rough = 0, rows = 0, cols = 0, shine = 0 }) {
        if (this.list.length >= PARTS) return;
        this.list.push({ area: max(area, 0) * copies * (mirror ? 2 : 1), probes, words: [...words, copies, mirror, spin, rough, rows, cols, shine, 0] });
    }

    // Точёная деталь: столб, конус, призма, плита. sides 0 — круглая; bulge выгибает бок; merlons — зубцы по верхнему краю.
    lathe(at, r0, r1, high, o = {}) {
        const { way = [0, 1, 0], turn = toward(way), flat = 1, sides = 0, bulge = 0, twist = 0, merlons = 0 } = o, r = max(r0, r1);
        const probes = [0, 1].flatMap(h => [[1, 0], [-1, 0], [0, 1], [0, -1]].map(([x, z]) => add(at, rotate(turn, [x * r, h * high, z * r * flat]))));
        this.push(PI * (r0 + r1 + abs(bulge)) * hypot(high, r0 - r1) * (0.5 + flat / 2) + PI * (r0 * r0 + r1 * r1) * flat, probes, [...at, 0, ...turn, r0, r1, high, flat, sides, bulge, twist, merlons], o);
    }

    box(at, wide, high, deep, o = {}) { this.lathe(at, wide * 0.7071, wide * 0.7071 * (o.taper ?? 1), high, { rows: 2, cols: 4, ...o, sides: 4, flat: deep / wide }); }

    // Шар или купол. from: с какой высоты начинается, −1 — целый шар, 0 — половина.
    ball(at, r, high, o = {}) {
        const { way = [0, 1, 0], turn = toward(way), flat = 1, sides = 0, twist = 0, from = -1, lobes = 0 } = o;
        const probes = [[r, 0, 0], [-r, 0, 0], [0, high, 0], [0, high * from, 0], [0, 0, r * flat], [0, 0, -r * flat]].map(v => add(at, rotate(turn, v)));
        this.push(2 * PI * r * (high + r) / 2 * (1 - from), probes, [...at, 1, ...turn, r, from, high, flat, sides, 0, twist, lobes], o);
    }

    // Кольцо или дуга; teeth — зубья шестерни.
    ring(at, r, thin, o = {}) {
        const { way = [0, 1, 0], turn = toward(way), arc = 1, flat = 1, sides = 0, twist = 0, teeth = 0 } = o, R = r + thin;
        const probes = [[R, 0, 0], [-R, 0, 0], [0, 0, R], [0, 0, -R]].map(v => add(at, rotate(turn, v)));
        this.push(4 * PI * PI * r * thin * arc * (0.5 + flat / 2), probes, [...at, 2, ...turn, r, thin, arc, flat, sides, 0, twist, teeth], o);
    }

    // Изогнутая трубка от a к b через bend; при малом flat — лист, крыло, лепесток.
    tube(a, bend, b, r0, r1, o = {}) {
        const { flat = 1, bulge = 0, sway = 0, roll = 0 } = o, middle = a.map((x, n) => (x + 2 * bend[n] + b[n]) / 4), r = max(r0, r1) + bulge;
        const probes = [a, middle, b].flatMap(p => [add(p, [r, r * flat, r], 0.7), add(p, [r, r * flat, r], -0.7)]);
        this.push(PI * (r0 + r1 + bulge * 1.3) * (1 + flat) / 2 * (hypot(...add(a, middle, -1)) + hypot(...add(middle, b, -1))), probes, [...a, 3, ...bend, r0, ...b, r1, flat, bulge, sway, roll], o);
    }

    // Тело по суперформуле: m и m2 — симметрия вокруг и вдоль, n1–n3 — от округлого до колючего.
    form(at, r, high, o = {}) {
        const { way = [0, 1, 0], turn = toward(way), flat = 1, m = 4, m2 = 4, n1 = 1, n2 = 1, n3 = 1 } = o, big = m => max(...Array.from({ length: 48 }, (_, k) => shape(k / 48 * PI, m, n1, n2, n3)));
        const probes = [[r, 0, 0], [-r, 0, 0], [0, high, 0], [0, -high, 0], [0, 0, r * flat], [0, 0, -r * flat]].map(v => add(at, rotate(turn, v)));
        this.push(2.2 * PI * r * (high + r), probes, [...at, 4, ...turn, r / big(m) / big(m2), high / big(m2), 0, flat, m, n1, n2, n3], { ...o, rough: m2 });
    }

    // Торический узел: p оборотов вокруг оси, q вокруг самого кольца.
    knot(at, r, wrap, thin, o = {}) {
        const { way = [0, 1, 0], turn = toward(way), flat = 1, p = 2, q = 3, wave = 0, beads = 0 } = o, all = Array.from({ length: 12 }, (_, k) => {
            const a = k / 12 * 2 * PI, R = r + wrap * cos(q * a);
            return add(at, rotate(turn, [R * cos(p * a), wrap * sin(q * a), R * sin(p * a)]));
        });
        this.push(4 * PI * PI * thin * hypot(p * r, q * wrap) * (0.5 + flat / 2), all, [...at, 5, ...turn, r, wrap, thin, flat, p, q, wave, beads], o);
    }

    // Самые крупные детали, не больше count.
    trim(count) { this.list = this.list.sort((a, b) => b.area - a.area).slice(0, count); return this; }

    get sides() { const all = this.list.flatMap(it => it.probes); return { low: min(...all.map(p => p[1])), high: max(...all.map(p => p[1])), wide: max(...all.map(p => hypot(p[0], p[2]))) }; }

    // Прививает другую фигуру: на ось (isOver переворачивает её вниз) или венцом из copies штук на удалении far.
    graft(other, size, y, { isOver = false, far = 0, copies = 1 } = {}) {
        const { low, high, wide } = other.sides, k = size / max(wide, (high - low) / 2), put = ([a, b, c]) => isOver ? [a * k, y - (b - low) * k, -c * k] : [a * k + far, y + (b - low) * k, c * k];
        for (const { area, probes, words } of other.list) {
            if (this.list.length >= PARTS) return;
            if (far && (words[16] > 1 || words[17] || words[18])) continue;
            const w = [...words];
            measure(w, k);
            [w[0], w[1], w[2]] = put(words.slice(0, 3));
            if (w[3] === 3) { [w[4], w[5], w[6]] = put(words.slice(4, 7)); [w[8], w[9], w[10]] = put(words.slice(8, 11)); }
            else if (isOver) [w[4], w[5], w[6], w[7]] = [words[7], -words[6], words[5], -words[4]];
            if (far) w[16] = copies;
            this.list.push({ area: area * k * k * (far ? copies : 1), probes: probes.map(put), words: w });
        }
    }

    // Все пробные точки с учётом повторов: по ним видно настоящий размер и сходство.
    cloud(list, put) {
        const out = [];
        for (const { probes, words, share } of list) {
            const spun = words[18] !== 0, turns = spun ? 6 : min(words[16], 7), whole = probes.length * turns;
            for (let k = 0; k < turns; k++) {
                const a = k / turns * 2 * PI, c = cos(a), s = sin(a);
                probes.forEach(([x, y, z], n) => { if (words[17] && n % 2) z = -z; out.push([...put([x * c - z * s, y, x * s + z * c]), share / whole]); });
            }
        }
        return out;
    }

    // Размер под экран, доля частиц каждой детали и порядок сверху вниз: превращение идёт по фигуре волной.
    pack(curve) {
        if (this.list.length < 2) return null;
        // Мелочам частиц чуть больше их доли: иначе шпили и зубцы теряются рядом со стенами.
        const total = this.list.reduce((sum, it) => sum + it.area ** 0.8, 0), all = this.list.map(it => ({ ...it, share: it.area ** 0.8 / total, y: it.probes.reduce((sum, p) => sum + p[1], 0) / it.probes.length })).sort((a, b) => b.y - a.y);
        const box = points => [0, 1, 2].map(n => { const line = points.map(p => p[n]); return [min(...line), max(...line)]; }), first = box(this.cloud(all, p => p));
        const turns = all.some(({ words }) => words[16] > 1 || words[18]), shift = first.map(([a, b], n) => turns && n !== 1 ? 0 : -(a + b) / 2);
        const span = points => { const wide = max(...points.map(p => hypot(p[0], p[2]))), high = max(...points.map(p => abs(p[1]))); return min(1.05 / wide, 1.15 / high); };
        const k = span(this.cloud(all, p => add(p, shift)));
        if (!Number.isFinite(k)) return null;
        const bent = this.cloud(all, p => warp(add(p, shift).map(x => x * k), curve)), middle = box(bent).map(([a, b]) => -(a + b) / 2), size = span(bent.map(p => add(p, middle)));
        if (!(size > 0.25 && size < 4)) return null;
        const out = new Float32Array(PARTS * WORDS);
        let sum = 0;
        for (let n = 0; n < PARTS; n++) {
            const w = [...(all[n] ?? all[0]).words];
            measure(w, k);
            for (const at of w[3] === 3 ? [0, 4, 8] : [0]) for (const i of [0, 1, 2]) w[at + i] = ((all[n] ?? all[0]).words[at + i] + shift[i]) * k;
            sum += all[n]?.share ?? 0;
            w[23] = n >= all.length - 1 ? 1 : sum;
            out.set(w, n * WORDS);
        }
        return { parts: out, curve: [...curve, size, ...middle], mark: mark(bent.map(([x, y, z, share]) => [(x + middle[0]) * size, (y + middle[1]) * size, (z + middle[2]) * size, share]), all),
            area: this.list.reduce((all, it) => all + it.area, 0) * k * k * size * size };
    }
}
