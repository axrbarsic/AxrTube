// Перерождение формулы: между сценами плавно меняются сами числа, поэтому на экране в каждый миг целая фигура, а не облако точек на полпути.
import { Glide } from './glide.js';
import { edges, place } from './kinds/fit.js';

export class Live {
    // kind: { aim, turns } — формула и номера чисел, которые задают скорость вращения.
    constructor(kind) { Object.assign(this, { kind, angles: kind.turns.map(() => 0), clock: null, fit: null }); }

    // Отдаёт 64 числа для видеокарты. Кривая по трём сценам нигде не останавливается и не ломается на стыках.
    step(line, phase, clock, dt) {
        const [a, b, c] = line.map(s => s.p), first = (1 - phase) ** 2 / 2, last = phase ** 2 / 2, p = b.map((x, n) => a[n] * first + x * (1 - first - last) + c[n] * last);
        const passed = clock - (this.clock ?? clock);
        this.clock = clock;
        // Углы копятся: если умножать время на меняющуюся скорость, фигура бешено закрутится.
        this.kind.turns.forEach((at, n) => { p[at] = this.angles[n] += p[at] * passed; });
        const fresh = place(edges((u, v) => this.kind.aim(p, u, v, phase < 0.5 ? b : c)), p[48], this.kind.least);
        // Размер меняется в разах, поэтому скользит его логарифм.
        this.fit ??= fresh.map((x, n) => new Glide(n < 3 ? Math.log(x) : x, 0.45));
        this.fit.forEach((glide, n) => { p[n < 3 ? 56 + n : 57 + n] = n < 3 ? Math.exp(glide.to(Math.log(fresh[n]), dt)) : glide.to(fresh[n], dt); });
        return p;
    }
}
