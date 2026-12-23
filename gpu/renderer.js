// «Импульс»: сцена выращена из основы и цепочки преобразований.
import { genome } from './genome.js';
import { world, flight, dashes, camera, screen } from './pulse.js';
import { Stage, chance } from './stage.js';

const COUNT = 200_000, GENE = 96, WORLD = 480;
// Смещения в World, в четвёрках байт: цвета, повороты, полосы, сцены, остальное.
const AT = { turn: 20, was: 32, bands: 44, genes: 68, rest: 452 };

export class Renderer extends Stage {
    static open = shared => new Renderer(shared, COUNT, WORLD).build(genome + world + chance, { flight, dashes: camera + dashes, screen }, ['fly']);

    // state: всё, что меняется от кадра к кадру; имена те же, что в World.
    draw(state) {
        const { f, i } = this;
        state.turn.forEach((c, n) => f.set(c, AT.turn + n * 4));
        (this.turnWas ?? state.turn).forEach((c, n) => f.set(c, AT.was + n * 4));
        this.turnWas = state.turn;
        f.set(state.bands, AT.bands);
        [state.now.main, state.now.side, state.before.main, state.before.side].forEach((g, n) => {
            const at = AT.genes + n * GENE;
            f.set([...g.base, ...g.a, ...g.b, ...g.c, ...g.fit, g.stretch, g.axis, g.birth, g.steps.length], at);
            g.steps.forEach((o, k) => f.set([...o.head, ...o.a, ...o.b], at + 24 + k * 12));
        });
        this.paint(state.hue);
        const s = state;
        f.set([this.canvas.width, this.canvas.height, s.time, s.dt, s.age, s.energy, s.flash, s.voice, s.presence, s.sinceShock, s.shock, s.distance,
            this.hasTrail ? s.keep : 0, s.contrast, s.share, s.spread, s.order, s.stiffness, s.damping, s.swell, s.shareBefore, s.grain, s.light], AT.rest);
        i.set([s.style, this.isNew ? 1 : 0, s.folds], AT.rest + 23);
        this.show([['fly', Math.ceil(COUNT / 256)]]);
    }
}
