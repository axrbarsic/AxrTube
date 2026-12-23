// Сочиняет сцены нового эффекта: 64 числа, взятых из случайного кода, и нрав сцены.
import { luck, newCode } from './random.js';
import { temper } from './scene.js';

const TRIES = 200;

export class Muse {
    count = 0;

    // grow(dice) отдаёт 64 числа или null, если сцена вышла пустой. pace: во сколько раз дольше живут сцены, tone: поправки к нраву.
    constructor({ grow, pace = 1, tone }) { Object.assign(this, { grow, pace, tone }); }

    prepare() {}

    build = code => {
        const [seed, ...changes] = code.split('.'), dice = luck(seed), p = this.grow(dice);
        if (!p) return null;
        const scene = { code: seed, p, ...this.temper(dice) };
        return changes.reduce((now, change) => now && this.change(now, change), scene);
    };

    temper(dice) {
        const it = temper(dice);
        it.length *= this.pace;
        return { ...it, ...this.tone?.(it, dice) };
    }

    take() {
        for (let n = 0; n < TRIES; n++) {
            const scene = this.build(newCode());
            if (scene) { this.count++; return scene; }
        }
        throw new Error('ни одна сцена не выросла');
    }

    // Мутация: часть чисел приходит от совсем другой сцены.
    change(old, code) {
        const dice = luck(code), other = this.grow(dice);
        if (!other) return null;
        const part = dice.between(0.1, 0.5), p = this.isWhole ? other : old.p.map((x, n) => n < 56 && dice.chance(part) ? other[n] : x);
        const { length, ...fresh } = this.temper(dice);
        return { ...old, ...fresh, p, code: `${old.code}.${code}` };
    }

    mutate(old) {
        const scene = this.change(old, newCode());
        if (scene) this.count++;
        return scene;
    }
}
