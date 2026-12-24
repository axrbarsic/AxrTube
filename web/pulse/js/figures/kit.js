// Конструктор: из каких деталей собирают фигуру. Ось Y смотрит вверх, X вперёд. Смысл чисел — в gpu/kinds/figure.js.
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

    // Размер под экран, доля частиц каждой детали и порядок сверху вниз: превращение идёт по фигуре волной.
    pack() {
        if (this.list.length < 3) return null;
        const all = this.list.flatMap(({ probes, words }) => probes.map(p => words[16] > 1 || words[18] ? [hypot(p[0], p[2]), p[1], 0, 1] : [p[0], p[1], p[2], 0]));
        const xs = all.flatMap(p => p[3] ? [p[0], -p[0]] : [p[0]]), low = min(...all.map(p => p[1])), high = max(...all.map(p => p[1])), shift = [-(max(...xs) + min(...xs)) / 2, -(low + high) / 2, 0];
        if (this.list.some(({ words }) => words[16] > 1 || words[18])) shift[0] = 0;
        const wide = max(...all.map(p => hypot(p[0] + shift[0], p[2]))), k = min(1.12 / wide, 1.3 / ((high - low) / 2)), out = new Float32Array(PARTS * WORDS);
        if (!Number.isFinite(k)) return null;
        const list = this.list.map(it => ({ ...it, y: it.probes.reduce((sum, p) => sum + p[1], 0) / it.probes.length })).sort((a, b) => b.y - a.y);
        // Мелочам частиц чуть больше их доли: иначе шпили и зубцы теряются рядом со стенами.
        const parts = list.map(it => it.area ** 0.8), whole = parts.reduce((a, b) => a + b, 0);
        let sum = 0;
        for (let n = 0; n < PARTS; n++) {
            const w = [...(list[n] ?? list[0]).words], scale = (...at) => at.forEach(i => { w[i] *= k; }), isTube = w[3] === 3;
            for (const i of [0, 1, 2]) w[i] = (w[i] + shift[i]) * k;
            if (isTube) { for (const i of [0, 1, 2]) { w[4 + i] = (w[4 + i] + shift[i]) * k; w[8 + i] = (w[8 + i] + shift[i]) * k; } scale(7, 11, 13, 14); }
            else if (w[3] === 0) scale(8, 9, 10, 13); else if (w[3] === 1) scale(8, 10); else scale(8, 9);
            sum += (parts[n] ?? 0) / whole;
            w[23] = n >= list.length - 1 ? 1 : sum;
            out.set(w, n * WORDS);
        }
        // Отпечаток: сколько поверхности на какой высоте и на каком удалении от оси.
        const cells = new Float32Array(78);
        list.forEach(({ probes }, n) => probes.forEach(p => {
            const row = min(12, max(0, Math.floor(((p[1] + shift[1]) * k / 2.7 + 0.5) * 13))), column = min(5, Math.floor(hypot(p[0] + shift[0], p[2]) * k / 1.13 * 6));
            cells[row * 6 + column] += parts[n] / whole / probes.length;
        }));
        return { parts: out, cells, area: list.reduce((all, it) => all + it.area, 0) * k * k };
    }
}
