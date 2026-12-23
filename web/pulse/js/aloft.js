import { Breath } from './breath.js';
import { Terrain } from './terrain.js';

// «Полёт»: существа дышат, как обычно, а под ними несётся поле волн.
export class Aloft extends Breath {
    land = new Terrain();
    sinceBang = 10;
    bang = 0;

    advance(step, rhythm, speed) {
        super.advance(step, rhythm, speed);
        this.sinceBang += step;
        this.land.advance(step * speed, rhythm, this.puff.value);
        // Кольцо от всплеска разбегается по волнам под существом.
        this.land.feed.set([this.sinceBang, this.bang], 10);
    }

    turnOver() {
        super.turnOver();
        if (this.stage === 'burst') [this.sinceBang, this.bang] = [0, this.power];
    }

    get state() { return { ...super.state, feed: this.land.feed }; }
}
