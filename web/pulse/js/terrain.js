// Местность под существами и полёт над ней: то же ущелье, что в «Волнах 3D» приложения, но дорога каждый раз новая.
import { Glide } from './glide.js';
import { between, word } from './random.js';
import { PARTS, WORDS } from './figures/kit.js';

const MARKS = 200, MARK_STEP = 0.25, MARK_START = -8, LAP = 32;
// Где что лежит в буфере; те же числа в gpu/kinds/terrain.js. За дорогой идут детали двух фигур, нынешней и следующей, и числа превращения.
const PATH = 16, FIGURES = PATH + MARKS * 2, DANCE = FIGURES + 2 * PARTS * WORDS, SIZE = DANCE + 20;
const ease = (step, settle) => 1 - Math.exp(-step / settle);

// Плавная кривая через случайные отметки. Впереди они ещё не придуманы, позади забыты: дорога не повторяется.
class Wander {
    marks = new Map();

    constructor(gap, wide) { Object.assign(this, { gap, wide }); }

    mark(n) {
        if (!this.marks.has(n)) this.marks.set(n, between(-this.wide, this.wide));
        return this.marks.get(n);
    }

    at(z) {
        const n = Math.floor(z / this.gap), t = z / this.gap - n, [a, b, c, d] = [-1, 0, 1, 2].map(k => this.mark(n + k));
        return ((1 - t) ** 3 * a + (3 * t ** 3 - 6 * t * t + 4) * b + (-3 * t ** 3 + 3 * t * t + 3 * t + 1) * c + t ** 3 * d) / 6;
    }

    forget(z) { for (const n of this.marks.keys()) if (n * this.gap < z) this.marks.delete(n); }
}

export class Terrain {
    center = new Wander(11, 9);
    floor = new Wander(6.5, 2.4);
    feed = new Float32Array(SIZE);

    constructor() {
        Object.assign(this, { z: 0, x: this.center.at(0), y: this.floor.at(0) + 2, yaw: 0, pitch: -0.1, roll: 0, speed: 5, drift: 0, climb: 0,
            seed: word() >>> 12, clock: 0, clear: 1.9, pace: new Glide(5.5, 4), paceGoal: 5.5, untilPace: 3 });
    }

    // Земля стоит на месте, движется только летящий: ни ритм, ни всплески холмов не трогают.
    advance(step) {
        if (step <= 0) return;
        this.clock += step;
        this.fly(step);
        const { feed } = this;
        const lap = Math.floor(this.z / LAP) * LAP;
        feed.set([this.x, this.y, this.z - lap, lap, this.yaw, this.pitch, this.roll, this.clock, 0, this.seed]);
        for (let n = 0; n < MARKS; n++) {
            const at = this.z + MARK_START + n * MARK_STEP;
            feed[PATH + n * 2] = this.center.at(at);
            feed[PATH + n * 2 + 1] = this.floor.at(at);
        }
        this.center.forget(this.z - 24);
        this.floor.forget(this.z - 24);
    }

    // Детали уходят видеокарте, только когда фигура сменилась.
    carry(figures) {
        const fresh = figures.filter((parts, n) => this.held?.[n] !== parts && (this.feed.set(parts, FIGURES + n * PARTS * WORDS), true));
        this.held = figures;
        return fresh.length > 0;
    }

    dance(numbers) { this.feed.set(numbers, DANCE); }

    // Пружины вместо жёсткого следования: у полёта есть вес, в поворот он кренится. Смотрит вперёд на то, что пролетит за полсекунды.
    fly(step) {
        if ((this.untilPace -= step) <= 0) [this.untilPace, this.paceGoal] = [between(4, 9), between(4.6, 7.4)];
        const { center, floor } = this, pace = this.pace.to(this.paceGoal, step) - 0.5 * this.climb;
        this.speed += (pace - this.speed) * ease(step, 1.2);
        this.z += this.speed * step;
        const soon = this.speed * 0.55;
        this.drift += ((center.at(this.z + soon) - this.x) * 12 - this.drift * 6.9) * step;
        this.x += this.drift * step;
        const hill = Math.max(...[0.1, 0.4, 0.7, 1].map(part => floor.at(this.z + soon * part)));
        this.climb += ((hill + this.clear - this.y) * 14 - this.climb * 7.4) * step;
        this.y = Math.max(this.y + this.climb * step, floor.at(this.z) + 0.8);
        const turn = this.yaw, ahead = 4.4;
        this.yaw += (Math.atan2(center.at(this.z + ahead) - this.x, ahead) - this.yaw) * ease(step, 0.28);
        const look = Math.atan2(floor.at(this.z + ahead) + this.clear - this.y, ahead) * 0.6 - 0.10;
        this.pitch += (Math.min(Math.max(look, -0.36), 0.12) - this.pitch) * ease(step, 0.35);
        this.roll += (Math.min(Math.max((this.yaw - turn) / step * 0.75, -0.6), 0.6) - this.roll) * ease(step, 0.4);
    }
}
