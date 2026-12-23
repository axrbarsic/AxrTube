import { Director } from './director.js';
import { Glide } from './glide.js';
import { between, chance } from './random.js';

// Дыхание: короткий вдох, резкий всплеск частиц и сборка. Чаще всего из всплеска собирается уже другое тело.
// Когда вдохнёт, насколько сильно и сменится ли, решает случай.
export class Breath extends Director {
    constructor(scenes, held) {
        super(scenes, held);
        Object.assign(this, { puff: new Glide(0, 0.4), stage: 'rest', left: between(0.8, 1.6), power: 1, isChanging: false, melt: 0.6, same: 0 });
        for (const glide of Object.values(this.soft)) glide.settle = 0.5;
    }

    // Вместо ровного пути между сценами — покой, вдох, всплеск.
    march(step, time) {
        this.left -= time;
        if (this.left <= 0) this.turnOver();
        const goal = { rest: 0, inhale: -1, burst: this.power }[this.stage];
        this.puff.settle = { rest: 0.26, inhale: 0.16, burst: 0.075 }[this.stage];
        this.puff.to(goal, step);
        if (!this.isChanging) return;
        this.phase = Math.min(this.phase + time / this.melt, 1);
        if (this.phase < 1) return;
        [this.phase, this.isChanging, this.line] = [0, false, [this.line[1], this.line[2], this.fresh()]];
    }

    turnOver() {
        if (this.stage === 'rest') [this.stage, this.left] = ['inhale', between(0.12, 0.3)];
        else if (this.stage === 'inhale') {
            const isNext = !this.isChanging && !this.held && (this.same > 1 || chance(0.75));
            [this.stage, this.left, this.power] = ['burst', 0.11, isNext ? between(0.8, 1.4) : between(0.25, 0.7)];
            this.same = isNext ? 0 : this.same + 1;
            if (isNext) [this.isChanging, this.melt] = [true, between(0.3, 0.6)];
        } else [this.stage, this.left] = ['rest', Math.exp(between(-0.5, 0.6))];
    }

    // Касание: всплеск и новое тело сейчас же.
    strike() {
        if (this.stage !== 'rest') return;
        [this.stage, this.left, this.same] = ['inhale', 0.08, 2];
    }

    get now() { return this.line[this.phase < 0.4 ? 1 : 2]; }

    // Во время всплеска тело ещё и бьётся быстрее.
    get rush() { return 1 + 3.5 * Math.max(this.puff.value, 0); }

    get state() { return { ...super.state, puff: this.puff.value }; }
}
