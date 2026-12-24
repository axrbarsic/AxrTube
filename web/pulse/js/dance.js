// Каким будет очередное превращение: ось, обороты, нити, лепестки. Всё решает случай, двух одинаковых нет.
import { between, chance, next } from './random.js';
import { unit } from './quat.js';

const side = () => chance(0.5) ? 1 : -1, pick = list => list[Math.floor(next() * list.length)], whole = (low, high) => Math.floor(between(low, high + 1));

export class Dance {
    // jobs: работа по подбору пар, по кадрам; пока она не кончена, превращение не начнётся.
    constructor(jobs) { Object.assign(this, { jobs, done: 0, turn: 0, steps: this.fresh() }); }

    fresh() {
        const form = pick([0, 0, 1, 2, 2]), axis = unit([0, 1, 2, 3].map(() => between(-1, 1) + between(-1, 1)));
        // Обороты целые: сделав их, частица приходит точно на своё место.
        return [...axis, side() * (chance(0.75) ? 1 : 2), between(0.35, 0.9), between(0.52, 0.9), form === 2 ? whole(24, 64) : whole(9, 30), between(0.75, 0.97), between(0.85, 1), whole(2, 7), between(0.05, 0.5), 0, between(0, 0.5), between(-3.5, 3.5), between(0, 6.28),
            // Кокон, клубок орбит или нити вокруг кольца и узла.
            form, ...pick([[1, 0], [1, 0], [2, 3], [2, 5], [3, 2], [3, 4]]), 0];
    }

    get isReady() { return this.done >= this.jobs.length; }
    // Фигура сменилась: прежние места на следующей становятся местами на нынешней.
    next() { [this.done, this.turn, this.steps] = [0, 1 - this.turn, this.fresh()]; }
    // Пришла другая следующая фигура, пары надо искать заново.
    again() { this.done = 0; }
    get numbers() { return this.steps.with(12, this.turn); }
    work() { return this.jobs[this.done++] ?? []; }
}
