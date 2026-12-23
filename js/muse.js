// Сочиняет сцены нового эффекта: 64 числа, взятых из случайного кода, и нрав сцены.
import { luck, newCode } from './random.js';
import { temper } from './scene.js';

const TRIES = 200, CHOICE = 7, MEMORY = 40;

// Насколько тело не похоже на прежнее: рисунком, породой и строением.
const gap = (a, b) => a.cells.reduce((sum, c, n) => sum + Math.abs(c - b.cells[n]), 0) / 2 + 0.35 * (a.kind !== b.kind) + 0.15 * (a.plan !== b.plan);

export class Muse {
    count = 0;
    past = [];
    ready = [];

    // grow(dice) отдаёт 64 числа или null, если сцена вышла пустой. pace: во сколько раз дольше живут сцены, tone: поправки к нраву.
    // look: отпечаток сцены, если надо отбирать непохожие.
    constructor({ grow, pace = 1, tone, look }) { Object.assign(this, { grow, pace, tone, look }); }

    prepare() {
        if (!this.look || this.ready.length >= CHOICE) return;
        const scene = this.build(newCode());
        if (scene) this.ready.push({ ...scene, look: this.look(scene.p) });
    }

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
        if (this.look) return this.choose();
        for (let n = 0; n < TRIES; n++) {
            const scene = this.build(newCode());
            if (scene) { this.count++; return scene; }
        }
        throw new Error('ни одна сцена не выросла');
    }

    // Из готовых берёт ту, что дальше всех от последних; две одной породы подряд почти невозможны.
    choose() {
        while (this.ready.length < 3) this.prepare();
        const last = this.past.at(-1), score = s => Math.min(2, ...this.past.map(old => gap(s.look, old))) - 0.5 * (s.look.kind === last?.kind);
        const best = this.ready.reduce((a, b) => score(b) > score(a) ? b : a);
        this.ready = [];
        this.past = [...this.past, best.look].slice(-MEMORY);
        this.count++;
        return best;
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
