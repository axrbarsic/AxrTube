import { Director } from './director.js';
import { Terrain } from './terrain.js';
import { between } from './random.js';
import { Herald } from './herald.js';
import { Dance } from './dance.js';
import { columns, around } from './quat.js';

// «Полёт»: фигура летит впереди над планетой, камера гонится за ней. Фигура недолго красуется и долго, на виду, перетекает в другую.
export class Aloft extends Director {
    land = new Terrain();
    herald = new Herald();
    sinceBang = 10;
    bang = 0;
    angle = 0;
    spin = 0.4;
    left = between(1.2, 2);
    isChanging = false;
    melt = 4;

    constructor(scenes, held, jobs = []) {
        super(scenes, held);
        this.dance = new Dance(jobs);
    }

    advance(step, rhythm, speed) {
        super.advance(step, rhythm, speed);
        this.sinceBang += step;
        this.land.advance(step * speed);
        if (this.land.carry([this.line[1].p.parts, this.line[2].p.parts]) && !this.isChanging) this.dance.again();
        const [low, high, spin] = this.now.p.slice(32, 35);
        this.spin += (spin * 1.4 - this.spin) * (1 - Math.exp(-step / 1.2));
        this.angle += this.spin * step * speed;
        if (step > 0) this.herald.advance(step * speed, this.land, low, high);
        // Кольцо света разбегается по волнам под фигурой, когда она трогается.
        this.land.feed.set([this.sinceBang, this.bang, ...this.herald.nest, this.land.speed], 10);
        this.land.dance(this.dance.numbers);
    }

    march(step, time) {
        this.left -= time;
        if (!this.isChanging) {
            if (this.left > 0 || this.held || !this.dance.isReady) return;
            Object.assign(this, { isChanging: true, melt: between(4, 6.2), sinceBang: 0, bang: between(0.3, 0.7) });
        }
        this.phase += time / this.melt;
        if (this.phase < 1) return;
        Object.assign(this, { phase: 0, isChanging: false, left: Math.exp(between(0.1, 1.1)), line: [this.line[1], this.line[2], this.fresh()] });
        this.dance.next();
    }

    // Касание: превращение начинается сейчас же.
    strike() { this.left = 0; }

    get now() { return this.line[this.phase < 0.5 ? 1 : 2]; }
    // Каждый кадр забирает свою часть работы по подбору пар.
    get state() { return { ...super.state, turn: columns(this.herald.face(around(this.angle, [1, 0, 0]))), feed: this.land.feed, extra: this.isChanging ? [] : this.dance.work() }; }
}
