// Местность под существами и полёт над ней: то же ущелье, что в «Волнах 3D» приложения, но дорога каждый раз новая.
import { BANDS } from './rhythm.js';
import { Glide } from './glide.js';
import { between, word } from './random.js';

const MARKS = 200, MARK_STEP = 0.25, MARK_START = -8, SLOTS = 40, SLOT_STEP = 1 / 24, LAP = 32;
// Где что лежит в буфере; те же числа в gpu/kinds/terrain.js.
const PATH = 16, HISTORY = PATH + MARKS * 2, SIZE = HISTORY + SLOTS * BANDS;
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
    center = new Wander(4.5, 4.2);
    floor = new Wander(2.6, 1.7);
    feed = new Float32Array(SIZE);

    constructor() {
        Object.assign(this, { z: 0, x: this.center.at(0), y: this.floor.at(0) + 2, yaw: 0, pitch: -0.1, roll: 0, speed: 2, drift: 0, climb: 0,
            seed: word() >>> 12, sinceSlot: 0, clear: 2.1, rise: new Glide(0.8, 2.2), riseGoal: 1, untilRise: 1 });
    }

    // puff: всплеск существа; он толкает волны, и гребень уходит к горизонту.
    advance(step, rhythm, puff) {
        if (step <= 0) return;
        this.fly(step, rhythm);
        // Поле то вздымается, то почти ложится.
        if ((this.untilRise -= step) <= 0) [this.untilRise, this.riseGoal] = [between(1.5, 5), between(0.15, 1.5)];
        this.rise.to(this.riseGoal, step);
        const { feed } = this, live = feed.subarray(HISTORY, HISTORY + BANDS);
        for (let n = 0; n < BANDS; n++) {
            const goal = Math.min(rhythm.bands[n] * 0.9 + Math.max(puff, 0) * 0.5, 1.2);
            live[n] += (goal - live[n]) * ease(step, goal > live[n] ? 0.06 : 0.2);
        }
        for (this.sinceSlot += step; this.sinceSlot >= SLOT_STEP; this.sinceSlot -= SLOT_STEP) feed.copyWithin(HISTORY + BANDS, HISTORY, SIZE - BANDS);
        const lap = Math.floor(this.z / LAP) * LAP;
        feed.set([this.x, this.y, this.z - lap, lap, this.yaw, this.pitch, this.roll, this.sinceSlot / SLOT_STEP, this.rise.value, this.seed]);
        for (let n = 0; n < MARKS; n++) {
            const at = this.z + MARK_START + n * MARK_STEP;
            feed[PATH + n * 2] = this.center.at(at);
            feed[PATH + n * 2 + 1] = this.floor.at(at);
        }
        this.center.forget(this.z - 24);
        this.floor.forget(this.z - 24);
    }

    // Пружины вместо жёсткого следования: у полёта есть вес, в поворот он кренится.
    fly(step, { energy, flash }) {
        const { center, floor } = this, pace = Math.max(1.7 + 2.2 * energy + 0.8 * flash - 1.2 * this.climb / this.speed, 1.1);
        this.speed += (pace - this.speed) * ease(step, 0.6);
        this.z += this.speed * step;
        this.drift += ((center.at(this.z + 0.5) - this.x) * 8 - this.drift * 5.6) * step;
        this.x += this.drift * step;
        const hill = Math.max(...[0.2, 0.9, 1.6, 2.4].map(a => floor.at(this.z + a)));
        this.climb += ((hill + this.clear - this.y) * 14 - this.climb * 7.4) * step;
        this.y = Math.max(this.y + this.climb * step, floor.at(this.z) + 0.8);
        const turn = this.yaw, ahead = 3.6;
        this.yaw += (Math.atan2(center.at(this.z + ahead) - this.x, ahead) * 0.8 - this.yaw) * ease(step, 0.35);
        const look = Math.atan2(floor.at(this.z + ahead) + this.clear * 0.6 - this.y, ahead) * 0.6 - 0.03;
        this.pitch += (Math.min(Math.max(look, -0.3), 0.16) - this.pitch) * ease(step, 0.35);
        this.roll += (Math.min(Math.max((this.yaw - turn) / step * 0.7, -0.4), 0.4) - this.roll) * ease(step, 0.4);
    }
}
