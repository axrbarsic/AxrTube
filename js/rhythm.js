// Внутренний ритм вместо звука: удары через случайные промежутки, нарастания и затишья. Отдаёт то же, что в приложении даёт звук.
export const BANDS = 24;
const ease = (step, settle) => 1 - Math.exp(-step / settle), between = (low, high) => low + Math.random() * (high - low);

export class Rhythm {
    constructor() {
        this.whim();
        Object.assign(this, { level: 0, energy: 0, flash: 0, hit: 0, usual: 0, beat: 0, untilBeat: 0, mood: 0.5, goal: 0.5 });
        this.bands = new Float32Array(BANDS);
        this.peaks = [];
    }

    // Меняется и сам нрав ритма: то дробь, то редкие тяжёлые удары, то почти тишина.
    whim() {
        Object.assign(this, { untilMood: Math.exp(between(-0.7, 1.7)), goal: between(0.05, 1), gap: Math.exp(between(-2.2, -0.2)), fade: between(0.06, 0.45) });
    }

    // power: ползунок «Размах».
    advance(step, power) {
        if ((this.untilMood -= step) <= 0) this.whim();
        this.mood += (this.goal - this.mood) * ease(step, 0.8);
        if ((this.untilBeat -= step) <= 0) {
            this.untilBeat = this.gap * Math.exp(between(-1.1, 1.1));
            this.beat = this.mood * between(0.35, 1.1);
            this.peaks = Array.from({ length: 4 }, () => ({ at: between(0, BANDS), wide: between(1, 5), high: between(0.4, 1.1) }));
        }
        this.beat *= Math.exp(-step / this.fade);
        const loud = Math.min((0.25 * this.mood + this.beat) * power, 1);
        this.level += (loud - this.level) * ease(step, loud > this.level ? 0.035 : 0.13);
        this.usual += (this.level - this.usual) * ease(step, 0.35);
        this.hit = Math.min(Math.max(this.level - this.usual - 0.04, 0) * 2.2, 1);
        this.energy += (this.level - this.energy) * ease(step, this.level > this.energy ? 0.5 : 1.4);
        this.flash += (this.hit - this.flash) * ease(step, this.hit > this.flash ? 0.03 : 0.3);
        for (let n = 0; n < BANDS; n++) {
            const goal = this.level * this.peaks.reduce((top, p) => Math.max(top, p.high * Math.exp(-(((n - p.at) / p.wide) ** 2))), 0);
            this.bands[n] += (goal - this.bands[n]) * ease(step, goal > this.bands[n] ? 0.04 : 0.18);
        }
    }
}
