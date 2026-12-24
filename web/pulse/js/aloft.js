import { Breath } from './breath.js';
import { Terrain } from './terrain.js';
import { between } from './random.js';
import { Herald } from './herald.js';
import { columns, around } from './quat.js';

// «Полёт»: фигура дышит, как «Существа», но летит впереди над планетой, а камера гонится за ним.
export class Aloft extends Breath {
    land = new Terrain();
    herald = new Herald();
    sinceBang = 10;
    bang = 0;
    angle = 0;
    spin = 0.4;

    advance(step, rhythm, speed) {
        super.advance(step, rhythm, speed);
        this.sinceBang += step;
        this.land.advance(step * speed);
        this.land.carry([this.line[1].p.parts, this.line[2].p.parts]);
        const [low, high, spin] = this.now.p.slice(32, 35);
        this.spin += (spin - this.spin) * (1 - Math.exp(-step / 0.8));
        this.angle += this.spin * step * speed;
        if (step > 0) this.herald.advance(step * speed, this.land, low, high);
        // Кольцо от всплеска разбегается по волнам под существом.
        this.land.feed.set([this.sinceBang, this.bang, ...this.herald.nest, this.land.speed], 10);
    }

    turnOver() {
        super.turnOver();
        // Сложную фигуру надо успеть рассмотреть, а превращение увидеть.
        if (this.stage === 'rest') this.left *= 1.6;
        if (this.isChanging && this.phase === 0) this.melt = between(0.7, 1.3);
        if (this.stage === 'burst') [this.sinceBang, this.bang] = [0, this.power];
    }

    get state() { return { ...super.state, turn: columns(this.herald.face(around(this.angle, [1, 0, 0]))), feed: this.land.feed }; }
}
